using System.Diagnostics;
using System.ServiceProcess;
using UniversalPrint.Shared.Common;

namespace UniversalPrint.Host.Services;

public interface IServiceManager
{
    string ServiceName { get; }
    string GetStatus();
    bool IsInstalled();
    Task<bool> StartAsync();
    Task<bool> StopAsync();
    Task<bool> RestartAsync();
}

public class WindowsServiceManager : IServiceManager
{
    public string ServiceName => AgentConstants.ServiceName;

    public bool IsInstalled()
    {
        try
        {
            var services = ServiceController.GetServices();
            return services.Any(s => string.Equals(s.ServiceName, ServiceName, StringComparison.OrdinalIgnoreCase));
        }
        catch
        {
            return false;
        }
    }

    public string GetStatus()
    {
        try
        {
            if (!IsInstalled())
            {
                return "Not Installed";
            }

            using var sc = new ServiceController(ServiceName);
            return sc.Status switch
            {
                ServiceControllerStatus.Running => "Running",
                ServiceControllerStatus.Stopped => "Stopped",
                ServiceControllerStatus.Paused => "Paused",
                ServiceControllerStatus.StartPending => "Starting...",
                ServiceControllerStatus.StopPending => "Stopping...",
                _ => sc.Status.ToString()
            };
        }
        catch (Exception ex)
        {
            return $"Error ({ex.Message})";
        }
    }

    public async Task<bool> StartAsync()
    {
        try
        {
            if (!IsInstalled()) return false;
            using var sc = new ServiceController(ServiceName);
            if (sc.Status == ServiceControllerStatus.Running) return true;

            try
            {
                sc.Start();
                await Task.Run(() => sc.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(10)));
                return true;
            }
            catch
            {
                // Try elevated sc.exe command
                return await RunElevatedScAsync("start");
            }
        }
        catch
        {
            return false;
        }
    }

    public async Task<bool> StopAsync()
    {
        try
        {
            if (!IsInstalled()) return false;
            using var sc = new ServiceController(ServiceName);
            if (sc.Status == ServiceControllerStatus.Stopped) return true;

            try
            {
                sc.Stop();
                await Task.Run(() => sc.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(10)));
                return true;
            }
            catch
            {
                // Try elevated sc.exe command
                return await RunElevatedScAsync("stop");
            }
        }
        catch
        {
            return false;
        }
    }

    public async Task<bool> RestartAsync()
    {
        await StopAsync();
        await Task.Delay(1000);
        return await StartAsync();
    }

    private static async Task<bool> RunElevatedScAsync(string action)
    {
        return await Task.Run(() =>
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "sc.exe",
                    Arguments = $"{action} {AgentConstants.ServiceName}",
                    UseShellExecute = true,
                    Verb = "runas",
                    WindowStyle = ProcessWindowStyle.Hidden
                };

                using var p = Process.Start(psi);
                p?.WaitForExit(10000);
                return p?.ExitCode == 0;
            }
            catch
            {
                return false;
            }
        });
    }
}
