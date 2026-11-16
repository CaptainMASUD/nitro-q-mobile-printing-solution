using System.Threading;
using System.Windows;
using UniversalPrint.Host.Services;
using UniversalPrint.Host.ViewModels;

namespace UniversalPrint.Host;

public partial class App : Application
{
    private static Mutex? _singleInstanceMutex;
    private ITrayIconService? _trayIconService;

    private void Application_Startup(object sender, StartupEventArgs e)
    {
        const string mutexName = "Global\\UniversalPrintHost_SingleInstanceMutex";
        _singleInstanceMutex = new Mutex(true, mutexName, out bool createdNew);

        if (!createdNew)
        {
            MessageBox.Show("Universal Print Host is already running in the background or system tray.", "Universal Print", MessageBoxButton.OK, MessageBoxImage.Information);
            Current.Shutdown();
            return;
        }

        // Initialize Services
        var settingsService = new SettingsService();
        var serviceManager = new WindowsServiceManager();
        var agentClient = new AgentClient();
        var printerManager = new WindowsPrinterManager();
        var shareManager = new WindowsSmbShareManager();
        var networkInfo = new NetworkInfoService();
        var historyService = new PrintHistoryService(agentClient);
        var pairingManager = new PairingManager(agentClient, networkInfo);
        _trayIconService = new TrayIconService(serviceManager);

        // Initialize ViewModels
        var dashboardVM = new DashboardViewModel(serviceManager, agentClient, printerManager, shareManager, networkInfo);
        var printersVM = new PrintersViewModel(printerManager, historyService, agentClient);
        var sharedFoldersVM = new SharedFoldersViewModel(shareManager);
        var pairingVM = new PairingViewModel(pairingManager);
        var printHistoryVM = new PrintHistoryViewModel(historyService);
        var networkInfoVM = new NetworkInfoViewModel(networkInfo, agentClient);
        var settingsVM = new SettingsViewModel(settingsService);

        var mainVM = new MainViewModel(
            serviceManager,
            _trayIconService,
            settingsService,
            dashboardVM,
            printersVM,
            sharedFoldersVM,
            pairingVM,
            printHistoryVM,
            networkInfoVM,
            settingsVM);

        // Create and show Main Window
        var mainWindow = new MainWindow(mainVM, settingsService, _trayIconService);
        MainWindow = mainWindow;

        bool startMinimized = e.Args.Contains("--minimized") || settingsService.Settings.StartMinimized;
        if (!startMinimized)
        {
            mainWindow.Show();
        }
    }

    private void Application_Exit(object sender, ExitEventArgs e)
    {
        _trayIconService?.Dispose();
        _singleInstanceMutex?.ReleaseMutex();
        _singleInstanceMutex?.Dispose();
    }
}
