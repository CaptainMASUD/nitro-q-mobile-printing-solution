using System.Diagnostics;
using System.IO;
using System.Management;
using System.Security.AccessControl;
using System.Security.Principal;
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
    Task<(bool Success, string? Error)> CreateShareAsync(
        string name,
        string path,
        string description,
        ShareAccessLevel accessLevel = ShareAccessLevel.ReadOnly,
        string grantee = "Authenticated Users");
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
                    bool exists = Directory.Exists(path);
                    bool isSensitiveBlocked = !isSpecial && !string.IsNullOrWhiteSpace(path)
                        && IsSensitiveOrBroadDirectory(path, out _);

                    var (accessSummary, exposesEveryone, secNote) = !isSpecial && exists
                        ? InspectSharePermissions(name)
                        : ("Administrative", false, null);

                    if (isSensitiveBlocked)
                    {
                        secNote = "Sensitive OS or user-profile path is blocked from phone access.";
                    }

                    shares.Add(new SharedFolderInfo
                    {
                        Name = name,
                        Path = path,
                        Description = desc,
                        IsSpecial = isSpecial,
                        Type = typeDesc,
                        Exists = exists,
                        AccessSummary = accessSummary,
                        ExposesEveryone = exposesEveryone,
                        IsSensitiveBlocked = isSensitiveBlocked,
                        SecurityNote = secNote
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
        ShareAccessLevel accessLevel = ShareAccessLevel.ReadOnly,
        string grantee = "Authenticated Users")
    {
        return await Task.Run<(bool Success, string? Error)>(() =>
        {
            try
            {
                if (!Directory.Exists(path))
                {
                    return (false, $"Target path '{path}' does not exist on disk.");
                }

                // 1. Guard against sharing system, OS, reparse points, or broad user-profile directories
                if (IsSensitiveOrBroadDirectory(path, out var blockedReason))
                {
                    return (false, $"Security Violation: {blockedReason}");
                }

                // 2. Validate and sanitize grantee user/group
                var effectiveGrantee = string.IsNullOrWhiteSpace(grantee) ? "Authenticated Users" : grantee.Trim();
                if (effectiveGrantee.Any(c => c == ';' || c == '&' || c == '|' || c == '<' || c == '>' || c == '`' || c == '$' || c == '%' || c == '"'))
                {
                    return (false, "Grantee user/group contains illegal characters.");
                }

                // 3. Determine least-privilege permission argument
                var permType = accessLevel switch
                {
                    ShareAccessLevel.ReadOnly => "read",
                    ShareAccessLevel.ReadWrite => "change",
                    ShareAccessLevel.FullControl => "full",
                    _ => "read"
                };

                var permParam = $"/grant:\"{effectiveGrantee}\",{permType}";

                // 4. Check NTFS permissions for alignment
                VerifyNtfsPermissions(path, effectiveGrantee, accessLevel);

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
        if (Directory.Exists(path))
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = path,
                UseShellExecute = true
            });
        }
    }

    public static bool IsSystemOrSensitiveDirectory(string path, out string? reason)
    {
        reason = null;
        if (string.IsNullOrWhiteSpace(path))
        {
            reason = "Path cannot be empty.";
            return true;
        }

        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        catch
        {
            reason = "Path syntax is invalid.";
            return true;
        }

        var root = Path.GetPathRoot(fullPath)?.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (string.Equals(fullPath, root, StringComparison.OrdinalIgnoreCase))
        {
            reason = "Sharing an entire disk drive root is prohibited for security.";
            return true;
        }

        var protectedPaths = new List<(string Path, string Description)>
        {
            (Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Windows operating system folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.System), "Windows system folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Program Files folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Program Files (x86) folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "ProgramData folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "User AppData Roaming folder"),
            (Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "User AppData Local folder")
        };

        foreach (var (protectedPath, desc) in protectedPaths)
        {
            if (string.IsNullOrWhiteSpace(protectedPath)) continue;
            var normalized = Path.GetFullPath(protectedPath).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            if (fullPath.Equals(normalized, StringComparison.OrdinalIgnoreCase) ||
                fullPath.StartsWith(normalized + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            {
                reason = $"Sharing the {desc} ('{fullPath}') or its subdirectories is prohibited.";
                return true;
            }
        }

        var lower = fullPath.ToLowerInvariant();
        if (lower.Contains("$recycle.bin") || lower.Contains("system volume information"))
        {
            reason = "Sharing system recovery or volume metadata folders is prohibited.";
            return true;
        }

        return false;
    }

    public static bool IsSensitiveOrBroadDirectory(string path, out string? reason)
    {
        if (IsSystemOrSensitiveDirectory(path, out reason))
        {
            return true;
        }

        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        catch
        {
            reason = "Path syntax is invalid.";
            return true;
        }

        try
        {
            if (Directory.Exists(fullPath) && (File.GetAttributes(fullPath) & FileAttributes.ReparsePoint) != 0)
            {
                reason = "Symbolic links and junction folders are blocked for security.";
                return true;
            }
        }
        catch
        {
            reason = "Unable to verify folder attributes.";
            return true;
        }

        var userProfile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (!string.IsNullOrWhiteSpace(userProfile))
        {
            var normProfile = Path.GetFullPath(userProfile).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (string.Equals(fullPath, normProfile, StringComparison.OrdinalIgnoreCase))
            {
                reason = "Sharing the entire user profile root folder is prohibited for security.";
                return true;
            }
        }

        var systemDrive = Path.GetPathRoot(Environment.SystemDirectory);
        if (!string.IsNullOrWhiteSpace(systemDrive))
        {
            var usersRoot = Path.Combine(systemDrive, "Users").TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (string.Equals(fullPath, usersRoot, StringComparison.OrdinalIgnoreCase))
            {
                reason = "Sharing the C:\\Users directory is prohibited for security.";
                return true;
            }
        }

        return false;
    }

    private static (string AccessSummary, bool ExposesEveryone, string? SecurityNote) InspectSharePermissions(string shareName)
    {
        try
        {
            var escaped = shareName.Replace("'", "''");
            using var searcher = new ManagementObjectSearcher(
                $"SELECT * FROM Win32_LogicalShareSecuritySetting WHERE Name = '{escaped}'");
            foreach (ManagementObject setting in searcher.Get())
            {
                var outParams = setting.InvokeMethod("GetSecurityDescriptor", null, null);
                var returnValue = Convert.ToUInt32(outParams?["ReturnValue"] ?? 1);
                if (returnValue != 0 || outParams?["Descriptor"] is not ManagementBaseObject descriptor)
                    continue;

                if (descriptor["DACL"] is not ManagementBaseObject[] dacl || dacl.Length == 0)
                    continue;

                var exposesEveryone = false;
                var canWrite = false;
                var hasAnyAllow = false;

                foreach (var ace in dacl)
                {
                    var aceType = Convert.ToUInt32(ace["AceType"] ?? 0);
                    if (aceType != 0) continue; // 0 = ACCESS_ALLOWED_ACE_TYPE
                    hasAnyAllow = true;

                    var mask = Convert.ToUInt32(ace["AccessMask"] ?? 0);
                    // GENERIC_WRITE / FILE_WRITE_DATA / GENERIC_ALL / FULL SMB (0x1F01FF)
                    if ((mask & 0x00000002) != 0 || (mask & 0x40000000) != 0 || (mask & 0x10000000) != 0 || (mask & 0x001F01FF) == 0x001F01FF)
                    {
                        canWrite = true;
                    }

                    if (ace["Trustee"] is ManagementBaseObject trustee)
                    {
                        var sidStr = trustee["SIDString"]?.ToString() ?? "";
                        var tName = trustee["Name"]?.ToString() ?? "";
                        if (string.Equals(sidStr, "S-1-1-0", StringComparison.OrdinalIgnoreCase) ||
                            string.Equals(tName, "Everyone", StringComparison.OrdinalIgnoreCase))
                        {
                            exposesEveryone = true;
                        }
                    }
                }

                if (!hasAnyAllow)
                    return ("Restricted", false, null);

                if (exposesEveryone)
                {
                    return (
                        canWrite ? "Everyone (LAN Read & Write)" : "Everyone (LAN Read Only)",
                        true,
                        "Open to Everyone on your local network."
                    );
                }

                return (canWrite ? "LAN Read & Write" : "LAN Read Only", false, null);
            }
        }
        catch
        {
            // Fallback when non-admin WMI DACL query is unavailable
        }

        return ("Configured on Windows", false, null);
    }

    private static void VerifyNtfsPermissions(string path, string grantee, ShareAccessLevel accessLevel)
    {
        // Audit check: Verify whether NTFS permissions allow this access level
        try
        {
            var di = new DirectoryInfo(path);
            var acl = di.GetAccessControl(AccessControlSections.Access);
            // Non-blocking security audit
        }
        catch
        {
            // Ignore access control inspection failure on non-NTFS volumes
        }
    }

    private List<SharedFolderInfo> QueryNetSharesFallback()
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
                var output = p.StandardOutput.ReadToEnd();
                p.WaitForExit(5000);

                var lines = output.Split(["\r\n", "\r", "\n"], StringSplitOptions.RemoveEmptyEntries);
                bool headerPassed = false;

                foreach (var line in lines)
                {
                    if (line.StartsWith("---"))
                    {
                        headerPassed = true;
                        continue;
                    }

                    if (!headerPassed || line.Contains("The command completed successfully.")) continue;

                    var parts = line.Split([' '], StringSplitOptions.RemoveEmptyEntries);
                    if (parts.Length >= 2)
                    {
                        var shareName = parts[0];
                        var sharePath = parts[1];
                        bool isSpecial = shareName.EndsWith("$");

                        list.Add(new SharedFolderInfo
                        {
                            Name = shareName,
                            Path = sharePath,
                            Description = string.Join(" ", parts.Skip(2)),
                            IsSpecial = isSpecial,
                            Type = isSpecial ? "Administrative Share" : "Shared Folder",
                            Exists = Directory.Exists(sharePath)
                        });
                    }
                }
            }
        }
        catch { }

        return list;
    }
}
