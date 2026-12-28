using System.IO;
using System.Threading;
using System.Windows;
using UniversalPrint.Host.Services;
using Forms = System.Windows.Forms;

namespace UniversalPrint.Host;

public partial class App : Application
{
    private static Mutex? _singleInstanceMutex;
    private static EventWaitHandle? _showWindowEvent;
    private CancellationTokenSource? _showWindowListenerCts;
    private ITrayIconService? _trayIconService;

    private static void WriteDiagLog(string message)
    {
        try
        {
            var dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "NitroQ");
            Directory.CreateDirectory(dir);
            File.AppendAllText(
                Path.Combine(dir, "host_bridge.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff}] {message}{Environment.NewLine}");
        }
        catch { }
    }

    private void Application_Startup(object sender, StartupEventArgs e)
    {
        AppDomain.CurrentDomain.UnhandledException += (_, exArgs) =>
            WriteDiagLog($"AppDomain.UnhandledException (terminating={exArgs.IsTerminating}): {exArgs.ExceptionObject}");
        DispatcherUnhandledException += (_, exArgs) =>
        {
            WriteDiagLog($"DispatcherUnhandledException: {exArgs.Exception}");
        };
        TaskScheduler.UnobservedTaskException += (_, exArgs) =>
            WriteDiagLog($"UnobservedTaskException: {exArgs.Exception}");

        WriteDiagLog($"Startup args=[{string.Join(", ", e.Args)}] baseDir={AppContext.BaseDirectory}");
        const string mutexName = "Global\\UniversalPrintHost_SingleInstanceMutex";
        const string showEventName = "Global\\NitroQHost_ShowWindowEvent";
        _singleInstanceMutex = new Mutex(true, mutexName, out bool createdNew);

        if (!createdNew)
        {
            try
            {
                if (EventWaitHandle.TryOpenExisting(showEventName, out var existingEvent))
                {
                    existingEvent.Set();
                    existingEvent.Dispose();
                    Current.Shutdown();
                    return;
                }
            }
            catch
            {
                // fallback to message if cross-session signaling unavailable
            }

            MessageBox.Show("NitroQ Host is already running in the background or system tray.", "NitroQ", MessageBoxButton.OK, MessageBoxImage.Information);
            Current.Shutdown();
            return;
        }

        _showWindowEvent = new EventWaitHandle(false, EventResetMode.AutoReset, showEventName);

        // Initialize OS & Agent Control Services
        var settingsService = new SettingsService();
        var serviceManager = new WindowsServiceManager();
        var agentClient = new AgentClient();
        var printerManager = new WindowsPrinterManager();
        var shareManager = new WindowsSmbShareManager();
        var networkInfo = new NetworkInfoService();
        var historyService = new PrintHistoryService(agentClient);
        var pairingManager = new PairingManager(agentClient, networkInfo);
        var peerHostService = new PeerHostService(
            localCertGetter: () => agentClient.GetCertificateFingerprint());
        _trayIconService = new TrayIconService(serviceManager);

        Func<Task<string?>> folderPicker = () =>
        {
            var tcs = new TaskCompletionSource<string?>();
            Dispatcher.Invoke(() =>
            {
                using var dlg = new Forms.FolderBrowserDialog
                {
                    Description = "Select a folder to share over Windows SMB",
                    UseDescriptionForTitle = true,
                    ShowNewFolderButton = true
                };
                var res = dlg.ShowDialog();
                tcs.SetResult(res == Forms.DialogResult.OK && Directory.Exists(dlg.SelectedPath)
                    ? dlg.SelectedPath
                    : null);
            });
            return tcs.Task;
        };

        Action<string> clipboardSetter = text =>
        {
            Dispatcher.Invoke(() =>
            {
                try
                {
                    Clipboard.SetText(text);
                }
                catch
                {
                    // ignore clipboard lock contention
                }
            });
        };

        Func<Task<string?>> pdfFilePicker = () =>
        {
            var tcs = new TaskCompletionSource<string?>();
            Dispatcher.Invoke(() =>
            {
                using var dlg = new Forms.OpenFileDialog
                {
                    Title = "Select a document or image to print",
                    Filter = "All Printable Files|*.pdf;*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.txt;*.csv;*.log;*.md;*.doc;*.docx;*.rtf;*.xlsx|" +
                             "PDF Documents (*.pdf)|*.pdf|" +
                             "Images (*.png;*.jpg;*.jpeg;*.webp;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.bmp|" +
                             "Office & Text (*.doc;*.docx;*.rtf;*.xlsx;*.txt;*.csv)|*.doc;*.docx;*.rtf;*.xlsx;*.txt;*.csv;*.log;*.md|" +
                             "All Files (*.*)|*.*",
                    CheckFileExists = true,
                    Multiselect = false
                };
                var res = dlg.ShowDialog();
                tcs.SetResult(res == Forms.DialogResult.OK && File.Exists(dlg.FileName)
                    ? dlg.FileName
                    : null);
            });
            return tcs.Task;
        };

        var bridge = new HostWebBridge(
            serviceManager,
            agentClient,
            printerManager,
            shareManager,
            networkInfo,
            pairingManager,
            historyService,
            settingsService,
            _trayIconService,
            folderPicker,
            clipboardSetter,
            pdfFilePicker,
            peerHostService: peerHostService);

        var mainWindow = new MainWindow(bridge, settingsService, _trayIconService);
        MainWindow = mainWindow;

        bool startMinimized = e.Args.Contains("--minimized") || settingsService.Settings.StartMinimized;
        if (!startMinimized)
        {
            mainWindow.Show();
        }

        if (_showWindowEvent != null)
        {
            _showWindowListenerCts = new CancellationTokenSource();
            var ct = _showWindowListenerCts.Token;
            var evt = _showWindowEvent;
            _ = Task.Run(() =>
            {
                var handles = new WaitHandle[] { evt, ct.WaitHandle };
                while (!ct.IsCancellationRequested)
                {
                    var signaled = WaitHandle.WaitAny(handles);
                    if (signaled != 0) break;
                    Dispatcher.Invoke(() =>
                    {
                        if (mainWindow.WindowState == WindowState.Minimized)
                        {
                            mainWindow.WindowState = WindowState.Normal;
                        }
                        mainWindow.Show();
                        mainWindow.Activate();
                        mainWindow.Focus();
                        mainWindow.Topmost = true;
                        mainWindow.Topmost = false;
                    });
                }
            }, ct);
        }
    }

    private void Application_Exit(object sender, ExitEventArgs e)
    {
        WriteDiagLog($"Application_Exit ExitCode={e.ApplicationExitCode}");
        _showWindowListenerCts?.Cancel();
        _showWindowListenerCts?.Dispose();
        _showWindowEvent?.Dispose();
        _trayIconService?.Dispose();
        _singleInstanceMutex?.ReleaseMutex();
        _singleInstanceMutex?.Dispose();
    }
}
