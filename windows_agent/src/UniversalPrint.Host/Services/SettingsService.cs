using System.IO;
using System.Text.Json;
using Microsoft.Win32;
using UniversalPrint.Host.Models;
using UniversalPrint.Shared.Common;

namespace UniversalPrint.Host.Services;

public interface ISettingsService
{
    AppSettings Settings { get; }
    void Save();
    void ApplyWindowsStartup(bool enable);
    bool IsRegisteredForWindowsStartup();
}

public class SettingsService : ISettingsService
{
    private readonly string _settingsFilePath;
    private AppSettings _settings;

    public AppSettings Settings => _settings;

    public SettingsService()
    {
        var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        var dir = Path.Combine(appData, "UniversalPrintHost");
        Directory.CreateDirectory(dir);
        _settingsFilePath = Path.Combine(dir, "settings.json");

        _settings = LoadSettings();
        _settings.StartWithWindows = IsRegisteredForWindowsStartup();
    }

    private AppSettings LoadSettings()
    {
        try
        {
            if (File.Exists(_settingsFilePath))
            {
                var json = File.ReadAllText(_settingsFilePath);
                return JsonSerializer.Deserialize<AppSettings>(json) ?? new AppSettings();
            }
        }
        catch
        {
            // fallback to defaults
        }
        return new AppSettings();
    }

    public void Save()
    {
        try
        {
            var json = JsonSerializer.Serialize(_settings, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(_settingsFilePath, json);
            ApplyWindowsStartup(_settings.StartWithWindows);
        }
        catch
        {
            // log error
        }
    }

    public void ApplyWindowsStartup(bool enable)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(AgentConstants.RegistryRunKey, true);
            if (key == null) return;

            if (enable)
            {
                var exePath = Environment.ProcessPath ?? System.Diagnostics.Process.GetCurrentProcess().MainModule?.FileName;
                if (!string.IsNullOrEmpty(exePath))
                {
                    key.SetValue(AgentConstants.AppRunValueName, $"\"{exePath}\" --minimized");
                }
            }
            else
            {
                key.DeleteValue(AgentConstants.AppRunValueName, false);
            }
        }
        catch
        {
            // Ignore registry permissions failure
        }
    }

    public bool IsRegisteredForWindowsStartup()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(AgentConstants.RegistryRunKey, false);
            var val = key?.GetValue(AgentConstants.AppRunValueName);
            return val != null;
        }
        catch
        {
            return false;
        }
    }
}
