using System.ComponentModel;
using System.Windows;
using UniversalPrint.Host.Services;
using UniversalPrint.Host.ViewModels;

namespace UniversalPrint.Host;

public partial class MainWindow : Window
{
    private readonly ISettingsService _settingsService;
    private readonly ITrayIconService _trayIconService;

    public MainWindow(MainViewModel viewModel, ISettingsService settingsService, ITrayIconService trayIconService)
    {
        InitializeComponent();
        DataContext = viewModel;
        _settingsService = settingsService;
        _trayIconService = trayIconService;

        _trayIconService.Initialize(this);

        if (_settingsService.Settings.StartMinimized)
        {
            WindowState = WindowState.Minimized;
            Hide();
        }
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (_settingsService.Settings.MinimizeToTrayOnClose)
        {
            e.Cancel = true;
            Hide();
            _trayIconService.ShowNotification("Universal Print Host", "Application minimized to system tray. Double-click icon to restore.", System.Windows.Forms.ToolTipIcon.Info);
        }
        else
        {
            base.OnClosing(e);
        }
    }

    protected override void OnClosed(EventArgs e)
    {
        _trayIconService.Dispose();
        base.OnClosed(e);
    }
}
