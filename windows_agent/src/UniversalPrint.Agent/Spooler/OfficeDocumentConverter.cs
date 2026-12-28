using System.Diagnostics;

namespace UniversalPrint.Agent.Spooler;

public sealed record OfficeConversionResult(
    bool Success,
    byte[]? PdfBytes,
    string? Error = null,
    bool ConverterUnavailable = false,
    bool UnsupportedFormat = false);

public interface IOfficeDocumentConverter
{
    bool IsAvailable { get; }
    string? FindSofficePath();
    bool IsSupportedExtension(string? fileNameOrExtension);
    Task<OfficeConversionResult> ConvertToPdfAsync(
        byte[] inputBytes,
        string fileName,
        CancellationToken cancellationToken = default);
}

public sealed class OfficeDocumentConverter : IOfficeDocumentConverter
{
    private static readonly HashSet<string> SupportedExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".doc",
        ".docx",
        ".rtf",
        ".xls",
        ".xlsx",
        ".xlsm",
    };

    private static readonly TimeSpan ConversionTimeout = TimeSpan.FromSeconds(25);
    public const int MaxInputBytes = 35 * 1024 * 1024;

    private readonly SemaphoreSlim _concurrencyGate = new(2, 2);
    private readonly string? _explicitSofficePath;

    public OfficeDocumentConverter(string? explicitSofficePath = null)
    {
        _explicitSofficePath = explicitSofficePath;
    }

    public bool IsAvailable => !string.IsNullOrWhiteSpace(FindSofficePath());

    public bool IsSupportedExtension(string? fileNameOrExtension)
    {
        if (string.IsNullOrWhiteSpace(fileNameOrExtension)) return false;
        var trimmed = fileNameOrExtension.Trim();
        var ext = trimmed.StartsWith('.') ? trimmed : Path.GetExtension(trimmed);
        return !string.IsNullOrWhiteSpace(ext) && SupportedExtensions.Contains(ext);
    }

    public string? FindSofficePath()
    {
        if (!string.IsNullOrWhiteSpace(_explicitSofficePath))
        {
            return File.Exists(_explicitSofficePath) ? _explicitSofficePath : null;
        }

        var candidates = new List<string>();
        var programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        if (!string.IsNullOrWhiteSpace(programFiles))
        {
            candidates.Add(Path.Combine(programFiles, "LibreOffice", "program", "soffice.exe"));
        }
        var programFilesX86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        if (!string.IsNullOrWhiteSpace(programFilesX86))
        {
            candidates.Add(Path.Combine(programFilesX86, "LibreOffice", "program", "soffice.exe"));
        }

        var pathEnv = Environment.GetEnvironmentVariable("PATH") ?? string.Empty;
        foreach (var dir in pathEnv.Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
        {
            candidates.Add(Path.Combine(dir.Trim().Trim('"'), "soffice.exe"));
        }

        foreach (var path in candidates)
        {
            try
            {
                if (File.Exists(path)) return path;
            }
            catch
            {
                // Ignore inaccessible PATH entries
            }
        }

        return null;
    }

    public async Task<OfficeConversionResult> ConvertToPdfAsync(
        byte[] inputBytes,
        string fileName,
        CancellationToken cancellationToken = default)
    {
        if (inputBytes == null || inputBytes.Length == 0)
        {
            return new OfficeConversionResult(
                false,
                null,
                "Uploaded document is empty.",
                UnsupportedFormat: true);
        }

        if (inputBytes.Length > MaxInputBytes)
        {
            return new OfficeConversionResult(
                false,
                null,
                $"Document exceeds the {MaxInputBytes / (1024 * 1024)} MB conversion limit.",
                UnsupportedFormat: true);
        }

        var ext = Path.GetExtension(fileName ?? string.Empty);
        if (!IsSupportedExtension(ext))
        {
            return new OfficeConversionResult(
                false,
                null,
                $"Unsupported document format '{ext}'. Allowed: {string.Join(", ", SupportedExtensions)}.",
                UnsupportedFormat: true);
        }

        var soffice = FindSofficePath();
        if (string.IsNullOrWhiteSpace(soffice))
        {
            return new OfficeConversionResult(
                false,
                null,
                "LibreOffice headless converter is not installed on this PC.",
                ConverterUnavailable: true);
        }

        await _concurrencyGate.WaitAsync(cancellationToken);
        var workDir = Path.Combine(Path.GetTempPath(), "NitroQ_Convert_" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(workDir);
            var profileDir = Path.Combine(workDir, "lo_profile");
            Directory.CreateDirectory(profileDir);

            // Never construct filesystem paths from raw client filenames; keep only safe extension.
            var safeExt = ext.ToLowerInvariant();
            var inputPath = Path.Combine(workDir, $"input{safeExt}");
            var expectedPdfPath = Path.Combine(workDir, "input.pdf");
            await File.WriteAllBytesAsync(inputPath, inputBytes, cancellationToken);

            var profileUri = new Uri(profileDir + Path.DirectorySeparatorChar).AbsoluteUri;
            var psi = new ProcessStartInfo
            {
                FileName = soffice,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                WorkingDirectory = workDir,
            };
            psi.ArgumentList.Add("--headless");
            psi.ArgumentList.Add("--norestore");
            psi.ArgumentList.Add("--invisible");
            psi.ArgumentList.Add("--nodefault");
            psi.ArgumentList.Add("--nolockcheck");
            psi.ArgumentList.Add($"-env:UserInstallation={profileUri}");
            psi.ArgumentList.Add("--convert-to");
            psi.ArgumentList.Add("pdf");
            psi.ArgumentList.Add("--outdir");
            psi.ArgumentList.Add(workDir);
            psi.ArgumentList.Add(inputPath);

            using var process = Process.Start(psi);
            if (process == null)
            {
                return new OfficeConversionResult(false, null, "Failed to start LibreOffice conversion process.");
            }

            using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeoutCts.CancelAfter(ConversionTimeout);

            var stdoutTask = process.StandardOutput.ReadToEndAsync(timeoutCts.Token);
            var stderrTask = process.StandardError.ReadToEndAsync(timeoutCts.Token);

            try
            {
                await process.WaitForExitAsync(timeoutCts.Token);
            }
            catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                try { process.Kill(entireProcessTree: true); } catch { }
                return new OfficeConversionResult(false, null, "Office PDF conversion timed out.");
            }

            if (process.ExitCode != 0 || !File.Exists(expectedPdfPath))
            {
                var errText = string.Empty;
                try { errText = (await stderrTask).Trim(); } catch { }
                if (string.IsNullOrEmpty(errText))
                {
                    try { errText = (await stdoutTask).Trim(); } catch { }
                }
                return new OfficeConversionResult(
                    false,
                    null,
                    string.IsNullOrEmpty(errText)
                        ? $"LibreOffice exited with code {process.ExitCode}."
                        : $"Conversion failed: {errText}");
            }

            var pdfBytes = await File.ReadAllBytesAsync(expectedPdfPath, cancellationToken);
            if (pdfBytes.Length < 5 ||
                pdfBytes[0] != (byte)'%' ||
                pdfBytes[1] != (byte)'P' ||
                pdfBytes[2] != (byte)'D' ||
                pdfBytes[3] != (byte)'F' ||
                pdfBytes[4] != (byte)'-')
            {
                return new OfficeConversionResult(false, null, "Converter produced invalid PDF output.");
            }

            return new OfficeConversionResult(true, pdfBytes);
        }
        finally
        {
            _concurrencyGate.Release();
            try
            {
                if (Directory.Exists(workDir)) Directory.Delete(workDir, recursive: true);
            }
            catch
            {
                // Best-effort temp cleanup
            }
        }
    }
}
