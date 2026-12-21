using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Files;
using UniversalPrint.Shared.Common;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Security;

public interface ISecurityPolicyService
{
    bool IsFileSharingEnabled { get; }
    int? MaxFileDevices { get; }
    int DefaultFileSessionMinutes { get; }

    SecurityControlStateDto GetControlState();
    (bool Success, string? Error) SetFileSharingEnabled(bool enabled);
    (bool Success, string? Error) SetMaxFileDevices(int? maxFileDevices);
    (bool Success, string? Error) SetSessionTimeoutMinutes(int minutes);

    (bool Success, AuthorizedFolderRule? Rule, string? Error) SaveAuthorizedFolder(AuthorizedFolderRule rule);
    bool RemoveAuthorizedFolder(string folderId);

    (bool Success, string? Error) SetDevicePermission(
        string deviceId,
        DevicePermissionLevel permissionLevel,
        List<string>? allowedFolderIds = null,
        DateTime? fileAccessExpiresAtUtc = null);
    (bool Success, string? Error) RevokeFileAccess(string deviceId);
    (bool Success, string? Error) SetDeviceBlocked(string deviceId, bool blocked);

    SecureQrIssueResult IssueSecureFileQr(
        string? targetDeviceId,
        DevicePermissionLevel permissionLevel,
        int? accessDurationHours = null);

    FilePairRedeemResponse RedeemSecureFileQr(
        string secret,
        string deviceId,
        string deviceName,
        string remoteIp,
        string? presentedAuthToken = null);

    (bool Success, int StatusCode, string? Code, string? Error) ConfigureFilePinAndBiometrics(
        PairedDevice device,
        string? claimedDeviceId,
        string? fileSessionToken,
        string? currentPin,
        string newPin,
        string? biometricKey,
        string remoteIp);

    FileSessionResponse UnlockFileSession(
        PairedDevice device,
        string? claimedDeviceId,
        string remoteIp,
        string? filePin = null,
        string? biometricKey = null);

    void LockFileSession(PairedDevice device, string remoteIp);
    void InvalidateDeviceSessions(string deviceId);

    FileAuthEvaluation EvaluateFileRequest(
        PairedDevice device,
        string? claimedDeviceId,
        string? fileSessionToken,
        string remoteIp,
        string action,
        string target,
        bool requireWrite = false);

    bool HasActiveFileSession(string deviceId);

    List<AgentShareEntry> GetAuthorizedSharesForDevice(string deviceId);
    AuthorizedFolderRule? ResolveAuthorizedFolderForDevice(string deviceId, string shareName, bool requireWrite, out string? denyReason);

    void RecordAudit(
        string eventType,
        string deviceId,
        string deviceName,
        string remoteIp,
        string action,
        string target,
        string outcome,
        string details);

    IReadOnlyList<SecurityAuditEntry> GetAuditLogs(int limit = 200);
    void ClearAuditLogs();
}

public sealed record FileAuthEvaluation(
    bool Allowed,
    int StatusCode,
    string? ErrorCode,
    string? ErrorMessage);

public class SecurityPolicyService : ISecurityPolicyService
{
    private const int MaxAuditEntries = 2000;
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    private readonly AgentOptions _options;
    private readonly ITokenVault _vault;
    private readonly ILogger<SecurityPolicyService> _logger;
    private readonly TimeProvider _timeProvider;
    private readonly string _policyPath;
    private readonly string _auditPath;
    private readonly object _lock = new();

    private DateTime UtcNow => _timeProvider.GetUtcNow().UtcDateTime;

    private SecurityPolicyConfig _policy = new();
    private readonly List<SecureFileQrTokenRecord> _qrTokens = [];
    private readonly Dictionary<string, FileSessionGrant> _sessions = new(StringComparer.Ordinal);
    private readonly List<SecurityAuditEntry> _auditLogs = [];

    public SecurityPolicyService(
        IOptions<AgentOptions> options,
        ITokenVault vault,
        ILogger<SecurityPolicyService> logger,
        TimeProvider? timeProvider = null)
    {
        _options = options.Value;
        _vault = vault;
        _logger = logger;
        _timeProvider = timeProvider ?? TimeProvider.System;

        var dataPath = _options.GetDataPath();
        _policyPath = Path.Combine(dataPath, AgentConstants.SecurityPolicyFileName);
        _auditPath = Path.Combine(dataPath, AgentConstants.SecurityAuditFileName);

        LoadPolicy();
        LoadAuditLogs();

        if (_vault.MigratedLegacyDeviceCount > 0)
        {
            RecordAudit(
                eventType: "LegacyDeviceMigration",
                deviceId: "system",
                deviceName: Environment.MachineName,
                remoteIp: "127.0.0.1",
                action: "MigrateLegacyDevices",
                target: "devices.vault",
                outcome: "Migrated",
                details: $"Migrated {_vault.MigratedLegacyDeviceCount} existing device(s) to PrintOnly while preserving printer pairing.");
        }
    }

    public bool IsFileSharingEnabled
    {
        get { lock (_lock) return _policy.FileSharingEnabled; }
    }

    public int? MaxFileDevices
    {
        get { lock (_lock) return _policy.MaxFileDevices; }
    }

    public int DefaultFileSessionMinutes
    {
        get { lock (_lock) return Math.Clamp(_policy.DefaultFileSessionMinutes, 1, 1440); }
    }

    public SecurityControlStateDto GetControlState()
    {
        var allDevices = _vault.GetPairedDevices();
        var now = UtcNow;

        lock (_lock)
        {
            PruneExpiredInternal(now);
            var limit = BuildLimitSummaryLocked(allDevices, now);
            var deviceSummaries = allDevices.Select(d => new PairedDeviceSummary
            {
                DeviceId = d.DeviceId,
                DeviceName = d.DeviceName,
                PairedAt = d.PairedAt,
                LastUsedAt = d.LastUsedAt,
                RemoteIp = d.RemoteIp,
                PermissionLevel = d.PermissionLevel,
                IsBlocked = d.IsBlocked,
                FileAccessAuthorizedAtUtc = d.FileAccessAuthorizedAtUtc,
                FileAccessExpiresAtUtc = d.FileAccessExpiresAtUtc,
                AllowedFolderIds = [.. d.AllowedFolderIds],
                HasActiveFileAccess = _policy.FileSharingEnabled && d.IsFileAccessActiveAt(now),
                HasActiveFileSession = _policy.FileSharingEnabled && HasActiveFileSessionLocked(d.DeviceId, now),
                HasFileAccessPin = d.HasFileAccessPin
            }).ToList();

            return new SecurityControlStateDto
            {
                FileSharingEnabled = _policy.FileSharingEnabled,
                DefaultFileSessionMinutes = DefaultFileSessionMinutes,
                DeviceLimit = limit,
                AuthorizedFolders = _policy.AuthorizedFolders
                    .Select(f => new AuthorizedFolderRule
                    {
                        Id = f.Id,
                        Name = f.Name,
                        Path = f.Path,
                        AccessMode = f.AccessMode,
                        AllowedDeviceIds = [.. f.AllowedDeviceIds],
                        CreatedAtUtc = f.CreatedAtUtc
                    })
                    .ToList(),
                Devices = deviceSummaries,
                AuditLogs = _auditLogs.TakeLast(150).Reverse().ToList()
            };
        }
    }

    public (bool Success, string? Error) SetFileSharingEnabled(bool enabled)
    {
        lock (_lock)
        {
            _policy.FileSharingEnabled = enabled;
            if (!enabled)
            {
                // Master switch immediately invalidates all active file sessions and pending file QR tokens.
                _sessions.Clear();
                _qrTokens.Clear();
            }

            SavePolicyLocked();
            AppendAuditLocked(
                eventType: "PolicyChange",
                deviceId: "admin",
                deviceName: Environment.MachineName,
                remoteIp: "127.0.0.1",
                action: enabled ? "EnableFileSharing" : "DisableFileSharing",
                target: "MasterFileSharingSwitch",
                outcome: "Allowed",
                details: enabled
                    ? "Master file sharing switch turned ON by administrator."
                    : "Master file sharing switch turned OFF; active file sessions invalidated.");
            return (true, null);
        }
    }

    public (bool Success, string? Error) SetMaxFileDevices(int? maxFileDevices)
    {
        if (maxFileDevices.HasValue && (maxFileDevices.Value < 1 || maxFileDevices.Value > 1000))
        {
            return (false, "Device limit must be between 1 and 1000, or Unlimited.");
        }

        var devices = _vault.GetPairedDevices();
        var now = UtcNow;

        lock (_lock)
        {
            var authorizedCount = CountAuthorizedFileDevicesLocked(devices, now);
            if (maxFileDevices.HasValue && authorizedCount > maxFileDevices.Value)
            {
                var err = $"Cannot lower file-sharing limit to {maxFileDevices.Value} while {authorizedCount} device(s) have active file access. Revoke file access on excess devices first.";
                AppendAuditLocked(
                    "LimitChangeDenied", "admin", Environment.MachineName, "127.0.0.1",
                    "SetFileDeviceLimit", $"Limit={maxFileDevices.Value}", "Denied", err);
                return (false, err);
            }

            _policy.MaxFileDevices = maxFileDevices;
            SavePolicyLocked();
            AppendAuditLocked(
                "LimitChanged", "admin", Environment.MachineName, "127.0.0.1",
                "SetFileDeviceLimit", maxFileDevices.HasValue ? maxFileDevices.Value.ToString() : "Unlimited",
                "Allowed",
                $"Maximum file-sharing device limit set to {(maxFileDevices.HasValue ? maxFileDevices.Value.ToString() : "Unlimited")}.");
            return (true, null);
        }
    }

    public (bool Success, string? Error) SetSessionTimeoutMinutes(int minutes)
    {
        if (minutes < 1 || minutes > 1440)
        {
            return (false, "Session inactivity timeout must be between 1 and 1440 minutes.");
        }

        lock (_lock)
        {
            _policy.DefaultFileSessionMinutes = minutes;
            foreach (var session in _sessions.Values)
            {
                session.TimeoutMinutes = minutes;
            }
            SavePolicyLocked();
            AppendAuditLocked(
                "PolicyChange", "admin", Environment.MachineName, "127.0.0.1",
                "SetSessionTimeout", $"{minutes} min", "Allowed",
                $"File access inactivity lock set to {minutes} minute(s).");
            return (true, null);
        }
    }

    public (bool Success, AuthorizedFolderRule? Rule, string? Error) SaveAuthorizedFolder(AuthorizedFolderRule rule)
    {
        if (rule == null || string.IsNullOrWhiteSpace(rule.Name) || string.IsNullOrWhiteSpace(rule.Path))
        {
            return (false, null, "Folder name and full local directory path are required.");
        }

        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(rule.Path.Trim()).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        catch (Exception ex)
        {
            return (false, null, $"Invalid folder path: {ex.Message}");
        }

        if (!Directory.Exists(fullPath))
        {
            return (false, null, $"Directory '{fullPath}' does not exist on this PC.");
        }

        if (AgentFileService.IsSensitiveSystemPath(fullPath) || AgentFileService.IsBroadUserProfileRoot(fullPath))
        {
            AppendAudit(
                "UnauthorizedFolderRule", "admin", Environment.MachineName, "127.0.0.1",
                "AddAuthorizedFolder", fullPath, "Denied",
                "Blocked attempt to share sensitive system directory, drive root, or broad user-profile directory.");
            return (false, null, "Sensitive system directories, drive roots, and broad user-profile roots (such as C:\\Users) cannot be shared.");
        }

        try
        {
            var attrs = File.GetAttributes(fullPath);
            if ((attrs & FileAttributes.ReparsePoint) != 0)
            {
                return (false, null, "Symbolic links and junction folders cannot be shared.");
            }
        }
        catch
        {
            return (false, null, "Unable to inspect folder attributes.");
        }

        var cleanName = rule.Name.Trim();
        if (cleanName.IndexOfAny(['/', '\\', ':', '*', '?', '"', '<', '>', '|']) >= 0)
        {
            return (false, null, "Folder share name contains invalid characters.");
        }

        lock (_lock)
        {
            var duplicateName = _policy.AuthorizedFolders.FirstOrDefault(f =>
                !string.Equals(f.Id, rule.Id, StringComparison.OrdinalIgnoreCase) &&
                string.Equals(f.Name, cleanName, StringComparison.OrdinalIgnoreCase));
            if (duplicateName != null)
            {
                return (false, null, $"An authorized folder named '{cleanName}' already exists.");
            }

            var existing = _policy.AuthorizedFolders.FirstOrDefault(f =>
                string.Equals(f.Id, rule.Id, StringComparison.OrdinalIgnoreCase));
            if (existing == null)
            {
                existing = new AuthorizedFolderRule
                {
                    Id = string.IsNullOrWhiteSpace(rule.Id) ? Guid.NewGuid().ToString("N")[..12] : rule.Id.Trim(),
                    CreatedAtUtc = UtcNow
                };
                _policy.AuthorizedFolders.Add(existing);
            }

            existing.Name = cleanName;
            existing.Path = fullPath;
            existing.AccessMode = rule.AccessMode;
            existing.AllowedDeviceIds = rule.AllowedDeviceIds
                .Where(id => !string.IsNullOrWhiteSpace(id))
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToList();

            SavePolicyLocked();
            AppendAuditLocked(
                "FolderRuleSaved", "admin", Environment.MachineName, "127.0.0.1",
                "SaveAuthorizedFolder", $"{cleanName} ({fullPath})", "Allowed",
                $"Mode={existing.AccessMode}, RestrictedDevices={existing.AllowedDeviceIds.Count}");

            return (true, existing, null);
        }
    }

    public bool RemoveAuthorizedFolder(string folderId)
    {
        if (string.IsNullOrWhiteSpace(folderId)) return false;
        lock (_lock)
        {
            var removed = _policy.AuthorizedFolders.FirstOrDefault(f =>
                string.Equals(f.Id, folderId.Trim(), StringComparison.OrdinalIgnoreCase) ||
                string.Equals(f.Name, folderId.Trim(), StringComparison.OrdinalIgnoreCase));
            if (removed == null) return false;

            _policy.AuthorizedFolders.Remove(removed);
            SavePolicyLocked();
            AppendAuditLocked(
                "FolderRuleRemoved", "admin", Environment.MachineName, "127.0.0.1",
                "RemoveAuthorizedFolder", $"{removed.Name} ({removed.Path})", "Allowed",
                "Removed folder from NitroQ authorized file sharing allow-list.");
            return true;
        }
    }

    public (bool Success, string? Error) SetDevicePermission(
        string deviceId,
        DevicePermissionLevel permissionLevel,
        List<string>? allowedFolderIds = null,
        DateTime? fileAccessExpiresAtUtc = null)
    {
        var existing = _vault.GetDeviceById(deviceId);
        if (existing == null)
        {
            return (false, $"Device '{deviceId}' was not found.");
        }

        var allDevices = _vault.GetPairedDevices();
        var now = UtcNow;

        lock (_lock)
        {
            if (permissionLevel != DevicePermissionLevel.PrintOnly && existing.IsBlocked)
            {
                return (false, "Cannot grant file access to a blocked device. Unblock it first.");
            }

            var currentlyCountsTowardLimit = existing.IsFileAccessActiveAt(now);
            if (permissionLevel != DevicePermissionLevel.PrintOnly && !currentlyCountsTowardLimit && _policy.MaxFileDevices.HasValue)
            {
                var used = CountAuthorizedFileDevicesLocked(allDevices, now);
                if (used >= _policy.MaxFileDevices.Value)
                {
                    return (false, $"Maximum file-sharing device limit ({_policy.MaxFileDevices.Value}) reached. Revoke an existing device or increase the limit first.");
                }
            }

            if (permissionLevel == DevicePermissionLevel.PrintOnly)
            {
                InvalidateDeviceSessionsLocked(deviceId);
            }

            _vault.UpdateDevice(deviceId, d =>
            {
                d.PermissionLevel = permissionLevel;
                if (permissionLevel == DevicePermissionLevel.PrintOnly)
                {
                    d.FileAccessAuthorizedAtUtc = null;
                    d.FileAccessExpiresAtUtc = null;
                    d.AllowedFolderIds = [];
                }
                else
                {
                    d.FileAccessAuthorizedAtUtc ??= now;
                    d.FileAccessExpiresAtUtc = fileAccessExpiresAtUtc;
                    if (allowedFolderIds != null)
                    {
                        d.AllowedFolderIds = allowedFolderIds
                            .Where(id => !string.IsNullOrWhiteSpace(id))
                            .Distinct(StringComparer.OrdinalIgnoreCase)
                            .ToList();
                    }
                }
            });

            AppendAuditLocked(
                "PermissionChanged", existing.DeviceId, existing.DeviceName, existing.RemoteIp,
                "SetDevicePermission", permissionLevel.ToString(), "Allowed",
                $"Device permission updated to {permissionLevel}.");
            return (true, null);
        }
    }

    public (bool Success, string? Error) RevokeFileAccess(string deviceId)
    {
        var existing = _vault.GetDeviceById(deviceId);
        if (existing == null)
        {
            return (false, $"Device '{deviceId}' was not found.");
        }

        lock (_lock)
        {
            InvalidateDeviceSessionsLocked(deviceId);
            foreach (var qr in _qrTokens.Where(q => string.Equals(q.TargetDeviceId, deviceId, StringComparison.OrdinalIgnoreCase)))
            {
                qr.Redeemed = true;
            }

            _vault.UpdateDevice(deviceId, d =>
            {
                d.PermissionLevel = DevicePermissionLevel.PrintOnly;
                d.FileAccessAuthorizedAtUtc = null;
                d.FileAccessExpiresAtUtc = null;
                d.AllowedFolderIds = [];
            });

            AppendAuditLocked(
                "FileAccessRevoked", existing.DeviceId, existing.DeviceName, existing.RemoteIp,
                "RevokeFileAccess", existing.DeviceName, "Revoked",
                "File access revoked and sessions invalidated; normal printer pairing preserved.");
            return (true, null);
        }
    }

    public (bool Success, string? Error) SetDeviceBlocked(string deviceId, bool blocked)
    {
        var existing = _vault.GetDeviceById(deviceId);
        if (existing == null)
        {
            return (false, $"Device '{deviceId}' was not found.");
        }

        lock (_lock)
        {
            if (blocked)
            {
                InvalidateDeviceSessionsLocked(deviceId);
            }

            _vault.UpdateDevice(deviceId, d =>
            {
                d.IsBlocked = blocked;
            });

            AppendAuditLocked(
                blocked ? "DeviceBlocked" : "DeviceUnblocked",
                existing.DeviceId,
                existing.DeviceName,
                existing.RemoteIp,
                blocked ? "BlockDevice" : "UnblockDevice",
                existing.DeviceName,
                "Allowed",
                blocked ? "Device blocked across printing and file endpoints." : "Device unblocked.");
            return (true, null);
        }
    }

    public SecureQrIssueResult IssueSecureFileQr(
        string? targetDeviceId,
        DevicePermissionLevel permissionLevel,
        int? accessDurationHours = null)
    {
        if (permissionLevel == DevicePermissionLevel.PrintOnly)
        {
            return new SecureQrIssueResult { Success = false, Error = "Secure File QR permission must be FilesRead or FilesReadWrite." };
        }

        if (string.IsNullOrWhiteSpace(targetDeviceId))
        {
            return new SecureQrIssueResult
            {
                Success = false,
                Error = "Secure File Access QR must be bound to an already-paired mobile device. Pair the device for printing first, then select it here."
            };
        }

        var devices = _vault.GetPairedDevices();
        var now = UtcNow;
        var cleanTargetId = targetDeviceId.Trim();
        var targetDevice = _vault.GetDeviceById(cleanTargetId);
        if (targetDevice == null)
        {
            return new SecureQrIssueResult { Success = false, Error = $"Selected target device '{cleanTargetId}' was not found." };
        }
        if (targetDevice.IsBlocked)
        {
            return new SecureQrIssueResult { Success = false, Error = "Cannot authorize a blocked device." };
        }

        lock (_lock)
        {
            PruneExpiredInternal(now);

            if (!_policy.FileSharingEnabled)
            {
                return new SecureQrIssueResult
                {
                    Success = false,
                    Error = "Master file sharing switch is currently OFF. Enable file sharing before generating a Secure File Access QR."
                };
            }

            var targetAlreadyHoldsSlot = targetDevice.IsFileAccessActiveAt(now);
            if (!targetAlreadyHoldsSlot && _policy.MaxFileDevices.HasValue)
            {
                var used = CountAuthorizedFileDevicesLocked(devices, now);
                if (used >= _policy.MaxFileDevices.Value)
                {
                    return new SecureQrIssueResult
                    {
                        Success = false,
                        Error = $"Maximum file-sharing device limit ({_policy.MaxFileDevices.Value}) reached. Revoke a device or increase the limit first."
                    };
                }
            }

            // Invalidate previous unredeemed tokens for the same target device so only the latest QR is active.
            _qrTokens.RemoveAll(q =>
                !q.Redeemed &&
                string.Equals(q.TargetDeviceId, cleanTargetId, StringComparison.OrdinalIgnoreCase));

            var tokenId = Convert.ToHexString(RandomNumberGenerator.GetBytes(6)).ToLowerInvariant();
            var secret = "SFQR-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
            var expiresAt = now.AddSeconds(60);

            _qrTokens.Add(new SecureFileQrTokenRecord
            {
                TokenId = tokenId,
                Secret = secret,
                TargetDeviceId = cleanTargetId,
                PermissionLevel = permissionLevel,
                AccessDurationHours = accessDurationHours,
                CreatedAtUtc = now,
                ExpiresAtUtc = expiresAt
            });

            AppendAuditLocked(
                "SecureQrGenerated",
                targetDevice.DeviceId,
                targetDevice.DeviceName,
                "127.0.0.1",
                "IssueSecureFileQr",
                permissionLevel.ToString(),
                "Allowed",
                $"Single-use 60s device-bound Secure File Access QR generated (TokenId={tokenId}).");

            return new SecureQrIssueResult
            {
                Success = true,
                TokenId = tokenId,
                Secret = secret,
                TargetDeviceId = targetDevice.DeviceId,
                PermissionLevel = permissionLevel,
                CreatedAtUtc = now,
                ExpiresAtUtc = expiresAt
            };
        }
    }

    public FilePairRedeemResponse RedeemSecureFileQr(
        string secret,
        string deviceId,
        string deviceName,
        string remoteIp,
        string? presentedAuthToken = null)
    {
        if (string.IsNullOrWhiteSpace(secret))
        {
            return new FilePairRedeemResponse { Success = false, Code = "QR_MISSING", Error = "Missing secure file QR token." };
        }
        if (string.IsNullOrWhiteSpace(deviceId))
        {
            return new FilePairRedeemResponse { Success = false, Code = "DEVICE_ID_REQUIRED", Error = "A persistent mobile device ID is required." };
        }

        var cleanSecret = secret.Trim();
        var cleanDeviceId = deviceId.Trim();
        var cleanDeviceName = string.IsNullOrWhiteSpace(deviceName) ? "Mobile Client" : deviceName.Trim();
        var cleanIp = string.IsNullOrWhiteSpace(remoteIp) ? "unknown" : remoteIp.Trim();
        var now = UtcNow;

        lock (_lock)
        {
            if (!_policy.FileSharingEnabled)
            {
                AppendAuditLocked("SecureQrRedeemDenied", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", "MasterSwitch", "Denied", "Master file-sharing switch is disabled.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "FILE_SHARING_DISABLED",
                    FileSharingEnabled = false,
                    Error = "File sharing is disabled on this Windows host."
                };
            }

            var match = FindQrTokenConstantTimeLocked(cleanSecret);
            if (match == null)
            {
                AppendAuditLocked("SecureQrRedeemFailed", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", "UnknownToken", "Denied", "Invalid or expired Secure File Access QR token.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "QR_INVALID",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "Invalid or unrecognized Secure File Access QR token."
                };
            }

            if (match.Redeemed)
            {
                AppendAuditLocked("SecureQrReplayAttempt", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TokenId, "Denied", "Attempted reuse of already redeemed single-use QR token.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "QR_ALREADY_USED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "This Secure File Access QR token has already been used. Generate a new one on the PC."
                };
            }

            if (now > match.ExpiresAtUtc)
            {
                AppendAuditLocked("SecureQrExpired", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TokenId, "Denied", "Secure File Access QR token expired (>60s).");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "QR_EXPIRED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "This Secure File Access QR code has expired (60-second limit). Generate a new QR on the PC."
                };
            }

            if (string.IsNullOrWhiteSpace(match.TargetDeviceId) ||
                !string.Equals(match.TargetDeviceId, cleanDeviceId, StringComparison.OrdinalIgnoreCase))
            {
                AppendAuditLocked("DeviceIdentityMismatch", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TargetDeviceId ?? "unbound", "Denied",
                    "QR token is bound to a different mobile device identity.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "DEVICE_MISMATCH",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "This Secure File Access QR code is bound to a different authorized mobile device."
                };
            }

            var allDevices = _vault.GetPairedDevices();
            var existingDevice = allDevices.FirstOrDefault(d =>
                string.Equals(d.DeviceId, cleanDeviceId, StringComparison.OrdinalIgnoreCase));

            if (existingDevice == null)
            {
                AppendAuditLocked("UnpairedDeviceQrAttempt", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TokenId, "Denied",
                    "Device must be paired for printing first before activating Secure File Access QR.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "PAIR_FIRST_REQUIRED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "Pair this device with the Windows PC using Standard Printer QR or PIN before activating file access."
                };
            }

            if (presentedAuthToken != null &&
                !FixedTimeEqualsStrings(existingDevice.AuthToken, presentedAuthToken.Trim()))
            {
                AppendAuditLocked("SecureQrTokenMismatch", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TokenId, "Denied",
                    "Device auth token did not match the target paired device.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "UNAUTHORIZED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "Device authentication token does not match the bound mobile device."
                };
            }

            if (existingDevice?.IsBlocked == true)
            {
                AppendAuditLocked("BlockedDeviceRedeem", cleanDeviceId, cleanDeviceName, cleanIp,
                    "RedeemSecureFileQr", match.TokenId, "Denied", "Blocked device attempted QR redemption.");
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "DEVICE_BLOCKED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = "This device has been blocked by the administrator."
                };
            }

            var alreadyCounted = existingDevice != null && existingDevice.IsFileAccessActiveAt(now);
            if (!alreadyCounted && _policy.MaxFileDevices.HasValue)
            {
                var used = CountAuthorizedFileDevicesLocked(allDevices, now);
                if (used >= _policy.MaxFileDevices.Value)
                {
                    AppendAuditLocked("DeviceLimitExceeded", cleanDeviceId, cleanDeviceName, cleanIp,
                        "RedeemSecureFileQr", $"Limit={_policy.MaxFileDevices.Value}", "Denied",
                        "Maximum authorized file-sharing device limit reached.");
                    return new FilePairRedeemResponse
                    {
                        Success = false,
                        Code = "DEVICE_LIMIT_REACHED",
                        FileSharingEnabled = _policy.FileSharingEnabled,
                        Error = $"Maximum authorized file-sharing device limit ({_policy.MaxFileDevices.Value}) reached."
                    };
                }
            }

            // Atomically consume single-use QR inside the same lock before updating the device vault.
            match.Redeemed = true;
            match.RedeemedAtUtc = now;
            match.RedeemedByDeviceId = cleanDeviceId;

            DateTime? fileExpiry = match.AccessDurationHours.HasValue && match.AccessDurationHours.Value > 0
                ? now.AddHours(match.AccessDurationHours.Value)
                : null;

            var (ok, device, createdNew, err) = _vault.EnsureDevicePairedForSecureFileAccess(
                cleanDeviceId,
                cleanDeviceName,
                cleanIp,
                match.PermissionLevel,
                fileExpiry);

            if (!ok || device == null)
            {
                return new FilePairRedeemResponse
                {
                    Success = false,
                    Code = "PAIR_FAILED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    Error = err ?? "Could not authorize device."
                };
            }

            var grant = IssueSessionGrantLocked(cleanDeviceId, now);
            var shares = GetAuthorizedSharesForDeviceLocked(cleanDeviceId, device.AllowedFolderIds, match.PermissionLevel);

            AppendAuditLocked(
                "DeviceAuthorized",
                cleanDeviceId,
                cleanDeviceName,
                cleanIp,
                "RedeemSecureFileQr",
                match.PermissionLevel.ToString(),
                "Allowed",
                createdNew
                    ? $"Device paired and authorized for {match.PermissionLevel}."
                    : $"Existing device elevated to {match.PermissionLevel} via single-use Secure QR.");

            return new FilePairRedeemResponse
            {
                Success = true,
                DeviceId = device.DeviceId,
                AuthToken = device.AuthToken,
                PermissionLevel = device.PermissionLevel,
                FileSharingEnabled = _policy.FileSharingEnabled,
                FileSessionToken = grant.SessionToken,
                FileSessionExpiresAtUtc = grant.ExpiresAtUtc,
                FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                SessionTimeoutMinutes = grant.TimeoutMinutes,
                HasFilePinConfigured = device.HasFileAccessPin,
                AuthorizedShares = shares,
                Message = $"Secure file access ({device.PermissionLevel}) enabled for {device.DeviceName}."
            };
        }
    }

    public (bool Success, int StatusCode, string? Code, string? Error) ConfigureFilePinAndBiometrics(
        PairedDevice device,
        string? claimedDeviceId,
        string? fileSessionToken,
        string? currentPin,
        string newPin,
        string? biometricKey,
        string remoteIp)
    {
        var now = UtcNow;
        lock (_lock)
        {
            if (device.IsBlocked)
                return (false, 403, "DEVICE_BLOCKED", "This device has been blocked by the administrator.");

            if (!string.IsNullOrWhiteSpace(claimedDeviceId) &&
                !string.Equals(claimedDeviceId.Trim(), device.DeviceId, StringComparison.OrdinalIgnoreCase))
            {
                AppendAuditLocked("DeviceIdentitySpoof", device.DeviceId, device.DeviceName, remoteIp,
                    "ConfigureFilePin", claimedDeviceId.Trim(), "Denied", "Claimed X-Device-Id did not match authenticated token.");
                return (false, 403, "DEVICE_MISMATCH", "Device identity mismatch.");
            }

            if (!_policy.FileSharingEnabled || !device.IsFileAccessActiveAt(now))
            {
                return (false, 403, "FILE_ACCESS_REQUIRED", "Device is not currently authorized for secure file access.");
            }

            var hasValidActiveSession = !string.IsNullOrWhiteSpace(fileSessionToken) &&
                _sessions.TryGetValue(fileSessionToken.Trim(), out var session) &&
                string.Equals(session.DeviceId, device.DeviceId, StringComparison.OrdinalIgnoreCase) &&
                !session.IsExpired(now);

            if (!hasValidActiveSession)
            {
                if (!device.HasFileAccessPin || string.IsNullOrWhiteSpace(currentPin) || !VerifyPinHash(currentPin.Trim(), device))
                {
                    AppendAuditLocked("FilePinSetupDenied", device.DeviceId, device.DeviceName, remoteIp,
                        "ConfigureFilePin", device.DeviceName, "Denied",
                        "Changing or registering File Access PIN requires an active unlocked session or the existing PIN.");
                    return (false, 403, "FILE_SESSION_LOCKED", "Unlock your file session first or provide your current File Access PIN.");
                }
            }

            var cleanNewPin = newPin?.Trim() ?? string.Empty;
            if (cleanNewPin.Length is < 4 or > 8 || !cleanNewPin.All(char.IsDigit))
            {
                return (false, 400, "INVALID_PIN_FORMAT", "File Access PIN must be 4 to 8 digits.");
            }

            string? bioDigest = null;
            if (!string.IsNullOrWhiteSpace(biometricKey))
            {
                var cleanBio = biometricKey.Trim();
                if (cleanBio.Length < 16)
                {
                    return (false, 400, "INVALID_BIOMETRIC_KEY", "Biometric unlock key must be at least 16 characters.");
                }
                bioDigest = HashSha256Hex(cleanBio);
            }

            var saltBytes = RandomNumberGenerator.GetBytes(16);
            var saltB64 = Convert.ToBase64String(saltBytes);
            var hashB64 = HashPinPbkdf2(cleanNewPin, saltB64);

            _vault.UpdateDevice(device.DeviceId, d =>
            {
                d.FilePinSalt = saltB64;
                d.FilePinHash = hashB64;
                d.FailedFilePinAttempts = 0;
                d.FilePinLockedUntilUtc = null;
                if (bioDigest != null)
                {
                    d.FileBiometricKeyHash = bioDigest;
                }
            });

            AppendAuditLocked("FilePinConfigured", device.DeviceId, device.DeviceName, remoteIp,
                "ConfigureFilePin", device.DeviceName, "Allowed",
                bioDigest != null
                    ? "Server-enforced File Access PIN and biometric unlock key registered."
                    : "Server-enforced File Access PIN registered.");

            return (true, 200, null, null);
        }
    }

    public FileSessionResponse UnlockFileSession(
        PairedDevice device,
        string? claimedDeviceId,
        string remoteIp,
        string? filePin = null,
        string? biometricKey = null)
    {
        var now = UtcNow;
        lock (_lock)
        {
            if (device.IsBlocked)
            {
                return new FileSessionResponse { Success = false, Code = "DEVICE_BLOCKED", Error = "This device has been blocked by the administrator." };
            }

            if (!string.IsNullOrWhiteSpace(claimedDeviceId) &&
                !string.Equals(claimedDeviceId.Trim(), device.DeviceId, StringComparison.OrdinalIgnoreCase))
            {
                AppendAuditLocked("DeviceIdentitySpoof", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", claimedDeviceId.Trim(), "Denied", "Claimed X-Device-Id did not match authenticated token.");
                return new FileSessionResponse { Success = false, Code = "DEVICE_MISMATCH", Error = "Device identity mismatch." };
            }

            if (!_policy.FileSharingEnabled)
            {
                return new FileSessionResponse
                {
                    Success = false,
                    Code = "FILE_SHARING_DISABLED",
                    FileSharingEnabled = false,
                    PermissionLevel = device.PermissionLevel,
                    HasFilePinConfigured = device.HasFileAccessPin,
                    Error = "File sharing is disabled by the Windows administrator."
                };
            }

            if (!device.IsFileAccessActiveAt(now))
            {
                var reason = device.PermissionLevel == DevicePermissionLevel.PrintOnly
                    ? "This device only has Print Only permission. Scan a Secure File Access QR to access files."
                    : "File access authorization has expired or been revoked.";
                AppendAuditLocked("UnauthorizedFileSession", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", device.PermissionLevel.ToString(), "Denied", reason);
                return new FileSessionResponse
                {
                    Success = false,
                    Code = "FILE_ACCESS_REQUIRED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    PermissionLevel = device.PermissionLevel,
                    FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                    HasFilePinConfigured = device.HasFileAccessPin,
                    Error = reason
                };
            }

            if (device.FilePinLockedUntilUtc.HasValue && device.FilePinLockedUntilUtc.Value > now)
            {
                var minsLeft = Math.Max(1, (int)Math.Ceiling((device.FilePinLockedUntilUtc.Value - now).TotalMinutes));
                AppendAuditLocked("FilePinLockedOut", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", device.DeviceName, "Denied", "Blocked unlock attempt during brute-force lockout window.");
                return new FileSessionResponse
                {
                    Success = false,
                    Code = "FILE_PIN_LOCKED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    PermissionLevel = device.PermissionLevel,
                    FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                    HasFilePinConfigured = device.HasFileAccessPin,
                    Error = $"Too many failed File PIN attempts. File access is locked for {minsLeft} minute(s)."
                };
            }

            if (!device.HasFileAccessPin)
            {
                AppendAuditLocked("FilePinSetupRequired", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", device.DeviceName, "Denied", "Device attempted unlock before configuring server File Access PIN.");
                return new FileSessionResponse
                {
                    Success = false,
                    Code = "FILE_PIN_SETUP_REQUIRED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    PermissionLevel = device.PermissionLevel,
                    FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                    HasFilePinConfigured = false,
                    Error = "Set up a File Access PIN during Secure File QR pairing before unlocking file access."
                };
            }

            var hasPinCredential = !string.IsNullOrWhiteSpace(filePin);
            var hasBioCredential = !string.IsNullOrWhiteSpace(biometricKey);
            if (!hasPinCredential && !hasBioCredential)
            {
                AppendAuditLocked("FilePinMissing", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", device.DeviceName, "Denied", "Direct API unlock request omitted File Access PIN / biometric proof.");
                return new FileSessionResponse
                {
                    Success = false,
                    Code = "FILE_PIN_REQUIRED",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    PermissionLevel = device.PermissionLevel,
                    FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                    HasFilePinConfigured = true,
                    Error = "File Access PIN or biometric verification is required to unlock file access."
                };
            }

            var verified = false;
            if (hasBioCredential && !string.IsNullOrEmpty(device.FileBiometricKeyHash))
            {
                verified = FixedTimeEqualsStrings(device.FileBiometricKeyHash, HashSha256Hex(biometricKey!.Trim()));
            }
            if (!verified && hasPinCredential)
            {
                verified = VerifyPinHash(filePin!.Trim(), device);
            }

            if (!verified)
            {
                var attempts = device.FailedFilePinAttempts + 1;
                DateTime? lockedUntil = attempts >= 5 ? now.AddMinutes(5) : null;
                _vault.UpdateDevice(device.DeviceId, d =>
                {
                    d.FailedFilePinAttempts = attempts;
                    d.FilePinLockedUntilUtc = lockedUntil;
                });

                var msg = lockedUntil.HasValue
                    ? "Too many incorrect File Access PIN attempts. Locked for 5 minutes."
                    : $"Incorrect File Access PIN or biometric credential ({5 - attempts} attempt(s) remaining).";
                AppendAuditLocked("FilePinVerifyFailed", device.DeviceId, device.DeviceName, remoteIp,
                    "UnlockFileSession", device.DeviceName, "Denied", msg);
                return new FileSessionResponse
                {
                    Success = false,
                    Code = lockedUntil.HasValue ? "FILE_PIN_LOCKED" : "INVALID_FILE_PIN",
                    FileSharingEnabled = _policy.FileSharingEnabled,
                    PermissionLevel = device.PermissionLevel,
                    FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                    HasFilePinConfigured = true,
                    Error = msg
                };
            }

            if (device.FailedFilePinAttempts > 0 || device.FilePinLockedUntilUtc.HasValue)
            {
                _vault.UpdateDevice(device.DeviceId, d =>
                {
                    d.FailedFilePinAttempts = 0;
                    d.FilePinLockedUntilUtc = null;
                });
            }

            var grant = IssueSessionGrantLocked(device.DeviceId, now);
            AppendAuditLocked("FileSessionUnlocked", device.DeviceId, device.DeviceName, remoteIp,
                "UnlockFileSession", device.PermissionLevel.ToString(), "Allowed",
                hasBioCredential
                    ? $"File session unlocked via biometric credential (timeout: {grant.TimeoutMinutes} min)."
                    : $"File session unlocked via File Access PIN (timeout: {grant.TimeoutMinutes} min).");

            return new FileSessionResponse
            {
                Success = true,
                FileSessionToken = grant.SessionToken,
                FileSessionExpiresAtUtc = grant.ExpiresAtUtc,
                PermissionLevel = device.PermissionLevel,
                FileSharingEnabled = _policy.FileSharingEnabled,
                FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
                SessionTimeoutMinutes = grant.TimeoutMinutes,
                HasFilePinConfigured = true
            };
        }
    }

    public void LockFileSession(PairedDevice device, string remoteIp)
    {
        lock (_lock)
        {
            InvalidateDeviceSessionsLocked(device.DeviceId);
            AppendAuditLocked("FileSessionLocked", device.DeviceId, device.DeviceName, remoteIp,
                "LockFileSession", device.DeviceName, "Allowed", "Mobile file session locked.");
        }
    }

    public void InvalidateDeviceSessions(string deviceId)
    {
        if (string.IsNullOrWhiteSpace(deviceId)) return;
        lock (_lock)
        {
            InvalidateDeviceSessionsLocked(deviceId.Trim());
            foreach (var qr in _qrTokens.Where(q => string.Equals(q.TargetDeviceId, deviceId.Trim(), StringComparison.OrdinalIgnoreCase)))
            {
                qr.Redeemed = true;
            }
        }
    }

    public FileAuthEvaluation EvaluateFileRequest(
        PairedDevice device,
        string? claimedDeviceId,
        string? fileSessionToken,
        string remoteIp,
        string action,
        string target,
        bool requireWrite = false)
    {
        var now = UtcNow;
        lock (_lock)
        {
            if (device.IsBlocked)
            {
                AppendAuditLocked("BlockedDeviceAccess", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", "Blocked device attempted file access.");
                return new FileAuthEvaluation(false, 403, "DEVICE_BLOCKED", "This device has been blocked by the administrator.");
            }

            if (!string.IsNullOrWhiteSpace(claimedDeviceId) &&
                !string.Equals(claimedDeviceId.Trim(), device.DeviceId, StringComparison.OrdinalIgnoreCase))
            {
                AppendAuditLocked("DeviceIdentitySpoof", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", $"Claimed device ID '{claimedDeviceId}' does not match paired token identity.");
                return new FileAuthEvaluation(false, 403, "DEVICE_MISMATCH", "Device identity mismatch.");
            }

            if (!_policy.FileSharingEnabled)
            {
                AppendAuditLocked("DisabledFileAccessAttempt", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", "Master file sharing switch is OFF.");
                return new FileAuthEvaluation(false, 403, "FILE_SHARING_DISABLED", "File sharing is disabled by the Windows administrator.");
            }

            if (!device.IsFileAccessActiveAt(now))
            {
                var msg = device.PermissionLevel == DevicePermissionLevel.PrintOnly
                    ? "Forbidden: Print Only device is not authorized for file sharing."
                    : "Forbidden: File access authorization has expired.";
                AppendAuditLocked("UnauthorizedFileAccess", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", msg);
                return new FileAuthEvaluation(false, 403, "FILE_ACCESS_REQUIRED", msg);
            }

            if (requireWrite && device.PermissionLevel != DevicePermissionLevel.FilesReadWrite)
            {
                AppendAuditLocked("InsufficientPermission", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", "Read-only device attempted file modification.");
                return new FileAuthEvaluation(false, 403, "READ_ONLY_DEVICE", "Your device has Files Read Only permission and cannot upload or create folders.");
            }

            if (string.IsNullOrWhiteSpace(fileSessionToken) ||
                !_sessions.TryGetValue(fileSessionToken.Trim(), out var session) ||
                !string.Equals(session.DeviceId, device.DeviceId, StringComparison.OrdinalIgnoreCase))
            {
                AppendAuditLocked("MissingFileSession", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", "Valid unlocked File Session Token is required.");
                return new FileAuthEvaluation(false, 403, "FILE_SESSION_LOCKED", "File access session is locked. Unlock with your File PIN or biometric authentication.");
            }

            if (session.IsExpired(now))
            {
                _sessions.Remove(fileSessionToken.Trim());
                AppendAuditLocked("FileSessionExpired", device.DeviceId, device.DeviceName, remoteIp,
                    action, target, "Denied", "File session timed out due to inactivity.");
                return new FileAuthEvaluation(false, 403, "FILE_SESSION_EXPIRED", "File access locked after inactivity. Re-authenticate with your File PIN or biometrics.");
            }

            session.LastActivityUtc = now;
            return new FileAuthEvaluation(true, 200, null, null);
        }
    }

    public bool HasActiveFileSession(string deviceId)
    {
        lock (_lock)
        {
            return _policy.FileSharingEnabled && HasActiveFileSessionLocked(deviceId, UtcNow);
        }
    }

    public List<AgentShareEntry> GetAuthorizedSharesForDevice(string deviceId)
    {
        var device = _vault.GetDeviceById(deviceId);
        if (device == null) return [];

        lock (_lock)
        {
            if (!_policy.FileSharingEnabled || !device.IsFileAccessActiveAt(UtcNow))
            {
                return [];
            }

            return GetAuthorizedSharesForDeviceLocked(device.DeviceId, device.AllowedFolderIds, device.PermissionLevel);
        }
    }

    public AuthorizedFolderRule? ResolveAuthorizedFolderForDevice(
        string deviceId,
        string shareName,
        bool requireWrite,
        out string? denyReason)
    {
        denyReason = null;
        if (string.IsNullOrWhiteSpace(shareName))
        {
            denyReason = "Share name is required.";
            return null;
        }

        var device = _vault.GetDeviceById(deviceId);
        if (device == null)
        {
            denyReason = "Device not found.";
            return null;
        }

        lock (_lock)
        {
            if (!_policy.FileSharingEnabled)
            {
                denyReason = "File sharing is disabled by the administrator.";
                return null;
            }

            var rule = _policy.AuthorizedFolders.FirstOrDefault(f =>
                string.Equals(f.Name, shareName.Trim(), StringComparison.OrdinalIgnoreCase) ||
                string.Equals(f.Id, shareName.Trim(), StringComparison.OrdinalIgnoreCase));

            if (rule == null)
            {
                denyReason = $"Folder '{shareName}' is not shared through NitroQ.";
                return null;
            }

            if (rule.AllowedDeviceIds.Count > 0 &&
                !rule.AllowedDeviceIds.Contains(device.DeviceId, StringComparer.OrdinalIgnoreCase))
            {
                denyReason = $"Your device is not authorized for folder '{rule.Name}'.";
                return null;
            }

            if (device.AllowedFolderIds.Count > 0 &&
                !device.AllowedFolderIds.Contains(rule.Id, StringComparer.OrdinalIgnoreCase))
            {
                denyReason = $"Folder '{rule.Name}' is outside this device's authorized folder list.";
                return null;
            }

            if (requireWrite && (rule.AccessMode != FolderAccessMode.ReadWrite || device.PermissionLevel != DevicePermissionLevel.FilesReadWrite))
            {
                denyReason = $"Folder '{rule.Name}' is Read Only for this device.";
                return null;
            }

            return rule;
        }
    }

    public void RecordAudit(
        string eventType,
        string deviceId,
        string deviceName,
        string remoteIp,
        string action,
        string target,
        string outcome,
        string details)
    {
        lock (_lock)
        {
            AppendAuditLocked(eventType, deviceId, deviceName, remoteIp, action, target, outcome, details);
        }
    }

    public IReadOnlyList<SecurityAuditEntry> GetAuditLogs(int limit = 200)
    {
        lock (_lock)
        {
            return _auditLogs.TakeLast(Math.Clamp(limit, 1, MaxAuditEntries)).Reverse().ToList().AsReadOnly();
        }
    }

    public void ClearAuditLogs()
    {
        lock (_lock)
        {
            _auditLogs.Clear();
            AppendAuditLocked("AuditCleared", "admin", Environment.MachineName, "127.0.0.1",
                "ClearAuditLogs", "security.audit.json", "Allowed", "Security audit log cleared by administrator.");
        }
    }

    private List<AgentShareEntry> GetAuthorizedSharesForDeviceLocked(
        string deviceId,
        List<string> deviceFolderIds,
        DevicePermissionLevel devicePerm)
    {
        var results = new List<AgentShareEntry>();
        foreach (var rule in _policy.AuthorizedFolders)
        {
            if (string.IsNullOrWhiteSpace(rule.Name) || string.IsNullOrWhiteSpace(rule.Path)) continue;
            if (!Directory.Exists(rule.Path)) continue;
            if (AgentFileService.IsSensitiveSystemPath(rule.Path) || AgentFileService.IsBroadUserProfileRoot(rule.Path)) continue;

            if (rule.AllowedDeviceIds.Count > 0 &&
                !rule.AllowedDeviceIds.Contains(deviceId, StringComparer.OrdinalIgnoreCase))
            {
                continue;
            }

            if (deviceFolderIds.Count > 0 &&
                !deviceFolderIds.Contains(rule.Id, StringComparer.OrdinalIgnoreCase))
            {
                continue;
            }

            results.Add(new AgentShareEntry
            {
                Id = rule.Id,
                Name = rule.Name,
                Description = rule.Path,
                Path = rule.Path,
                AccessMode = rule.AccessMode,
                CanWrite = rule.AccessMode == FolderAccessMode.ReadWrite && devicePerm == DevicePermissionLevel.FilesReadWrite
            });
        }

        return results.OrderBy(s => s.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }

    private DeviceLimitSummary BuildLimitSummaryLocked(IReadOnlyList<PairedDevice> devices, DateTime utcNow)
    {
        var count = CountAuthorizedFileDevicesLocked(devices, utcNow);
        int? available = _policy.MaxFileDevices.HasValue
            ? Math.Max(0, _policy.MaxFileDevices.Value - count)
            : null;
        return new DeviceLimitSummary
        {
            MaxFileDevices = _policy.MaxFileDevices,
            AuthorizedCount = count,
            UsedSlots = count,
            AvailableSlots = available
        };
    }

    private static int CountAuthorizedFileDevicesLocked(IReadOnlyList<PairedDevice> devices, DateTime utcNow) =>
        devices
            .Where(d => d.IsFileAccessActiveAt(utcNow))
            .Select(d => d.DeviceId)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Count();

    private FileSessionGrant IssueSessionGrantLocked(string deviceId, DateTime utcNow)
    {
        InvalidateDeviceSessionsLocked(deviceId);
        var token = "NFS-" + Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToLowerInvariant();
        var grant = new FileSessionGrant
        {
            SessionToken = token,
            DeviceId = deviceId,
            IssuedAtUtc = utcNow,
            LastActivityUtc = utcNow,
            TimeoutMinutes = Math.Clamp(_policy.DefaultFileSessionMinutes, 1, 1440)
        };
        _sessions[token] = grant;
        return grant;
    }

    private void InvalidateDeviceSessionsLocked(string deviceId)
    {
        var toRemove = _sessions
            .Where(kvp => string.Equals(kvp.Value.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase))
            .Select(kvp => kvp.Key)
            .ToList();
        foreach (var key in toRemove)
        {
            _sessions.Remove(key);
        }
    }

    private bool HasActiveFileSessionLocked(string deviceId, DateTime utcNow) =>
        _sessions.Values.Any(s =>
            string.Equals(s.DeviceId, deviceId, StringComparison.OrdinalIgnoreCase) &&
            !s.IsExpired(utcNow));

    private void PruneExpiredInternal(DateTime utcNow)
    {
        _qrTokens.RemoveAll(q => utcNow > q.ExpiresAtUtc.AddMinutes(5));
        var expiredSessions = _sessions.Where(kvp => kvp.Value.IsExpired(utcNow)).Select(kvp => kvp.Key).ToList();
        foreach (var key in expiredSessions)
        {
            _sessions.Remove(key);
        }
    }

    private SecureFileQrTokenRecord? FindQrTokenConstantTimeLocked(string secret)
    {
        var secretBytes = Encoding.UTF8.GetBytes(secret);
        SecureFileQrTokenRecord? found = null;
        foreach (var q in _qrTokens)
        {
            var candidateBytes = Encoding.UTF8.GetBytes(q.Secret);
            if (candidateBytes.Length == secretBytes.Length &&
                CryptographicOperations.FixedTimeEquals(candidateBytes, secretBytes))
            {
                found = q;
            }
        }
        return found;
    }

    private static string HashPinPbkdf2(string pin, string saltBase64)
    {
        var saltBytes = Convert.FromBase64String(saltBase64);
        var derived = Rfc2898DeriveBytes.Pbkdf2(
            Encoding.UTF8.GetBytes(pin),
            saltBytes,
            100_000,
            HashAlgorithmName.SHA256,
            32);
        return Convert.ToBase64String(derived);
    }

    private static bool VerifyPinHash(string pin, PairedDevice device)
    {
        if (string.IsNullOrEmpty(device.FilePinSalt) || string.IsNullOrEmpty(device.FilePinHash))
            return false;
        try
        {
            var actual = HashPinPbkdf2(pin, device.FilePinSalt);
            return FixedTimeEqualsStrings(actual, device.FilePinHash);
        }
        catch
        {
            return false;
        }
    }

    private static string HashSha256Hex(string input) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(input))).ToLowerInvariant();

    private static bool FixedTimeEqualsStrings(string a, string b)
    {
        var aBytes = Encoding.UTF8.GetBytes(a);
        var bBytes = Encoding.UTF8.GetBytes(b);
        return aBytes.Length == bBytes.Length && CryptographicOperations.FixedTimeEquals(aBytes, bBytes);
    }

    private void AppendAudit(
        string eventType,
        string deviceId,
        string deviceName,
        string remoteIp,
        string action,
        string target,
        string outcome,
        string details)
    {
        lock (_lock)
        {
            AppendAuditLocked(eventType, deviceId, deviceName, remoteIp, action, target, outcome, details);
        }
    }

    private void AppendAuditLocked(
        string eventType,
        string deviceId,
        string deviceName,
        string remoteIp,
        string action,
        string target,
        string outcome,
        string details)
    {
        _auditLogs.Add(new SecurityAuditEntry
        {
            TimestampUtc = UtcNow,
            EventType = eventType,
            DeviceId = deviceId,
            DeviceName = deviceName,
            RemoteIp = remoteIp,
            Action = action,
            Target = target,
            Outcome = outcome,
            Details = details
        });

        if (_auditLogs.Count > MaxAuditEntries)
        {
            _auditLogs.RemoveRange(0, _auditLogs.Count - MaxAuditEntries);
        }

        SaveAuditLogsLocked();
    }

    private void LoadPolicy()
    {
        lock (_lock)
        {
            if (!File.Exists(_policyPath))
            {
                _policy = new SecurityPolicyConfig
                {
                    FileSharingEnabled = false,
                    MaxFileDevices = 5,
                    DefaultFileSessionMinutes = 15,
                    AuthorizedFolders = [],
                    SchemaVersion = 2
                };
                SavePolicyLocked();
                return;
            }

            try
            {
                var encrypted = File.ReadAllBytes(_policyPath);
                byte[] decrypted;
                if (OperatingSystem.IsWindows())
                {
                    try
                    {
                        decrypted = ProtectedData.Unprotect(encrypted, null, DataProtectionScope.LocalMachine);
                    }
                    catch
                    {
                        decrypted = ProtectedData.Unprotect(encrypted, null, DataProtectionScope.CurrentUser);
                    }
                }
                else
                {
                    decrypted = encrypted;
                }

                var loaded = JsonSerializer.Deserialize<SecurityPolicyConfig>(Encoding.UTF8.GetString(decrypted));
                if (loaded != null)
                {
                    _policy = loaded;
                    if (_policy.SchemaVersion < 2)
                    {
                        // Disable any legacy unrestricted folder sharing on upgrade.
                        _policy.FileSharingEnabled = false;
                        _policy.AuthorizedFolders.Clear();
                        _policy.SchemaVersion = 2;
                        SavePolicyLocked();
                    }
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Failed to load security policy from {Path}; defaulting to locked state.", _policyPath);
                _policy = new SecurityPolicyConfig { FileSharingEnabled = false, SchemaVersion = 2 };
            }
        }
    }

    private void SavePolicyLocked()
    {
        try
        {
            var clear = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(_policy, JsonOptions));
            byte[] encrypted;
            if (OperatingSystem.IsWindows())
            {
                try
                {
                    encrypted = ProtectedData.Protect(clear, null, DataProtectionScope.LocalMachine);
                }
                catch
                {
                    encrypted = ProtectedData.Protect(clear, null, DataProtectionScope.CurrentUser);
                }
            }
            else
            {
                encrypted = clear;
            }

            File.WriteAllBytes(_policyPath, encrypted);
            ProtectFile(_policyPath);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to save security policy to {Path}", _policyPath);
        }
    }

    private void LoadAuditLogs()
    {
        lock (_lock)
        {
            if (!File.Exists(_auditPath)) return;
            try
            {
                var json = File.ReadAllText(_auditPath);
                var items = JsonSerializer.Deserialize<List<SecurityAuditEntry>>(json);
                if (items != null)
                {
                    _auditLogs.Clear();
                    _auditLogs.AddRange(items.TakeLast(MaxAuditEntries));
                }
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Could not load security audit log from {Path}.", _auditPath);
            }
        }
    }

    private void SaveAuditLogsLocked()
    {
        try
        {
            var json = JsonSerializer.Serialize(_auditLogs, JsonOptions);
            File.WriteAllText(_auditPath, json);
            ProtectFile(_auditPath);
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Failed to save security audit log to {Path}", _auditPath);
        }
    }

    private static void ProtectFile(string path)
    {
        try
        {
            if (!OperatingSystem.IsWindows()) return;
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
        catch { }
    }
}
