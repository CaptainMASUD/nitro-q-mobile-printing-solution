using System.Windows.Media;
using QRCoder;
using QRCoder.Xaml;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public interface IPairingManager
{
    string ActivePairingCode { get; }
    string PairingPayload { get; }
    string SelectedIp { get; }
    string QrPngBase64 { get; }
    DrawingImage? QrCodeImage { get; }
    List<PairedDevice> PairedDevices { get; }
    Task RefreshAsync(string? ipOverride = null, bool probeAgent = true);
    Task RotateCodeAsync(string? ipOverride = null);
    Task<bool> RevokeDeviceAsync(string deviceId);
}

public class PairingManager : IPairingManager
{
    private readonly IAgentClient _agentClient;
    private readonly INetworkInfoService _networkInfo;

    public string ActivePairingCode { get; private set; } = "--------";
    public string PairingPayload { get; private set; } = string.Empty;
    public string SelectedIp { get; private set; } = "127.0.0.1";
    public string QrPngBase64 { get; private set; } = string.Empty;
    public DrawingImage? QrCodeImage { get; private set; }
    public List<PairedDevice> PairedDevices { get; private set; } = [];

    public PairingManager(IAgentClient agentClient, INetworkInfoService networkInfo)
    {
        _agentClient = agentClient;
        _networkInfo = networkInfo;
    }

    public async Task RefreshAsync(string? ipOverride = null, bool probeAgent = true)
    {
        if (probeAgent)
        {
            // Populate cached pairing code and certificate SHA-256 fingerprint from Agent IPC / HTTPS
            await _agentClient.GetDiscoveryAsync();
            PairedDevices = await _agentClient.GetPairedDevicesAsync();
        }

        ActivePairingCode = _agentClient.GetActivePairingCode();

        var preferredIp = string.IsNullOrWhiteSpace(ipOverride)
            ? _networkInfo.GetPreferredIp()
            : ipOverride.Trim();
        SelectedIp = preferredIp;
        var fingerprint = _agentClient.GetCertificateFingerprint();

        PairingPayload = $"universalprint://pair?code={ActivePairingCode}&host={preferredIp}&port=9123&cert={Uri.EscapeDataString(fingerprint)}";
        GenerateQrCode(PairingPayload);
    }

    public async Task RotateCodeAsync(string? ipOverride = null)
    {
        ActivePairingCode = await _agentClient.RotatePairingCodeAsync();
        await RefreshAsync(ipOverride);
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

    public static string RenderQrPngBase64(string payload)
    {
        try
        {
            using var generator = new QRCodeGenerator();
            var data = generator.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            var pngQr = new PngByteQRCode(data);
            var pngBytes = pngQr.GetGraphic(14);
            return Convert.ToBase64String(pngBytes);
        }
        catch
        {
            return string.Empty;
        }
    }

    private void GenerateQrCode(string payload)
    {
        try
        {
            using var generator = new QRCodeGenerator();
            var data = generator.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            var xamlQr = new XamlQRCode(data);
            QrCodeImage = xamlQr.GetGraphic(20);
            var pngQr = new PngByteQRCode(data);
            var pngBytes = pngQr.GetGraphic(14);
            QrPngBase64 = Convert.ToBase64String(pngBytes);
        }
        catch
        {
            QrCodeImage = null;
            QrPngBase64 = string.Empty;
        }
    }
}
