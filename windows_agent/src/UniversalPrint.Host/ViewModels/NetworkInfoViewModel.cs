using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Input;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host.ViewModels;

public class NetworkInfoViewModel : ViewModelBase
{
    private readonly INetworkInfoService _networkInfo;
    private readonly IAgentClient _agentClient;

    private string _machineName = Environment.MachineName;
    private string _osVersion = Environment.OSVersion.VersionString;
    private string _preferredIp = "127.0.0.1";
    private int _httpsPort = 9123;
    private int _discoveryPort = 9124;
    private string _certificateFingerprint = "Checking...";
    private string _connectionStatus = "Ready";
    private string _statusMessage = string.Empty;

    public ObservableCollection<string> IpAddresses { get; } = [];

    public string MachineName
    {
        get => _machineName;
        set => SetField(ref _machineName, value);
    }

    public string OsVersion
    {
        get => _osVersion;
        set => SetField(ref _osVersion, value);
    }

    public string PreferredIp
    {
        get => _preferredIp;
        set => SetField(ref _preferredIp, value);
    }

    public int HttpsPort
    {
        get => _httpsPort;
        set => SetField(ref _httpsPort, value);
    }

    public int DiscoveryPort
    {
        get => _discoveryPort;
        set => SetField(ref _discoveryPort, value);
    }

    public string CertificateFingerprint
    {
        get => _certificateFingerprint;
        set => SetField(ref _certificateFingerprint, value);
    }

    public string ConnectionStatus
    {
        get => _connectionStatus;
        set => SetField(ref _connectionStatus, value);
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set => SetField(ref _statusMessage, value);
    }

    public ICommand RefreshCommand { get; }
    public ICommand CopyFingerprintCommand { get; }
    public ICommand CopyUrlCommand { get; }
    public ICommand TestConnectionCommand { get; }

    public NetworkInfoViewModel(INetworkInfoService networkInfo, IAgentClient agentClient)
    {
        _networkInfo = networkInfo;
        _agentClient = agentClient;

        RefreshCommand = new RelayCommand(Refresh);

        CopyFingerprintCommand = new RelayCommand(() =>
        {
            Clipboard.SetText(CertificateFingerprint);
            StatusMessage = "Fingerprint copied to clipboard.";
        });

        CopyUrlCommand = new RelayCommand(() =>
        {
            var url = $"https://{PreferredIp}:{HttpsPort}";
            Clipboard.SetText(url);
            StatusMessage = "Service URL copied to clipboard.";
        });

        TestConnectionCommand = new AsyncRelayCommand(async () =>
        {
            ConnectionStatus = "Testing localhost connection...";
            var ok = await _agentClient.IsAgentRespondingAsync(HttpsPort);
            ConnectionStatus = ok ? "Agent is responding on HTTPS port!" : "Agent connection failed. Check if service is running.";
        });

        Refresh();
    }

    public void Refresh()
    {
        var info = _networkInfo.GetConnectionInfo(HttpsPort, DiscoveryPort);
        MachineName = info.MachineName;
        OsVersion = info.OsVersion;
        PreferredIp = _networkInfo.GetPreferredIp();

        IpAddresses.Clear();
        foreach (var ip in info.IpAddresses)
        {
            IpAddresses.Add(ip);
        }

        CertificateFingerprint = _agentClient.GetCertificateFingerprint();
        StatusMessage = "Network details updated.";
        _ = RefreshFingerprintAsync();
    }

    private async Task RefreshFingerprintAsync()
    {
        try
        {
            var discovery = await _agentClient.GetDiscoveryAsync(HttpsPort);
            var fp = discovery?.CertificateSha256;
            if (!string.IsNullOrWhiteSpace(fp))
            {
                CertificateFingerprint = fp;
            }
            else
            {
                CertificateFingerprint = _agentClient.GetCertificateFingerprint();
            }
        }
        catch
        {
            // Keep existing value if agent is offline
        }
    }
}
