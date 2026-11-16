using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Security;

public interface ITokenVault
{
    string PairingCode { get; }
    string AdminToken { get; }
    string RotatePairingCode();
    bool ValidateToken(string? token, out PairedDevice? device);
    bool ValidateAdminToken(string? token);
    (bool Success, string? AuthToken, string? Error) PairDevice(string pairingCode, string deviceId, string deviceName, string remoteIp);
    IReadOnlyList<PairedDevice> GetPairedDevices();
    bool RevokeDevice(string deviceId);
    void RevokeAll();
}
