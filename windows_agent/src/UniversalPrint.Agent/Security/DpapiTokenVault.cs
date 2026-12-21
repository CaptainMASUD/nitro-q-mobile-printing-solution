using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Security;

public class DpapiTokenVault : ITokenVault
{
    private readonly AgentOptions _options;
    private readonly ILogger<DpapiTokenVault> _logger;
    private readonly string _vaultFilePath;
    private readonly object _lock = new();

    private readonly List<PairedDevice> _devices = [];
    private string _pairingCode;
    private readonly string _adminToken;
    private readonly ConcurrentDictionary<string, List<DateTime>> _failedAttemptsByIp = new();

    public string PairingCode => _pairingCode;
    public string AdminToken => _adminToken;
    public int MigratedLegacyDeviceCount { get; private set; }

    public DpapiTokenVault(IOptions<AgentOptions> options, ILogger<DpapiTokenVault> logger)
    {
        _options = options.Value;
        _logger = logger;
        _vaultFilePath = Path.Combine(_options.GetDataPath(), "devices.vault");

        _pairingCode = GenerateRandomNumericCode(8);
        _adminToken = "UPD-ADMIN-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(24));

        WritePairingCodeFile();
        WriteAdminTokenFile();
        LoadVault();
    }

    private void WriteAdminTokenFile()
    {
        try
        {
            var tokenFile = Path.Combine(_options.GetDataPath(), AgentConstants.AdminTokenFileName);
            File.WriteAllText(tokenFile, _adminToken);
            ProtectFile(tokenFile);
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not write admin.token file.");
        }
    }

    public bool ValidateAdminToken(string? token)
    {
        if (string.IsNullOrWhiteSpace(token)) return false;
        token = token.Trim();
        if (token.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
        {
            token = token[7..].Trim();
        }

        var tokenBytes = Encoding.UTF8.GetBytes(token);
        var expectedBytes = Encoding.UTF8.GetBytes(_adminToken);
        if (tokenBytes.Length != expectedBytes.Length) return false;

        return CryptographicOperations.FixedTimeEquals(tokenBytes, expectedBytes);
    }

    public string RotatePairingCode()
    {
        lock (_lock)
        {
            _pairingCode = GenerateRandomNumericCode(8);
            WritePairingCodeFile();
            _logger.LogInformation("Rotated 8-digit printer pairing code.");
            return _pairingCode;
        }
    }

    private void WritePairingCodeFile()
    {
        try
        {
            var codeFile = Path.Combine(_options.GetDataPath(), "pairing.code");
            File.WriteAllText(codeFile, _pairingCode);
            ProtectFile(codeFile);
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not write pairing.code file.");
        }
    }

    public bool ValidateToken(string? token, out PairedDevice? device)
    {
        device = null;
        if (string.IsNullOrWhiteSpace(token))
        {
            return false;
        }

        token = token.Trim();
        if (token.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
        {
            token = token[7..].Trim();
        }

        lock (_lock)
        {
            var match = _devices.FirstOrDefault(d => string.Equals(d.AuthToken, token, StringComparison.Ordinal));
            if (match != null)
            {
                match.LastUsedAt = DateTime.UtcNow;
                device = match;
                return true;
            }
        }

        return false;
    }

    public (bool Success, string? AuthToken, string? Error) PairDevice(
        string pairingCode, string deviceId, string deviceName, string remoteIp)
    {
        if (string.IsNullOrWhiteSpace(remoteIp)) remoteIp = "unknown";
        if (string.IsNullOrWhiteSpace(deviceId)) deviceId = Guid.NewGuid().ToString("N");
        if (string.IsNullOrWhiteSpace(deviceName)) deviceName = "Unknown Device";

        // Check rate limiting
        if (IsRateLimited(remoteIp))
        {
            _logger.LogWarning("Pairing attempt blocked from {IP} due to rate limiting.", remoteIp);
            return (false, null, $"Too many failed pairing attempts. Please wait {_options.PairingLockoutMinutes} minutes before retrying.");
        }

        lock (_lock)
        {
            if (!string.Equals(_pairingCode, pairingCode?.Trim(), StringComparison.Ordinal))
            {
                RecordFailedAttempt(remoteIp);
                var attemptsLeft = Math.Max(0, _options.MaxPairingAttempts - GetRecentFailedCount(remoteIp));
                _logger.LogWarning("Invalid pairing code submitted from {IP}. Remaining attempts: {Remaining}", remoteIp, attemptsLeft);
                return (false, null, $"Invalid pairing code. Remaining attempts: {attemptsLeft}.");
            }

            // Success: Generate cryptographically secure token
            var tokenBytes = RandomNumberGenerator.GetBytes(24);
            var authToken = "UPD-" + Convert.ToHexString(tokenBytes).ToLowerInvariant();

            // Clear failed attempts on success
            _failedAttemptsByIp.TryRemove(remoteIp, out _);

            // Upsert device
            var existing = _devices.FirstOrDefault(d => string.Equals(d.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase));
            if (existing != null)
            {
                if (existing.IsBlocked)
                {
                    _logger.LogWarning("Pairing rejected for blocked device '{DeviceName}' ({DeviceId}) from {IP}", deviceName, deviceId, remoteIp);
                    return (false, null, "This device has been blocked by the Windows administrator.");
                }

                existing.AuthToken = authToken;
                existing.DeviceName = deviceName;
                existing.RemoteIp = remoteIp;
                existing.LastUsedAt = DateTime.UtcNow;
                // Rediscovery / Standard Printer pairing never escalates file permissions.
                if (existing.SecuritySchemaVersion < 2)
                {
                    existing.PermissionLevel = DevicePermissionLevel.PrintOnly;
                    existing.SecuritySchemaVersion = 2;
                }
            }
            else
            {
                _devices.Add(new PairedDevice
                {
                    DeviceId = deviceId,
                    DeviceName = deviceName,
                    AuthToken = authToken,
                    RemoteIp = remoteIp,
                    PairedAt = DateTime.UtcNow,
                    LastUsedAt = DateTime.UtcNow,
                    PermissionLevel = DevicePermissionLevel.PrintOnly,
                    SecuritySchemaVersion = 2
                });
            }

            SaveVault();
            _logger.LogInformation("Successfully paired device '{DeviceName}' ({DeviceId}) from {IP}", deviceName, deviceId, remoteIp);

            return (true, authToken, null);
        }
    }

    public (bool Success, PairedDevice? Device, bool CreatedNew, string? Error) EnsureDevicePairedForSecureFileAccess(
        string deviceId,
        string deviceName,
        string remoteIp,
        DevicePermissionLevel permissionLevel,
        DateTime? fileAccessExpiresAtUtc)
    {
        if (string.IsNullOrWhiteSpace(deviceId))
        {
            return (false, null, false, "A persistent device identity is required for secure file access.");
        }

        if (string.IsNullOrWhiteSpace(deviceName)) deviceName = "Mobile Device";
        if (string.IsNullOrWhiteSpace(remoteIp)) remoteIp = "unknown";

        lock (_lock)
        {
            var existing = _devices.FirstOrDefault(d => string.Equals(d.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase));
            var now = DateTime.UtcNow;
            if (existing != null)
            {
                if (existing.IsBlocked)
                {
                    return (false, null, false, "This device is blocked by the administrator.");
                }

                existing.DeviceName = deviceName;
                existing.RemoteIp = remoteIp;
                existing.LastUsedAt = now;
                existing.PermissionLevel = permissionLevel;
                existing.FileAccessAuthorizedAtUtc = now;
                existing.FileAccessExpiresAtUtc = fileAccessExpiresAtUtc;
                existing.SecuritySchemaVersion = 2;
                SaveVault();
                return (true, existing, false, null);
            }

            var authToken = "UPD-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
            var created = new PairedDevice
            {
                DeviceId = deviceId,
                DeviceName = deviceName,
                AuthToken = authToken,
                RemoteIp = remoteIp,
                PairedAt = now,
                LastUsedAt = now,
                PermissionLevel = permissionLevel,
                FileAccessAuthorizedAtUtc = now,
                FileAccessExpiresAtUtc = fileAccessExpiresAtUtc,
                SecuritySchemaVersion = 2
            };
            _devices.Add(created);
            SaveVault();
            return (true, created, true, null);
        }
    }

    public PairedDevice? GetDeviceById(string deviceId)
    {
        if (string.IsNullOrWhiteSpace(deviceId)) return null;
        lock (_lock)
        {
            return _devices.FirstOrDefault(d => string.Equals(d.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase));
        }
    }

    public bool UpdateDevice(string deviceId, Action<PairedDevice> updater)
    {
        if (string.IsNullOrWhiteSpace(deviceId)) return false;
        lock (_lock)
        {
            var device = _devices.FirstOrDefault(d => string.Equals(d.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase));
            if (device == null) return false;
            updater(device);
            device.SecuritySchemaVersion = 2;
            SaveVault();
            return true;
        }
    }

    public IReadOnlyList<PairedDevice> GetPairedDevices()
    {
        lock (_lock)
        {
            return _devices.ToList().AsReadOnly();
        }
    }

    public bool RevokeDevice(string deviceId)
    {
        lock (_lock)
        {
            var removed = _devices.RemoveAll(d => string.Equals(d.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase));
            if (removed > 0)
            {
                SaveVault();
                _logger.LogInformation("Revoked paired device ID: {DeviceId}", deviceId);
                return true;
            }
            return false;
        }
    }

    public void RevokeAll()
    {
        lock (_lock)
        {
            _devices.Clear();
            SaveVault();
            _logger.LogInformation("Revoked all paired devices.");
        }
    }

    private bool IsRateLimited(string ip)
    {
        var cutoff = DateTime.UtcNow.AddMinutes(-_options.PairingLockoutMinutes);
        if (_failedAttemptsByIp.TryGetValue(ip, out var attempts))
        {
            lock (attempts)
            {
                attempts.RemoveAll(t => t < cutoff);
                return attempts.Count >= _options.MaxPairingAttempts;
            }
        }
        return false;
    }

    private void RecordFailedAttempt(string ip)
    {
        var cutoff = DateTime.UtcNow.AddMinutes(-_options.PairingLockoutMinutes);
        var attempts = _failedAttemptsByIp.GetOrAdd(ip, _ => []);
        lock (attempts)
        {
            attempts.RemoveAll(t => t < cutoff);
            attempts.Add(DateTime.UtcNow);
        }
    }

    private int GetRecentFailedCount(string ip)
    {
        var cutoff = DateTime.UtcNow.AddMinutes(-_options.PairingLockoutMinutes);
        if (_failedAttemptsByIp.TryGetValue(ip, out var attempts))
        {
            lock (attempts)
            {
                attempts.RemoveAll(t => t < cutoff);
                return attempts.Count;
            }
        }
        return 0;
    }

    private void LoadVault()
    {
        lock (_lock)
        {
            if (!File.Exists(_vaultFilePath))
            {
                return;
            }

            try
            {
                var encryptedBytes = File.ReadAllBytes(_vaultFilePath);
                byte[] decryptedBytes;

                if (OperatingSystem.IsWindows())
                {
                    try
                    {
                        decryptedBytes = ProtectedData.Unprotect(encryptedBytes, null, DataProtectionScope.LocalMachine);
                    }
                    catch
                    {
                        decryptedBytes = ProtectedData.Unprotect(encryptedBytes, null, DataProtectionScope.CurrentUser);
                    }
                }
                else
                {
                    decryptedBytes = encryptedBytes;
                }

                var json = Encoding.UTF8.GetString(decryptedBytes);
                var loaded = JsonSerializer.Deserialize<List<PairedDevice>>(json);
                if (loaded != null)
                {
                    var migrated = 0;
                    foreach (var d in loaded)
                    {
                        if (d.SecuritySchemaVersion < 2)
                        {
                            // Requirement 10: Migrate legacy paired devices to Print Only, invalidating any
                            // unrestricted file access while keeping existing printer pairing intact.
                            d.PermissionLevel = DevicePermissionLevel.PrintOnly;
                            d.FileAccessAuthorizedAtUtc = null;
                            d.FileAccessExpiresAtUtc = null;
                            d.AllowedFolderIds ??= [];
                            d.AllowedFolderIds.Clear();
                            d.SecuritySchemaVersion = 2;
                            migrated++;
                        }
                    }

                    _devices.Clear();
                    _devices.AddRange(loaded);
                    MigratedLegacyDeviceCount = migrated;
                    if (migrated > 0)
                    {
                        SaveVault();
                        _logger.LogInformation("Migrated {Count} legacy paired device(s) to PrintOnly permission.", migrated);
                    }
                    _logger.LogInformation("Loaded {Count} paired devices from encrypted vault.", _devices.Count);
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Failed to decrypt and load device vault from {Path}. Initializing empty vault.", _vaultFilePath);
            }
        }
    }

    private void SaveVault()
    {
        lock (_lock)
        {
            try
            {
                var json = JsonSerializer.Serialize(_devices, new JsonSerializerOptions { WriteIndented = true });
                var clearBytes = Encoding.UTF8.GetBytes(json);
                byte[] encryptedBytes;

                if (OperatingSystem.IsWindows())
                {
                    try
                    {
                        encryptedBytes = ProtectedData.Protect(clearBytes, null, DataProtectionScope.LocalMachine);
                    }
                    catch
                    {
                        encryptedBytes = ProtectedData.Protect(clearBytes, null, DataProtectionScope.CurrentUser);
                    }
                }
                else
                {
                    encryptedBytes = clearBytes;
                }

                File.WriteAllBytes(_vaultFilePath, encryptedBytes);
                ProtectFile(_vaultFilePath);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Failed to save encrypted vault to {Path}", _vaultFilePath);
            }
        }
    }

    private void ProtectFile(string path)
    {
        try
        {
            if (OperatingSystem.IsWindows())
            {
                var fileInfo = new FileInfo(path);
                var security = fileInfo.GetAccessControl();
                security.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);

                var currentUser = System.Security.Principal.WindowsIdentity.GetCurrent().User;
                if (currentUser != null)
                {
                    security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                        currentUser,
                        System.Security.AccessControl.FileSystemRights.FullControl,
                        System.Security.AccessControl.AccessControlType.Allow));
                }

                var adminGroup = new System.Security.Principal.SecurityIdentifier(
                    System.Security.Principal.WellKnownSidType.BuiltinAdministratorsSid, null);
                security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                    adminGroup,
                    System.Security.AccessControl.FileSystemRights.FullControl,
                    System.Security.AccessControl.AccessControlType.Allow));

                fileInfo.SetAccessControl(security);
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not set explicit ACLs on {Path}. Using default filesystem permissions.", path);
        }
    }

    private static string GenerateRandomNumericCode(int length)
    {
        var sb = new StringBuilder(length);
        for (var i = 0; i < length; i++)
        {
            sb.Append(RandomNumberGenerator.GetInt32(0, 10));
        }
        return sb.ToString();
    }
}
