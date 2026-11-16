using System.Diagnostics;
using System.IO;
using System.Management;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public enum ShareAccessLevel
{
    ReadOnly,
    ReadWrite,
    FullControl
}

public interface ISmbShareManager
{
    Task<List<SharedFolderInfo>> GetSharedFoldersAsync();
    Task<(bool Success, string? Error)> CreateShareAsync(string name, string path, string description, ShareAccessLevel accessLevel = ShareAccessLevel.ReadOnly);
    Task<(bool Success, string? Error)> RemoveShareAsync(string name);
    void OpenFolder(string path);
}

public class WindowsSmbShareManager : ISmbShareManager
{
    public Task<List<SharedFolderInfo>> GetSharedFoldersAsync()
    {
        return Task.Run(() =>
        {
            var shares = new List<SharedFolderInfo>();
            try
            {
                using var searcher = new ManagementObjectSearcher("SELECT * FROM Win32_Share");
                foreach (ManagementObject obj in searcher.Get())
                {
                    var name = obj["Name"]?.ToString() ?? "";
                    var path = obj["Path"]?.ToString() ?? "";
                    var desc = obj["Description"]?.ToString() ?? "";
                    var typeVal = Convert.ToUInt32(obj["Type"] ?? 0);

                    // Type 0 is standard Disk Drive share. 0x80000000 are special administrative shares (C$, ADMIN$, IPC$).
                    bool isSpecial = (typeVal & 0x80000000) != 0 || name.EndsWith("$");
                    string typeDesc = (typeVal & 0x80000000) != 0 ? "Administrative Share" : "Shared Folder";

                    shares.Add(new SharedFolderInfo
                    {
                        Name = name,
                        Path = path,
                        Description = desc,
                        IsSpecial = isSpecial,
                        Type = typeDesc,
                        Exists = Directory.Exists(path)
                    });
                }
            }
            catch
            {
                // Fallback to net share command parsing if WMI is restricted
                shares = QueryNetSharesFallback();
            }

            return shares.OrderBy(s => s.IsSpecial).ThenBy(s => s.Name).ToList();
        });
    }

    public async Task<(bool Success, string? Error)> CreateShareAsync(
        string name,
        string path,
        string description,
        ShareAccessLevel accessLevel = ShareAccessLevel.ReadOnly)
    {
        return await Task.Run<(bool Success, string? Error)>(() =>
        {
            try
            {
                if (!Directory.Exists(path))
                {
                    return (false, $"Target path '{path}' does not exist on disk.");
                }

                // Least-privilege permission argument
                var permParam = accessLevel switch
                {
                    ShareAccessLevel.ReadOnly => "/grant:\"Authenticated Users\",read",
                    ShareAccessLevel.ReadWrite => "/grant:\"Authenticated Users\",change",
                    ShareAccessLevel.FullControl => "/grant:\"Authenticated Users\",full",
                    _ => "/grant:\"Authenticated Users\",read"
                };

                var psi = new ProcessStartInfo
                {
                    FileName = "net.exe",
                    Arguments = $"share \"{name}={path}\" {permParam} /remark:\"{description}\"",
                    UseShellExecute = true,
                    Verb = "runas",
                    WindowStyle = ProcessWindowStyle.Hidden
                };

                using var p = Process.Start(psi);
                p?.WaitForExit(10000);
                if (p?.ExitCode == 0)
                {
                    return (true, null);
                }
                return (false, $"Failed to create share. Command exited with code {p?.ExitCode}.");
            }
            catch (Exception ex)
            {
                return (false, ex.Message);
            }
        });
    }

    public async Task<(bool Success, string? Error)> RemoveShareAsync(string name)
    {
        return await Task.Run<(bool Success, string? Error)>(() =>
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "net.exe",
                    Arguments = $"share \"{name}\" /delete /y",
                    UseShellExecute = true,
                    Verb = "runas",
                    WindowStyle = ProcessWindowStyle.Hidden
                };

                using var p = Process.Start(psi);
                p?.WaitForExit(10000);
                if (p?.ExitCode == 0)
                {
                    return (true, null);
                }
                return (false, $"Failed to remove share. Command exited with code {p?.ExitCode}.");
            }
            catch (Exception ex)
            {
                return (false, ex.Message);
            }
        });
    }

    public void OpenFolder(string path)
    {
        try
        {
            if (Directory.Exists(path))
            {
                Process.Start(new ProcessStartInfo
                {
                    FileName = "explorer.exe",
                    Arguments = $"\"{path}\"",
                    UseShellExecute = true
                });
            }
        }
        catch
        {
            // log error
        }
    }

    private static List<SharedFolderInfo> QueryNetSharesFallback()
    {
        var list = new List<SharedFolderInfo>();
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "net.exe",
                Arguments = "share",
                RedirectStandardOutput = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };

            using var p = Process.Start(psi);
            if (p != null)
            {
                string output = p.StandardOutput.ReadToEnd();
                p.WaitForExit();

                var lines = output.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                bool inShares = false;
                foreach (var line in lines)
                {
                    if (line.StartsWith("-----"))
                    {
                        inShares = true;
                        continue;
                    }
                    if (line.Contains("The command completed successfully") || line.Contains("Command completed"))
                    {
                        break;
                    }
                    if (inShares && line.Length > 20)
                    {
                        var parts = line.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                        if (parts.Length >= 2)
                        {
                            var name = parts[0];
                            var path = parts[1];
                            list.Add(new SharedFolderInfo
                            {
                                Name = name,
                                Path = path,
                                IsSpecial = name.EndsWith("$"),
                                Type = name.EndsWith("$") ? "Administrative Share" : "Shared Folder",
                                Exists = Directory.Exists(path)
                            });
                        }
                    }
                }
            }
        }
        catch
        {
            // ignore
        }
        return list;
    }
}
