using UniversalPrint.Agent.Security;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Files;

public interface IAgentFileService
{
    List<AgentShareEntry> GetAuthorizedShares(string deviceId);
    AgentFileListResponse ListEntries(string deviceId, string shareName, string? relativePath);
    (FileStream Stream, string FileName, string ContentType) OpenReadFile(string deviceId, string shareName, string relativePath);
    (string FullPath, string FileName) ResolvePrintableFile(string deviceId, string shareName, string relativePath);
    Task<AgentFileEntry> SaveUploadedFileAsync(string deviceId, string shareName, string? relativeFolder, string fileName, Stream content, long maxBytes, CancellationToken ct);
    AgentFileEntry CreateDirectory(string deviceId, string shareName, string? relativeFolder, string folderName);
    AgentFileEntry RenameEntry(string deviceId, string shareName, string relativePath, string newName);
    void DeleteEntry(string deviceId, string shareName, string relativePath);
}

public class AgentFileService : IAgentFileService
{
    private readonly ISecurityPolicyService _securityPolicy;

    public AgentFileService(ISecurityPolicyService securityPolicy)
    {
        _securityPolicy = securityPolicy;
    }

    public List<AgentShareEntry> GetAuthorizedShares(string deviceId)
    {
        return _securityPolicy.GetAuthorizedSharesForDevice(deviceId);
    }

    public AgentFileListResponse ListEntries(string deviceId, string shareName, string? relativePath)
    {
        var rule = ResolveShareRule(deviceId, shareName, requireWrite: false);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var cleanRel = NormalizeRelativePath(relativePath);
        var targetDir = ResolveSafeSubPath(root, cleanRel, expectDirectory: true);

        if (!Directory.Exists(targetDir))
        {
            throw new DirectoryNotFoundException($"Folder '{cleanRel}' was not found in share '{rule.Name}'.");
        }

        EnsureNoReparsePointAlongPath(root, targetDir);

        var di = new DirectoryInfo(targetDir);
        var entries = new List<AgentFileEntry>();

        foreach (var sub in di.EnumerateDirectories())
        {
            if ((sub.Attributes & FileAttributes.Hidden) != 0 ||
                (sub.Attributes & FileAttributes.System) != 0 ||
                (sub.Attributes & FileAttributes.ReparsePoint) != 0)
            {
                continue;
            }

            entries.Add(new AgentFileEntry
            {
                Name = sub.Name,
                RelativePath = JoinRelative(cleanRel, sub.Name),
                IsDirectory = true,
                SizeBytes = 0,
                LastModifiedUtc = sub.LastWriteTimeUtc,
                Extension = string.Empty
            });
        }

        foreach (var file in di.EnumerateFiles())
        {
            if ((file.Attributes & FileAttributes.Hidden) != 0 ||
                (file.Attributes & FileAttributes.System) != 0 ||
                (file.Attributes & FileAttributes.ReparsePoint) != 0)
            {
                continue;
            }

            entries.Add(new AgentFileEntry
            {
                Name = file.Name,
                RelativePath = JoinRelative(cleanRel, file.Name),
                IsDirectory = false,
                SizeBytes = file.Length,
                LastModifiedUtc = file.LastWriteTimeUtc,
                Extension = file.Extension.TrimStart('.').ToLowerInvariant()
            });
        }

        entries = entries
            .OrderByDescending(e => e.IsDirectory)
            .ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();

        var shares = _securityPolicy.GetAuthorizedSharesForDevice(deviceId);
        var shareDto = shares.FirstOrDefault(s => string.Equals(s.Id, rule.Id, StringComparison.OrdinalIgnoreCase));

        return new AgentFileListResponse
        {
            Share = rule.Name,
            CurrentPath = cleanRel,
            CanWrite = shareDto?.CanWrite ?? false,
            Entries = entries
        };
    }

    public (FileStream Stream, string FileName, string ContentType) OpenReadFile(string deviceId, string shareName, string relativePath)
    {
        var (targetFile, name) = ResolvePrintableFile(deviceId, shareName, relativePath);
        var stream = new FileStream(targetFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        return (stream, name, ResolveContentType(name));
    }

    public (string FullPath, string FileName) ResolvePrintableFile(string deviceId, string shareName, string relativePath)
    {
        if (string.IsNullOrWhiteSpace(relativePath))
        {
            throw new ArgumentException("File path is required.", nameof(relativePath));
        }

        var rule = ResolveShareRule(deviceId, shareName, requireWrite: false);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var targetFile = ResolveSafeSubPath(root, relativePath, expectDirectory: false);

        EnsureNoReparsePointAlongPath(root, Path.GetDirectoryName(targetFile) ?? root);

        if (!File.Exists(targetFile))
        {
            throw new FileNotFoundException("Requested file was not found.", relativePath);
        }

        var attrs = File.GetAttributes(targetFile);
        if ((attrs & FileAttributes.ReparsePoint) != 0)
        {
            throw new UnauthorizedAccessException("Symbolic links cannot be accessed across shares.");
        }

        return (targetFile, Path.GetFileName(targetFile));
    }

    public async Task<AgentFileEntry> SaveUploadedFileAsync(
        string deviceId,
        string shareName,
        string? relativeFolder,
        string fileName,
        Stream content,
        long maxBytes,
        CancellationToken ct)
    {
        var safeName = SanitizeFileName(fileName);
        if (string.IsNullOrWhiteSpace(safeName))
        {
            throw new ArgumentException("A valid file name is required.", nameof(fileName));
        }

        var rule = ResolveShareRule(deviceId, shareName, requireWrite: true);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var dirRel = NormalizeRelativePath(relativeFolder);
        var dirFull = ResolveSafeSubPath(root, dirRel, expectDirectory: true);
        if (!Directory.Exists(dirFull))
        {
            throw new DirectoryNotFoundException("Destination folder does not exist.");
        }

        EnsureNoReparsePointAlongPath(root, dirFull);

        var destRel = JoinRelative(dirRel, safeName);
        var destFull = ResolveSafeSubPath(root, destRel, expectDirectory: false);

        if (File.Exists(destFull))
        {
            var existingAttrs = File.GetAttributes(destFull);
            if ((existingAttrs & FileAttributes.ReparsePoint) != 0)
            {
                throw new UnauthorizedAccessException("Cannot overwrite a symbolic link.");
            }
            var baseName = Path.GetFileNameWithoutExtension(safeName);
            var ext = Path.GetExtension(safeName);
            var stamp = DateTime.Now.ToString("yyyyMMdd_HHmmss");
            safeName = $"{baseName}_{stamp}{ext}";
            destRel = JoinRelative(dirRel, safeName);
            destFull = ResolveSafeSubPath(root, destRel, expectDirectory: false);
        }

        long written = 0;
        var buffer = new byte[81920];
        try
        {
            await using var fs = new FileStream(destFull, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            while (true)
            {
                var read = await content.ReadAsync(buffer.AsMemory(0, buffer.Length), ct);
                if (read <= 0) break;
                written += read;
                if (written > maxBytes)
                {
                    throw new InvalidOperationException($"Uploaded file exceeds limit of {maxBytes / (1024 * 1024)} MB.");
                }
                await fs.WriteAsync(buffer.AsMemory(0, read), ct);
            }
        }
        catch
        {
            try
            {
                if (File.Exists(destFull)) File.Delete(destFull);
            }
            catch { }
            throw;
        }

        var fi = new FileInfo(destFull);
        return new AgentFileEntry
        {
            Name = fi.Name,
            RelativePath = destRel,
            IsDirectory = false,
            SizeBytes = fi.Length,
            LastModifiedUtc = fi.LastWriteTimeUtc,
            Extension = fi.Extension.TrimStart('.').ToLowerInvariant()
        };
    }

    public AgentFileEntry CreateDirectory(string deviceId, string shareName, string? relativeFolder, string folderName)
    {
        var safeFolder = SanitizeFileName(folderName);
        if (string.IsNullOrWhiteSpace(safeFolder))
        {
            throw new ArgumentException("A valid folder name is required.", nameof(folderName));
        }

        var rule = ResolveShareRule(deviceId, shareName, requireWrite: true);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var parentRel = NormalizeRelativePath(relativeFolder);
        var parentFull = ResolveSafeSubPath(root, parentRel, expectDirectory: true);
        if (!Directory.Exists(parentFull))
        {
            throw new DirectoryNotFoundException("Parent folder does not exist.");
        }

        EnsureNoReparsePointAlongPath(root, parentFull);

        var targetRel = JoinRelative(parentRel, safeFolder);
        var targetFull = ResolveSafeSubPath(root, targetRel, expectDirectory: true);

        var di = Directory.CreateDirectory(targetFull);
        return new AgentFileEntry
        {
            Name = di.Name,
            RelativePath = targetRel,
            IsDirectory = true,
            SizeBytes = 0,
            LastModifiedUtc = di.LastWriteTimeUtc,
            Extension = string.Empty
        };
    }

    public AgentFileEntry RenameEntry(string deviceId, string shareName, string relativePath, string newName)
    {
        var safeNewName = SanitizeFileName(newName);
        if (string.IsNullOrWhiteSpace(safeNewName))
        {
            throw new ArgumentException("A valid new name is required.", nameof(newName));
        }

        var rule = ResolveShareRule(deviceId, shareName, requireWrite: true);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var cleanRel = NormalizeRelativePath(relativePath);
        if (string.IsNullOrEmpty(cleanRel))
        {
            throw new ArgumentException("Target file or folder path is required.", nameof(relativePath));
        }

        var sourceFull = ResolveSafeSubPath(root, cleanRel, expectDirectory: false);
        var parentFull = Path.GetDirectoryName(sourceFull) ?? root;
        EnsureNoReparsePointAlongPath(root, parentFull);

        var parentRel = NormalizeRelativePath(Path.GetRelativePath(root, parentFull).Replace('\\', '/'));
        if (parentRel == ".") parentRel = string.Empty;
        var destRel = JoinRelative(parentRel, safeNewName);
        var destFull = ResolveSafeSubPath(root, destRel, expectDirectory: false);

        var isDir = Directory.Exists(sourceFull);
        var isFile = !isDir && File.Exists(sourceFull);
        if (!isDir && !isFile)
        {
            throw new FileNotFoundException("Requested file or folder was not found.", cleanRel);
        }

        if ((File.GetAttributes(sourceFull) & FileAttributes.ReparsePoint) != 0)
        {
            throw new UnauthorizedAccessException("Symbolic links and junctions cannot be renamed.");
        }

        if (!string.Equals(sourceFull, destFull, StringComparison.OrdinalIgnoreCase) &&
            (File.Exists(destFull) || Directory.Exists(destFull)))
        {
            throw new InvalidOperationException($"An item named '{safeNewName}' already exists in this folder.");
        }

        if (isDir)
        {
            Directory.Move(sourceFull, destFull);
            var di = new DirectoryInfo(destFull);
            return new AgentFileEntry
            {
                Name = di.Name,
                RelativePath = destRel,
                IsDirectory = true,
                SizeBytes = 0,
                LastModifiedUtc = di.LastWriteTimeUtc,
                Extension = string.Empty
            };
        }

        File.Move(sourceFull, destFull);
        var fi = new FileInfo(destFull);
        return new AgentFileEntry
        {
            Name = fi.Name,
            RelativePath = destRel,
            IsDirectory = false,
            SizeBytes = fi.Length,
            LastModifiedUtc = fi.LastWriteTimeUtc,
            Extension = fi.Extension.TrimStart('.').ToLowerInvariant()
        };
    }

    public void DeleteEntry(string deviceId, string shareName, string relativePath)
    {
        var rule = ResolveShareRule(deviceId, shareName, requireWrite: true);
        var root = Path.GetFullPath(rule.Path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var cleanRel = NormalizeRelativePath(relativePath);
        if (string.IsNullOrEmpty(cleanRel))
        {
            throw new UnauthorizedAccessException("The root shared folder itself cannot be deleted from mobile.");
        }

        var targetFull = ResolveSafeSubPath(root, cleanRel, expectDirectory: false);
        var parentFull = Path.GetDirectoryName(targetFull) ?? root;
        EnsureNoReparsePointAlongPath(root, parentFull);

        var isDir = Directory.Exists(targetFull);
        var isFile = !isDir && File.Exists(targetFull);
        if (!isDir && !isFile)
        {
            throw new FileNotFoundException("Requested file or folder was not found.", cleanRel);
        }

        if ((File.GetAttributes(targetFull) & FileAttributes.ReparsePoint) != 0)
        {
            throw new UnauthorizedAccessException("Symbolic links and junctions cannot be deleted through NitroQ.");
        }

        if (isDir)
        {
            EnsureNoReparsePointInSubtree(targetFull);
            Directory.Delete(targetFull, recursive: true);
        }
        else
        {
            File.Delete(targetFull);
        }
    }

    private static void EnsureNoReparsePointInSubtree(string directory)
    {
        foreach (var entry in Directory.EnumerateFileSystemEntries(directory, "*", SearchOption.AllDirectories))
        {
            if ((File.GetAttributes(entry) & FileAttributes.ReparsePoint) != 0)
            {
                throw new UnauthorizedAccessException("Cannot delete a folder containing symbolic links or junctions.");
            }
        }
    }

    private AuthorizedFolderRule ResolveShareRule(string deviceId, string shareName, bool requireWrite)
    {
        if (string.IsNullOrWhiteSpace(shareName))
        {
            throw new ArgumentException("Share name is required.", nameof(shareName));
        }

        var rule = _securityPolicy.ResolveAuthorizedFolderForDevice(deviceId, shareName, requireWrite, out var denyReason);
        if (rule == null)
        {
            throw new UnauthorizedAccessException(denyReason ?? $"Folder '{shareName}' is not authorized.");
        }

        if (IsSensitiveSystemPath(rule.Path) || IsBroadUserProfileRoot(rule.Path))
        {
            throw new UnauthorizedAccessException($"Folder '{rule.Name}' points to a protected path.");
        }

        return rule;
    }

    public static string ResolveSafeSubPath(string normalizedShareRoot, string? relativePath, bool expectDirectory)
    {
        var root = Path.GetFullPath(normalizedShareRoot)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var rel = NormalizeRelativePath(relativePath);

        if (string.IsNullOrEmpty(rel))
        {
            if (!expectDirectory)
            {
                throw new ArgumentException("A file path is required.");
            }
            return root;
        }

        if (Path.IsPathRooted(rel) || rel.Contains(':') || rel.StartsWith(@"\\") || rel.StartsWith("//"))
        {
            throw new UnauthorizedAccessException("Absolute or rooted paths are not allowed.");
        }

        var segments = rel.Split(['/', '\\'], StringSplitOptions.RemoveEmptyEntries);
        foreach (var seg in segments)
        {
            if (seg == "." || seg == ".." || seg.Contains(".."))
            {
                throw new UnauthorizedAccessException("Path traversal sequences are prohibited.");
            }
        }

        var combined = Path.GetFullPath(Path.Combine([root, .. segments]))
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

        if (!combined.Equals(root, StringComparison.OrdinalIgnoreCase) &&
            !combined.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
        {
            throw new UnauthorizedAccessException("Resolved path escapes authorized share boundary.");
        }

        return combined;
    }

    public static void EnsureNoReparsePointAlongPath(string normalizedRoot, string targetDirectory)
    {
        var root = Path.GetFullPath(normalizedRoot).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var current = Path.GetFullPath(targetDirectory).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

        if (Directory.Exists(root))
        {
            var rootAttrs = File.GetAttributes(root);
            if ((rootAttrs & FileAttributes.ReparsePoint) != 0)
            {
                throw new UnauthorizedAccessException("Authorized share root cannot be a symbolic link or junction.");
            }
        }

        while (current.Length > root.Length &&
               current.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
        {
            if (Directory.Exists(current))
            {
                var attrs = File.GetAttributes(current);
                if ((attrs & FileAttributes.ReparsePoint) != 0)
                {
                    throw new UnauthorizedAccessException("Symbolic links and directory junctions cannot be traversed.");
                }
            }

            var parent = Path.GetDirectoryName(current);
            if (string.IsNullOrEmpty(parent) || string.Equals(parent, current, StringComparison.OrdinalIgnoreCase))
            {
                break;
            }
            current = parent.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
    }

    public static bool IsBroadUserProfileRoot(string path)
    {
        if (string.IsNullOrWhiteSpace(path)) return true;
        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        catch
        {
            return true;
        }

        var userProfile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (!string.IsNullOrWhiteSpace(userProfile))
        {
            var normUser = Path.GetFullPath(userProfile).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (fullPath.Equals(normUser, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }

            var usersParent = Directory.GetParent(normUser)?.FullName?.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (!string.IsNullOrWhiteSpace(usersParent) &&
                fullPath.Equals(usersParent, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        var rootDrive = Path.GetPathRoot(fullPath);
        if (!string.IsNullOrWhiteSpace(rootDrive))
        {
            var stdUsers = Path.Combine(rootDrive, "Users").TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (fullPath.Equals(stdUsers, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }

            // When running under LocalSystem, SpecialFolder.UserProfile points to systemprofile,
            // so also block immediate child profile roots such as C:\Users\<username> while
            // still allowing specific subfolders (e.g. C:\Users\<username>\Documents\TeamShare).
            var parentDir = Directory.GetParent(fullPath)?.FullName?.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (!string.IsNullOrWhiteSpace(parentDir) &&
                parentDir.Equals(stdUsers, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        return false;
    }

    public static bool IsSensitiveSystemPath(string path)
    {
        if (string.IsNullOrWhiteSpace(path)) return true;
        string fullPath;
        try
        {
            fullPath = Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        catch
        {
            return true;
        }

        var root = Path.GetPathRoot(fullPath)?.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (string.Equals(fullPath, root, StringComparison.OrdinalIgnoreCase)) return true;

        var protectedRoots = new[]
        {
            Environment.GetFolderPath(Environment.SpecialFolder.Windows),
            Environment.GetFolderPath(Environment.SpecialFolder.System),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)
        };

        foreach (var p in protectedRoots)
        {
            if (string.IsNullOrWhiteSpace(p)) continue;
            var norm = Path.GetFullPath(p).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (fullPath.Equals(norm, StringComparison.OrdinalIgnoreCase) ||
                fullPath.StartsWith(norm + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        var lower = fullPath.ToLowerInvariant();
        return lower.Contains("$recycle.bin") || lower.Contains("system volume information");
    }

    private static string NormalizeRelativePath(string? relativePath)
    {
        if (string.IsNullOrWhiteSpace(relativePath)) return string.Empty;
        return relativePath.Replace('\\', '/').Trim().Trim('/');
    }

    private static string JoinRelative(string parent, string child) =>
        string.IsNullOrEmpty(parent) ? child : $"{parent}/{child}";

    private static string SanitizeFileName(string raw)
    {
        var name = Path.GetFileName(raw?.Trim() ?? string.Empty);
        if (string.IsNullOrWhiteSpace(name) || name == "." || name == "..") return string.Empty;
        foreach (var bad in Path.GetInvalidFileNameChars())
        {
            name = name.Replace(bad, '_');
        }
        return name.Replace(':', '_');
    }

    private static string ResolveContentType(string fileName)
    {
        return Path.GetExtension(fileName).ToLowerInvariant() switch
        {
            ".pdf" => "application/pdf",
            ".png" => "image/png",
            ".jpg" or ".jpeg" => "image/jpeg",
            ".txt" or ".log" => "text/plain",
            ".csv" => "text/csv",
            ".html" or ".htm" => "text/html",
            ".docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            ".xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            _ => "application/octet-stream"
        };
    }
}
