using System.Windows.Media;
using QRCoder;
using QRCoder.Xaml;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public interface IPairingManager
{
    string ActivePairingCode { get; }
    string PairingPayload { get; }
    DrawingImage? QrCodeImage { get; }
    List<PairedDevice> PairedDevices { get; }
    Task RefreshAsync();
    Task RotateCodeAsync();
    Task<bool> RevokeDeviceAsync(string deviceId);
}

public class PairingManager : IPairingManager
{
    private readonly IAgentClient _agentClient;
    private readonly INetworkInfoService _networkInfo;

    public string ActivePairingCode { get; private set; } = "--------";
    public string PairingPayload { get; private set; } = string.Empty;
    public DrawingImage? QrCodeImage { get; private set; }
    public List<PairedDevice> PairedDevices { get; private set; } = [];

    public PairingManager(IAgentClient agentClient, INetworkInfoService networkInfo)
    {
        _agentClient = agentClient;
        _networkInfo = networkInfo;
        _ = RefreshAsync();
    }

    public async Task RefreshAsync()
    {
        // Populate cached pairing code and certificate SHA-256 fingerprint from Agent IPC / HTTPS
        await _agentClient.GetDiscoveryAsync();

        ActivePairingCode = _agentClient.GetActivePairingCode();
        PairedDevices = await _agentClient.GetPairedDevicesAsync();

        var preferredIp = _networkInfo.GetPreferredIp();
        var fingerprint = _agentClient.GetCertificateFingerprint();

        PairingPayload = $"universalprint://pair?code={ActivePairingCode}&host={preferredIp}&port=9123&cert={Uri.EscapeDataString(fingerprint)}";
        GenerateQrCode(PairingPayload);
    }

    public async Task RotateCodeAsync()
    {
        ActivePairingCode = await _agentClient.RotatePairingCodeAsync();
        await RefreshAsync();
    }

    public async Task<bool> RevokeDeviceAsync(string deviceId)
    {
        var result = await _agentClient.RevokeDeviceAsync(deviceId);
        if (result)
        {
            PairedDevices = await _agentClient.GetPairedDevicesAsync();
        }
        return result;
    }

    private void GenerateQrCode(string payload)
    {
        try
        {
            using var generator = new QRCodeGenerator();
            var data = generator.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            var xamlQr = new XamlQRCode(data);
            QrCodeImage = xamlQr.GetGraphic(20);
        }
        catch
        {
            QrCodeImage = null;
        }
    }
}
