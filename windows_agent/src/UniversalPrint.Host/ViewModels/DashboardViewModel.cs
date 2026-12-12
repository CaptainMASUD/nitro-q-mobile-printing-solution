using System.Windows.Input;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host.ViewModels;

public class DashboardViewModel : ViewModelBase
{
    private readonly IServiceManager _serviceManager;
    private readonly IAgentClient _agentClient;
    private readonly IPrinterManager _printerManager;
    private readonly ISmbShareManager _shareManager;
    private readonly INetworkInfoService _networkInfo;

    private string _serviceStatus = "Checking...";
    private bool _isServiceRunning;
    private int _printerCount;
    private int _pairedDevicesCount;
    private int _shareCount;
    private string _localIp = "127.0.0.1";
    private string _activePairingCode = "--------";
    private string _statusMessage = string.Empty;

    public string ServiceStatus
    {
        get => _serviceStatus;
        set => SetField(ref _serviceStatus, value);
    }

    public bool IsServiceRunning
    {
        get => _isServiceRunning;
        set => SetField(ref _isServiceRunning, value);
    }

    public int PrinterCount
    {
        get => _printerCount;
        set => SetField(ref _printerCount, value);
    }

    public int PairedDevicesCount
    {
        get => _pairedDevicesCount;
        set => SetField(ref _pairedDevicesCount, value);
    }

    public int ShareCount
    {
        get => _shareCount;
        set => SetField(ref _shareCount, value);
    }

    public string LocalIp
    {
        get => _localIp;
        set => SetField(ref _localIp, value);
    }

    public string ActivePairingCode
    {
        get => _activePairingCode;
        set => SetField(ref _activePairingCode, value);
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set => SetField(ref _statusMessage, value);
    }

    public ICommand StartServiceCommand { get; }
    public ICommand StopServiceCommand { get; }
    public ICommand RestartServiceCommand { get; }
    public ICommand RefreshCommand { get; }

    public DashboardViewModel(
        IServiceManager serviceManager,
        IAgentClient agentClient,
        IPrinterManager printerManager,
        ISmbShareManager shareManager,
        INetworkInfoService networkInfo)
    {
        _serviceManager = serviceManager;
        _agentClient = agentClient;
        _printerManager = printerManager;
        _shareManager = shareManager;
        _networkInfo = networkInfo;

        StartServiceCommand = new AsyncRelayCommand(async () =>
        {
            StatusMessage = "Starting Windows Service...";
            await _serviceManager.StartAsync();
            await RefreshDataAsync();
        });

        StopServiceCommand = new AsyncRelayCommand(async () =>
        {
            StatusMessage = "Stopping Windows Service...";
            await _serviceManager.StopAsync();
            await RefreshDataAsync();
        });

        RestartServiceCommand = new AsyncRelayCommand(async () =>
        {
            StatusMessage = "Restarting Windows Service...";
            await _serviceManager.RestartAsync();
            await RefreshDataAsync();
        });

        RefreshCommand = new AsyncRelayCommand(RefreshDataAsync);

        _ = RefreshDataAsync();
    }

    public async Task RefreshDataAsync()
    {
        ServiceStatus = _serviceManager.GetStatus();
        IsServiceRunning = ServiceStatus.Equals("Running", StringComparison.OrdinalIgnoreCase);

        await _agentClient.GetDiscoveryAsync();
        LocalIp = _networkInfo.GetPreferredIp();
        ActivePairingCode = _agentClient.GetActivePairingCode();

        var printers = await _printerManager.GetInstalledPrintersAsync();
        PrinterCount = printers.Count;

        var shares = await _shareManager.GetSharedFoldersAsync();
        ShareCount = shares.Count(s => !s.IsSpecial);

        var devices = await _agentClient.GetPairedDevicesAsync();
        PairedDevicesCount = devices.Count;

        StatusMessage = $"Updated at {DateTime.Now:HH:mm:ss}";
    }
}
