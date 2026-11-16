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
    void Refresh();
    void RotateCode();
    bool RevokeDevice(string deviceId);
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
        Refresh();
    }

    public void Refresh()
    {
        ActivePairingCode = _agentClient.GetActivePairingCode();
        PairedDevices = _agentClient.GetPairedDevices();

        var preferredIp = _networkInfo.GetPreferredIp();
        var fingerprint = _agentClient.GetCertificateFingerprint();

        PairingPayload = $"universalprint://pair?code={ActivePairingCode}&host={preferredIp}&port=9123&cert={Uri.EscapeDataString(fingerprint)}";
        GenerateQrCode(PairingPayload);
    }

    public void RotateCode()
    {
        ActivePairingCode = _agentClient.RotatePairingCode();
        Refresh();
    }

    public bool RevokeDevice(string deviceId)
    {
        var result = _agentClient.RevokeDevice(deviceId);
        if (result)
        {
            PairedDevices = _agentClient.GetPairedDevices();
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
