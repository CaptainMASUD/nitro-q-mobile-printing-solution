using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Security;

public interface ITokenVault
{
    string PairingCode { get; }
    string AdminToken { get; }
    int MigratedLegacyDeviceCount { get; }
    string RotatePairingCode();
    bool ValidateToken(string? token, out PairedDevice? device);
    bool ValidateAdminToken(string? token);
    (bool Success, string? AuthToken, string? Error) PairDevice(string pairingCode, string deviceId, string deviceName, string remoteIp);
    (bool Success, PairedDevice? Device, bool CreatedNew, string? Error) EnsureDevicePairedForSecureFileAccess(
        string deviceId,
        string deviceName,
        string remoteIp,
        DevicePermissionLevel permissionLevel,
        DateTime? fileAccessExpiresAtUtc);
    IReadOnlyList<PairedDevice> GetPairedDevices();
    PairedDevice? GetDeviceById(string deviceId);
    bool UpdateDevice(string deviceId, Action<PairedDevice> updater);
    bool RevokeDevice(string deviceId);
    void RevokeAll();
}
