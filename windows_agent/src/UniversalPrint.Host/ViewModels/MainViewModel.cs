using System.Windows.Input;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host.ViewModels;

public class MainViewModel : ViewModelBase
{
    private readonly IServiceManager _serviceManager;
    private readonly ITrayIconService _trayIconService;
    private readonly ISettingsService _settingsService;

    private ViewModelBase _currentView;
    private NavigationSection _currentSection = NavigationSection.Dashboard;
    private string _serviceStatus = "Checking...";
    private bool _isServiceRunning;

    public DashboardViewModel DashboardVM { get; }
    public PrintersViewModel PrintersVM { get; }
    public SharedFoldersViewModel SharedFoldersVM { get; }
    public PairingViewModel PairingVM { get; }
    public PrintHistoryViewModel PrintHistoryVM { get; }
    public NetworkInfoViewModel NetworkInfoVM { get; }
    public SettingsViewModel SettingsVM { get; }

    public ViewModelBase CurrentView
    {
        get => _currentView;
        set => SetField(ref _currentView, value);
    }

    public NavigationSection CurrentSection
    {
        get => _currentSection;
        set
        {
            if (SetField(ref _currentSection, value))
            {
                CurrentView = value switch
                {
                    NavigationSection.Dashboard => DashboardVM,
                    NavigationSection.Printers => PrintersVM,
                    NavigationSection.SharedFolders => SharedFoldersVM,
                    NavigationSection.Pairing => PairingVM,
                    NavigationSection.PrintHistory => PrintHistoryVM,
                    NavigationSection.NetworkInfo => NetworkInfoVM,
                    NavigationSection.Settings => SettingsVM,
                    _ => DashboardVM
                };
            }
        }
    }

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

    public ICommand NavigateCommand { get; }
    public ICommand ToggleServiceCommand { get; }

    public MainViewModel(
        IServiceManager serviceManager,
        ITrayIconService trayIconService,
        ISettingsService settingsService,
        DashboardViewModel dashboardVM,
        PrintersViewModel printersVM,
        SharedFoldersViewModel sharedFoldersVM,
        PairingViewModel pairingVM,
        PrintHistoryViewModel printHistoryVM,
        NetworkInfoViewModel networkInfoVM,
        SettingsViewModel settingsVM)
    {
        _serviceManager = serviceManager;
        _trayIconService = trayIconService;
        _settingsService = settingsService;

        DashboardVM = dashboardVM;
        PrintersVM = printersVM;
        SharedFoldersVM = sharedFoldersVM;
        PairingVM = pairingVM;
        PrintHistoryVM = printHistoryVM;
        NetworkInfoVM = networkInfoVM;
        SettingsVM = settingsVM;

        _currentView = DashboardVM;

        NavigateCommand = new RelayCommand(p =>
        {
            if (p is NavigationSection section)
            {
                CurrentSection = section;
            }
            else if (p is string str && Enum.TryParse<NavigationSection>(str, out var parsed))
            {
                CurrentSection = parsed;
            }
        });

        ToggleServiceCommand = new AsyncRelayCommand(async () =>
        {
            if (IsServiceRunning)
            {
                await _serviceManager.StopAsync();
            }
            else
            {
                await _serviceManager.StartAsync();
            }
            UpdateStatus();
            await DashboardVM.RefreshDataAsync();
        });

        UpdateStatus();
    }

    public void UpdateStatus()
    {
        ServiceStatus = _serviceManager.GetStatus();
        IsServiceRunning = ServiceStatus.Equals("Running", StringComparison.OrdinalIgnoreCase);
        _trayIconService.UpdateServiceStatus(ServiceStatus);
    }
}
