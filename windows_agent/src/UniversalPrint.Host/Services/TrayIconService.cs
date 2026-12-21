using System.Drawing;
using System.Reflection;
using System.Windows;
using Forms = System.Windows.Forms;

namespace UniversalPrint.Host.Services;

public interface ITrayIconService : IDisposable
{
    void Initialize(Window mainWindow);
    void ShowNotification(string title, string message, Forms.ToolTipIcon icon = Forms.ToolTipIcon.Info);
    void UpdateServiceStatus(string status);
}

public class TrayIconService : ITrayIconService
{
    private Forms.NotifyIcon? _notifyIcon;
    private Window? _mainWindow;
    private Forms.ToolStripMenuItem? _statusMenuItem;
    private readonly IServiceManager _serviceManager;

    public TrayIconService(IServiceManager serviceManager)
    {
        _serviceManager = serviceManager;
    }

    private static Icon LoadTrayIcon()
    {
        try
        {
            var asm = Assembly.GetExecutingAssembly();
            using var stream = asm.GetManifestResourceStream("UniversalPrint.Host.Assets.NitroQ.ico");
            if (stream != null)
            {
                return new Icon(stream);
            }
        }
        catch
        {
        }
        return SystemIcons.Application;
    }

    public void Initialize(Window mainWindow)
    {
        _mainWindow = mainWindow;

        _notifyIcon = new Forms.NotifyIcon
        {
            Icon = LoadTrayIcon(),
            Visible = true,
            Text = "NitroQ Host"
        };

        _notifyIcon.DoubleClick += (s, e) => RestoreMainWindow();

        var contextMenu = new Forms.ContextMenuStrip();

        var openItem = new Forms.ToolStripMenuItem("Open Dashboard");
        openItem.Font = new Font(openItem.Font, System.Drawing.FontStyle.Bold);
        openItem.Click += (s, e) => RestoreMainWindow();
        contextMenu.Items.Add(openItem);

        contextMenu.Items.Add(new Forms.ToolStripSeparator());

        _statusMenuItem = new Forms.ToolStripMenuItem($"Agent: {_serviceManager.GetStatus()}");
        _statusMenuItem.Enabled = false;
        contextMenu.Items.Add(_statusMenuItem);

        var startServiceItem = new Forms.ToolStripMenuItem("Start Agent Service");
        startServiceItem.Click += async (s, e) =>
        {
            await _serviceManager.StartAsync();
            UpdateServiceStatus(_serviceManager.GetStatus());
        };
        contextMenu.Items.Add(startServiceItem);

        var stopServiceItem = new Forms.ToolStripMenuItem("Stop Agent Service");
        stopServiceItem.Click += async (s, e) =>
        {
            await _serviceManager.StopAsync();
            UpdateServiceStatus(_serviceManager.GetStatus());
        };
        contextMenu.Items.Add(stopServiceItem);

        contextMenu.Items.Add(new Forms.ToolStripSeparator());

        var exitItem = new Forms.ToolStripMenuItem("Exit Application");
        exitItem.Click += (s, e) =>
        {
            _notifyIcon.Visible = false;
            System.Windows.Application.Current.Shutdown();
        };
        contextMenu.Items.Add(exitItem);

        _notifyIcon.ContextMenuStrip = contextMenu;
    }

    public void UpdateServiceStatus(string status)
    {
        if (_statusMenuItem != null)
        {
            _statusMenuItem.Text = $"Agent: {status}";
        }
        if (_notifyIcon != null)
        {
            _notifyIcon.Text = $"NitroQ Host ({status})";
        }
    }

    public void ShowNotification(string title, string message, Forms.ToolTipIcon icon = Forms.ToolTipIcon.Info)
    {
        _notifyIcon?.ShowBalloonTip(3000, title, message, icon);
    }

    private void RestoreMainWindow()
    {
        if (_mainWindow == null) return;

        if (_mainWindow.WindowState == WindowState.Minimized)
        {
            _mainWindow.WindowState = WindowState.Normal;
        }

        _mainWindow.Show();
        _mainWindow.Activate();
        _mainWindow.Focus();
    }

    public void Dispose()
    {
        if (_notifyIcon != null)
        {
            _notifyIcon.Visible = false;
            _notifyIcon.Dispose();
            _notifyIcon = null;
        }
    }
}
