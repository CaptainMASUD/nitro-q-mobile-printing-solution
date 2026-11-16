using System.Diagnostics;
using System.IO;
using System.Windows.Input;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host.ViewModels;

public class SettingsViewModel : ViewModelBase
{
    private readonly ISettingsService _settingsService;

    private bool _startWithWindows;
    private bool _minimizeToTrayOnClose;
    private bool _startMinimized;
    private int _agentPort;
    private int _discoveryPort;
    private string _dataDirectory;
    private string _statusMessage = string.Empty;

    public bool StartWithWindows
    {
        get => _startWithWindows;
        set => SetField(ref _startWithWindows, value);
    }

    public bool MinimizeToTrayOnClose
    {
        get => _minimizeToTrayOnClose;
        set => SetField(ref _minimizeToTrayOnClose, value);
    }

    public bool StartMinimized
    {
        get => _startMinimized;
        set => SetField(ref _startMinimized, value);
    }

    public int AgentPort
    {
        get => _agentPort;
        set => SetField(ref _agentPort, value);
    }

    public int DiscoveryPort
    {
        get => _discoveryPort;
        set => SetField(ref _discoveryPort, value);
    }

    public string DataDirectory
    {
        get => _dataDirectory;
        set => SetField(ref _dataDirectory, value);
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set => SetField(ref _statusMessage, value);
    }

    public ICommand SaveSettingsCommand { get; }
    public ICommand OpenDataDirCommand { get; }

    public SettingsViewModel(ISettingsService settingsService)
    {
        _settingsService = settingsService;

        var s = _settingsService.Settings;
        _startWithWindows = s.StartWithWindows;
        _minimizeToTrayOnClose = s.MinimizeToTrayOnClose;
        _startMinimized = s.StartMinimized;
        _agentPort = s.AgentPort;
        _discoveryPort = s.DiscoveryPort;
        _dataDirectory = s.DataDirectory;

        SaveSettingsCommand = new RelayCommand(() =>
        {
            s.StartWithWindows = StartWithWindows;
            s.MinimizeToTrayOnClose = MinimizeToTrayOnClose;
            s.StartMinimized = StartMinimized;
            s.AgentPort = AgentPort;
            s.DiscoveryPort = DiscoveryPort;
            s.DataDirectory = DataDirectory;

            _settingsService.Save();
            StatusMessage = "Settings saved successfully.";
        });

        OpenDataDirCommand = new RelayCommand(() =>
        {
            try
            {
                var dir = Environment.ExpandEnvironmentVariables(DataDirectory);
                if (!Directory.Exists(dir))
                {
                    Directory.CreateDirectory(dir);
                }
                Process.Start(new ProcessStartInfo
                {
                    FileName = "explorer.exe",
                    Arguments = $"\"{dir}\"",
                    UseShellExecute = true
                });
            }
            catch (Exception ex)
            {
                StatusMessage = $"Could not open folder: {ex.Message}";
            }
        });
    }
}
