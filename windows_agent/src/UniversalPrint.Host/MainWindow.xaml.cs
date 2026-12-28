using System.ComponentModel;
using System.IO;
using System.Windows;
using Microsoft.Web.WebView2.Core;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host;

public partial class MainWindow : Window
{
    private const string VirtualHostName = "nitroq.local";

    private readonly ISettingsService _settingsService;
    private readonly ITrayIconService _trayIconService;
    private readonly HostWebBridge _bridge;

    public MainWindow(
        HostWebBridge bridge,
        ISettingsService settingsService,
        ITrayIconService trayIconService)
    {
        InitializeComponent();
        _bridge = bridge;
        _settingsService = settingsService;
        _trayIconService = trayIconService;

        _trayIconService.Initialize(this);

        if (_settingsService.Settings.StartMinimized)
        {
            WindowState = WindowState.Minimized;
            Hide();
        }

        Loaded += MainWindow_Loaded;
    }

    private async void MainWindow_Loaded(object sender, RoutedEventArgs e)
    {
        Loaded -= MainWindow_Loaded;
        await InitializeWebViewAsync();
    }

    private async Task InitializeWebViewAsync()
    {
        try
        {
            var userDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "NitroQ",
                "WebView2");
            Directory.CreateDirectory(userDataDir);

            var env = await CoreWebView2Environment.CreateAsync(null, userDataDir);
            await FlutterWebView.EnsureCoreWebView2Async(env);
            FlutterWebView.AllowExternalDrop = true;

            var core = FlutterWebView.CoreWebView2;
            core.Settings.AreDefaultContextMenusEnabled = false;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.IsBuiltInErrorPageEnabled = true;
            core.Settings.AreBrowserAcceleratorKeysEnabled = false;
#if !DEBUG
            core.Settings.AreDevToolsEnabled = false;
#endif

            var webUiDir = ResolveWebUiDirectory();
            if (string.IsNullOrEmpty(webUiDir))
            {
                LoadingStatusText.Text = "NitroQ UI bundle (webui) was not found. Please reinstall or rebuild.";
                return;
            }

            core.SetVirtualHostNameToFolderMapping(
                VirtualHostName,
                webUiDir,
                CoreWebView2HostResourceAccessKind.Allow);

            core.NavigationStarting += (_, args) =>
            {
                if (!args.Uri.StartsWith($"https://{VirtualHostName}/", StringComparison.OrdinalIgnoreCase))
                {
                    args.Cancel = true;
                }
            };

            core.NewWindowRequested += (_, args) =>
            {
                args.Handled = true;
            };

            core.WebMessageReceived += async (_, args) =>
            {
                string? raw = null;
                try
                {
                    raw = args.TryGetWebMessageAsString();
                    if (string.IsNullOrWhiteSpace(raw)) return;

                    var responseJson = await Task.Run(() => _bridge.HandleMessageAsync(raw));
                    await Dispatcher.InvokeAsync(() =>
                    {
                        FlutterWebView.CoreWebView2?.PostWebMessageAsJson(responseJson);
                    });
                }
                catch (Exception ex)
                {
                    LogBridge($"WebMessage error: {ex}");
                }
            };

            core.NavigationCompleted += (_, args) =>
            {
                if (args.IsSuccess)
                {
                    LoadingOverlay.Visibility = Visibility.Collapsed;
                    FlutterWebView.Visibility = Visibility.Visible;
                }
                else
                {
                    LoadingStatusText.Text = $"Could not load NitroQ interface ({args.WebErrorStatus}).";
                }
            };

            FlutterWebView.Source = new Uri($"https://{VirtualHostName}/index.html");
        }
        catch (Exception ex)
        {
            LoadingStatusText.Text = $"WebView2 runtime initialization failed: {ex.Message}";
        }
    }

    private static string? ResolveWebUiDirectory()
    {
        var baseDir = AppContext.BaseDirectory;
        var candidates = new[]
        {
            Path.Combine(baseDir, "webui"),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "webui")),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "..", "build", "web"))
        };

        return candidates.FirstOrDefault(dir =>
            Directory.Exists(dir) && File.Exists(Path.Combine(dir, "index.html")));
    }

    private static void LogBridge(string line)
    {
        try
        {
            var dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "NitroQ");
            Directory.CreateDirectory(dir);
            File.AppendAllText(
                Path.Combine(dir, "host_bridge.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {line}{Environment.NewLine}");
        }
        catch
        {
            // ignore logging failures
        }
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (_settingsService.Settings.MinimizeToTrayOnClose)
        {
            e.Cancel = true;
            Hide();
            _trayIconService.ShowNotification(
                "NitroQ Host",
                "Application minimized to system tray. Double-click icon to restore.",
                System.Windows.Forms.ToolTipIcon.Info);
        }
        else
        {
            base.OnClosing(e);
        }
    }

    protected override void OnClosed(EventArgs e)
    {
        _trayIconService.Dispose();
        FlutterWebView.Dispose();
        base.OnClosed(e);
    }
}
