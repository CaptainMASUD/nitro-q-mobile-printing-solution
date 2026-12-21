using System.Diagnostics;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Text;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Shared.Models;
using UniversalPrint.Shared.Native;

namespace UniversalPrint.Agent.Spooler;

public class WindowsPrintService : IPrintService
{
    private readonly AgentOptions _options;
    private readonly ILogger<WindowsPrintService> _logger;

    public WindowsPrintService(IOptions<AgentOptions> options, ILogger<WindowsPrintService> logger)
    {
        _options = options.Value;
        _logger = logger;
    }

    public Task<bool> IsSpoolerServiceRunningAsync(CancellationToken ct = default)
    {
        if (!OperatingSystem.IsWindows())
        {
            return Task.FromResult(true);
        }

        try
        {
            using var sc = new ServiceController("Spooler");
            return Task.FromResult(sc.Status == ServiceControllerStatus.Running);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Failed to inspect Windows Spooler service status.");
            return Task.FromResult(false);
        }
    }

    public Task<List<PrinterInfo>> GetPrintersAsync(CancellationToken ct = default)
    {
        var printers = new List<PrinterInfo>();
        if (!OperatingSystem.IsWindows())
        {
            return Task.FromResult(printers);
        }

        try
        {
            var defaultPrinter = GetDefaultPrinterName();
            uint flags = WinSpool.PRINTER_ENUM_LOCAL | WinSpool.PRINTER_ENUM_CONNECTIONS;
            uint cbNeeded = 0;
            uint cReturned = 0;

            WinSpool.EnumPrinters(flags, null, 2, IntPtr.Zero, 0, out cbNeeded, out _);
            if (cbNeeded > 0)
            {
                var pPrinters = Marshal.AllocHGlobal((int)cbNeeded);
                try
                {
                    if (WinSpool.EnumPrinters(flags, null, 2, pPrinters, cbNeeded, out _, out cReturned))
                    {
                        var structSize = Marshal.SizeOf<WinSpool.PRINTER_INFO_2>();
                        for (int i = 0; i < cReturned; i++)
                        {
                            var pCurrent = IntPtr.Add(pPrinters, i * structSize);
                            var info = Marshal.PtrToStructure<WinSpool.PRINTER_INFO_2>(pCurrent);

                            var isDefault = string.Equals(info.pPrinterName, defaultPrinter, StringComparison.OrdinalIgnoreCase);
                            var isShared = !string.IsNullOrWhiteSpace(info.pShareName) || (info.Attributes & 0x00000008) != 0;
                            var printerName = info.pPrinterName ?? string.Empty;
                            var portName = info.pPortName ?? string.Empty;
                            var statusText = TranslatePrinterStatus(info.Status);
                            var isOnline = !statusText.Contains("Offline", StringComparison.OrdinalIgnoreCase) &&
                                           !statusText.Contains("Error", StringComparison.OrdinalIgnoreCase) &&
                                           !statusText.Contains("Paper Jam", StringComparison.OrdinalIgnoreCase) &&
                                           !statusText.Contains("Paper Out", StringComparison.OrdinalIgnoreCase);

                            var (supportsColor, supportsDuplex, paperSizes) = QueryDriverCapabilities(printerName, portName);
                            var hasJam = (info.Status & WinSpool.PRINTER_STATUS_PAPER_JAM) != 0;
                            var isOut = (info.Status & WinSpool.PRINTER_STATUS_PAPER_OUT) != 0;
                            var isDoor = (info.Status & WinSpool.PRINTER_STATUS_DOOR_OPEN) != 0;
                            var isTonerLow = (info.Status & WinSpool.PRINTER_STATUS_TONER_LOW) != 0;
                            var isNoToner = (info.Status & WinSpool.PRINTER_STATUS_NO_TONER) != 0;
                            var faults = BuildFaultReasons(info.Status);
                            var activeJobs = GetActiveJobCount(printerName);

                            printers.Add(new PrinterInfo
                            {
                                Name = printerName,
                                ShareName = info.pShareName ?? string.Empty,
                                DriverName = info.pDriverName ?? string.Empty,
                                PortName = portName,
                                IsDefault = isDefault,
                                IsShared = isShared,
                                Status = statusText,
                                IsOnline = isOnline,
                                ActiveJobs = activeJobs,
                                SupportsColor = supportsColor,
                                SupportsDuplex = supportsDuplex,
                                SupportedPaperSizes = paperSizes,
                                HasPaperJam = hasJam,
                                IsPaperOut = isOut,
                                IsDoorOpen = isDoor,
                                IsTonerLow = isTonerLow,
                                IsNoToner = isNoToner,
                                InkTonerStatus = isNoToner ? "Empty" : (isTonerLow ? "Low" : null),
                                FaultReasons = faults
                            });
                        }
                    }
                }
                finally
                {
                    Marshal.FreeHGlobal(pPrinters);
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "WinSpool EnumPrinters failed. Attempting fallback via PowerShell Get-Printer.");
            printers = FallbackGetPrinters();
        }

        return Task.FromResult(printers);
    }

    public async Task<PrinterStatusResponse> GetPrinterStatusAsync(string printerName, CancellationToken ct = default)
    {
        var printers = await GetPrintersAsync(ct);
        var printer = printers.FirstOrDefault(p =>
            string.Equals(p.Name, printerName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(p.ShareName, printerName, StringComparison.OrdinalIgnoreCase));

        if (printer == null)
        {
            return new PrinterStatusResponse
            {
                Printer = printerName,
                IsOnline = false,
                PrinterStatus = "NotFound",
                ActiveJobs = 0,
                IsDefault = false
            };
        }

        var activeJobs = printer.ActiveJobs > 0 ? printer.ActiveJobs : GetActiveJobCount(printer.Name);
        var isOnline = !printer.Status.Contains("Offline", StringComparison.OrdinalIgnoreCase) &&
                       !printer.Status.Contains("Error", StringComparison.OrdinalIgnoreCase);

        return new PrinterStatusResponse
        {
            Printer = printer.Name,
            IsOnline = isOnline,
            PrinterStatus = printer.Status,
            ActiveJobs = activeJobs,
            IsDefault = printer.IsDefault,
            SupportsColor = printer.SupportsColor,
            SupportsDuplex = printer.SupportsDuplex,
            SupportedPaperSizes = printer.SupportedPaperSizes,
            HasPaperJam = printer.HasPaperJam,
            IsPaperOut = printer.IsPaperOut,
            IsDoorOpen = printer.IsDoorOpen,
            IsTonerLow = printer.IsTonerLow,
            IsNoToner = printer.IsNoToner,
            InkTonerStatus = printer.InkTonerStatus,
            FaultReasons = printer.FaultReasons
        };
    }

    public async Task<JobStatusResponse> GetJobStatusAsync(string printerName, int jobId, CancellationToken ct = default)
    {
        if (jobId <= 0)
        {
            return new JobStatusResponse
            {
                JobId = jobId,
                Printer = printerName,
                Status = "Invalid",
                IsTerminal = true,
                HasError = true,
                Message = "Job ID must be positive."
            };
        }

        var printers = await GetPrintersAsync(ct);
        var printer = printers.FirstOrDefault(p =>
            string.Equals(p.Name, printerName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(p.ShareName, printerName, StringComparison.OrdinalIgnoreCase));

        if (printer == null)
        {
            return new JobStatusResponse
            {
                JobId = jobId,
                Printer = printerName,
                Status = "PrinterNotFound",
                IsTerminal = true,
                HasError = true,
                Message = $"Printer '{printerName}' was not found."
            };
        }

        var activeJob = FindJobInSpooler(printer.Name, jobId);
        if (activeJob.HasValue)
        {
            var job = activeJob.Value;
            var (statusLabel, isError, isTerminal) = TranslateJobStatus(job.Status, job.pStatus);
            var confirmedPrinted = (job.Status & WinSpool.JOB_STATUS_PRINTED) != 0 ||
                                   (job.Status & WinSpool.JOB_STATUS_COMPLETE) != 0;
            var isPaused = (job.Status & WinSpool.JOB_STATUS_PAUSED) != 0;
            var totalPages = (int)job.TotalPages;
            var pagesPrinted = (int)job.PagesPrinted;
            int? progressPercent = totalPages > 0
                ? Math.Clamp((int)Math.Round(pagesPrinted * 100.0 / totalPages), 0, 100)
                : null;
            return new JobStatusResponse
            {
                JobId = jobId,
                Printer = printer.Name,
                DocumentName = job.pDocument ?? string.Empty,
                Status = statusLabel,
                InSpooler = true,
                IsTerminal = isTerminal,
                HasError = isError,
                ConfirmedPrinted = confirmedPrinted,
                PagesPrinted = pagesPrinted,
                TotalPages = totalPages,
                ProgressPercent = progressPercent,
                CanPause = !isTerminal && !isPaused,
                CanResume = !isTerminal && isPaused,
                CanCancel = !isTerminal,
                Message = totalPages > 0
                    ? $"Job #{jobId}: {statusLabel} ({pagesPrinted}/{totalPages} pages)"
                    : $"Job #{jobId}: {statusLabel}"
            };
        }

        // Job is no longer in active queue: check if printer itself is currently reporting an error
        var printerHasFault =
            printer.Status.Contains("Offline", StringComparison.OrdinalIgnoreCase) ||
            printer.Status.Contains("Error", StringComparison.OrdinalIgnoreCase) ||
            printer.Status.Contains("Paper Out", StringComparison.OrdinalIgnoreCase) ||
            printer.Status.Contains("Paper Jam", StringComparison.OrdinalIgnoreCase);

        if (printerHasFault)
        {
            return new JobStatusResponse
            {
                JobId = jobId,
                Printer = printer.Name,
                Status = $"Printer {printer.Status}",
                InSpooler = false,
                IsTerminal = false,
                HasError = true,
                OutcomeUncertain = true,
                Message = $"Printer '{printer.Name}' reports: {printer.Status}."
            };
        }

        return new JobStatusResponse
        {
            JobId = jobId,
            Printer = printer.Name,
            Status = "Sent to printer",
            InSpooler = false,
            IsTerminal = true,
            HasError = false,
            ConfirmedPrinted = false,
            Message = $"Job #{jobId} finished spooling on '{printer.Name}' (physical sheet output is not reported by this spooler)."
        };
    }

    public async Task<SpoolerControlResult> ControlSpoolerJobAsync(
        string printerName,
        int jobId,
        SpoolerJobCommand command,
        CancellationToken ct = default)
    {
        if (!OperatingSystem.IsWindows())
        {
            return new SpoolerControlResult(false, false, "Unsupported", "WinSpool controls are only available on Windows.", "UnsupportedPlatform");
        }

        if (jobId <= 0)
        {
            return new SpoolerControlResult(false, false, "Invalid", "Job does not have an active Windows Spooler Job ID yet.", "InvalidJobId");
        }

        var printers = await GetPrintersAsync(ct);
        var target = printers.FirstOrDefault(p =>
            string.Equals(p.Name, printerName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(p.ShareName, printerName, StringComparison.OrdinalIgnoreCase));
        if (target == null)
        {
            return new SpoolerControlResult(false, false, "PrinterNotFound", $"Printer '{printerName}' was not found.", "PrinterNotFound");
        }

        var activeJob = FindJobInSpooler(target.Name, jobId);
        if (!activeJob.HasValue)
        {
            return new SpoolerControlResult(
                false,
                false,
                "NotInSpooler",
                $"Job #{jobId} has already left the Windows Print Spooler for '{target.Name}' and can no longer be modified.",
                "JobNotInSpooler");
        }

        uint nativeCommand = command switch
        {
            SpoolerJobCommand.Pause => WinSpool.JOB_CONTROL_PAUSE,
            SpoolerJobCommand.Resume => WinSpool.JOB_CONTROL_RESUME,
            SpoolerJobCommand.Cancel => WinSpool.JOB_CONTROL_CANCEL,
            _ => throw new ArgumentOutOfRangeException(nameof(command))
        };

        if (!WinSpool.OpenPrinter(target.Name, out var hPrinter, IntPtr.Zero))
        {
            var err = Marshal.GetLastWin32Error();
            return new SpoolerControlResult(false, true, "AccessDenied", $"Failed to open printer '{target.Name}' (Win32 error {err}).", "OpenPrinterFailed");
        }

        try
        {
            if (!WinSpool.SetJob(hPrinter, (uint)jobId, 0, IntPtr.Zero, nativeCommand))
            {
                var err = Marshal.GetLastWin32Error();
                return new SpoolerControlResult(false, true, "SpoolerRejected", $"Windows Spooler rejected {command} on Job #{jobId} (Win32 error {err}).", "SetJobFailed");
            }
        }
        finally
        {
            WinSpool.ClosePrinter(hPrinter);
        }

        var afterJob = FindJobInSpooler(target.Name, jobId);
        var nextStatus = command switch
        {
            SpoolerJobCommand.Pause => "Paused",
            SpoolerJobCommand.Resume => afterJob.HasValue
                ? TranslateJobStatus(afterJob.Value.Status, afterJob.Value.pStatus).Label
                : "Printing",
            SpoolerJobCommand.Cancel => "Cancelled",
            _ => "Unknown"
        };

        return new SpoolerControlResult(
            true,
            true,
            nextStatus,
            $"Spooler command '{command}' applied to Job #{jobId} on '{target.Name}'.");
    }

    public Task<bool> TrySetSpoolerJobPriorityAsync(
        string printerName,
        int jobId,
        PrintJobPriority priority,
        CancellationToken ct = default)
    {
        if (!OperatingSystem.IsWindows() || jobId <= 0 || string.IsNullOrWhiteSpace(printerName))
        {
            return Task.FromResult(false);
        }

        try
        {
            if (!WinSpool.OpenPrinter(printerName, out var hPrinter, IntPtr.Zero))
            {
                return Task.FromResult(false);
            }

            try
            {
                WinSpool.GetJob(hPrinter, (uint)jobId, 1, IntPtr.Zero, 0, out var cbNeeded);
                if (cbNeeded == 0)
                {
                    return Task.FromResult(false);
                }

                var pJob = Marshal.AllocHGlobal((int)cbNeeded);
                try
                {
                    if (!WinSpool.GetJob(hPrinter, (uint)jobId, 1, pJob, cbNeeded, out _))
                    {
                        return Task.FromResult(false);
                    }

                    var priorityOffset = (int)Marshal.OffsetOf<WinSpool.JOB_INFO_1>(nameof(WinSpool.JOB_INFO_1.Priority));
                    Marshal.WriteInt32(pJob, priorityOffset, (int)AgentPrintOptions.ToSpoolerPriority(priority));
                    return Task.FromResult(WinSpool.SetJob(hPrinter, (uint)jobId, 1, pJob, 0));
                }
                finally
                {
                    Marshal.FreeHGlobal(pJob);
                }
            }
            finally
            {
                WinSpool.ClosePrinter(hPrinter);
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not adjust spooler priority for job #{JobId} on {Printer}", jobId, printerName);
            return Task.FromResult(false);
        }
    }

    public static (string Label, bool HasError, bool IsTerminal) TranslateJobStatus(uint status, string? rawStatus = null)
    {
        if ((status & WinSpool.JOB_STATUS_DELETED) != 0 || (status & WinSpool.JOB_STATUS_DELETING) != 0)
            return ("Cancelled", true, true);
        if ((status & WinSpool.JOB_STATUS_PAPEROUT) != 0)
            return ("Paper Out", true, false);
        if ((status & WinSpool.JOB_STATUS_OFFLINE) != 0)
            return ("Printer Offline", true, false);
        if ((status & WinSpool.JOB_STATUS_ERROR) != 0 || (status & WinSpool.JOB_STATUS_BLOCKED_DEVQ) != 0)
            return ("Printer Error", true, false);
        if ((status & WinSpool.JOB_STATUS_USER_INTERVENTION) != 0)
            return ("Needs Attention", true, false);
        if ((status & WinSpool.JOB_STATUS_PAUSED) != 0)
            return ("Paused", false, false);
        if ((status & WinSpool.JOB_STATUS_PRINTED) != 0 || (status & WinSpool.JOB_STATUS_COMPLETE) != 0)
            return ("Printed", false, true);
        if ((status & WinSpool.JOB_STATUS_PRINTING) != 0)
            return ("Printing", false, false);
        if ((status & WinSpool.JOB_STATUS_SPOOLING) != 0)
            return ("Spooling", false, false);
        if (!string.IsNullOrWhiteSpace(rawStatus))
            return (rawStatus.Trim(), false, false);
        return ("Queued", false, false);
    }

    public async Task<PrintJobResponse> PrintPdfAsync(
        string printerName,
        string jobName,
        Stream pdfStream,
        long contentLength,
        AgentPrintOptions? options = null,
        CancellationToken ct = default)
    {
        string? printSettings = null;
        if (options != null && !options.TryBuildSumatraPrintSettings(out printSettings, out var validationError))
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = validationError ?? "Invalid print options."
            };
        }

        if (contentLength <= 0)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = "Invalid document: Document payload is empty."
            };
        }

        if (contentLength > _options.MaxUploadSizeBytes)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = $"Document exceeds maximum size limit of {_options.MaxUploadSizeBytes / (1024 * 1024)} MB."
            };
        }

        // Validate target printer
        var printers = await GetPrintersAsync(ct);
        var targetPrinter = printers.FirstOrDefault(p =>
            string.Equals(p.Name, printerName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(p.ShareName, printerName, StringComparison.OrdinalIgnoreCase));

        if (targetPrinter == null)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = $"Target printer '{printerName}' was not found on this Windows host."
            };
        }

        // Validate PDF header magic bytes (%PDF-)
        var header = new byte[5];
        var read = await pdfStream.ReadAsync(header.AsMemory(0, 5), ct);
        if (read < 5 || Encoding.ASCII.GetString(header) != "%PDF-")
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = targetPrinter.Name,
                Error = "Invalid document: Payload is not a valid PDF (%PDF- header missing)."
            };
        }

        // Resolve SumatraPDF
        var sumatraPath = ResolveSumatraPdfPath();
        if (string.IsNullOrWhiteSpace(sumatraPath) || !File.Exists(sumatraPath))
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = targetPrinter.Name,
                Error = "SumatraPDF executable was not found. Please verify the Windows Agent installation."
            };
        }

        // Create secure temp directory and file
        var tempDir = Path.Combine(Path.GetTempPath(), "UniversalPrint");
        Directory.CreateDirectory(tempDir);
        var tempFile = Path.Combine(tempDir, $"agent_job_{Guid.NewGuid():N}.pdf");

        try
        {
            // Write PDF payload to disk
            await using (var fileStream = File.Create(tempFile))
            {
                await fileStream.WriteAsync(header.AsMemory(0, 5), ct);
                await pdfStream.CopyToAsync(fileStream, ct);
            }

            var fileSizeBytes = new FileInfo(tempFile).Length;
            var fileSizeKb = Math.Max(1, fileSizeBytes / 1024);

            _logger.LogInformation("Submitting print job '{JobName}' ({SizeKb} KB) to '{Printer}' using SumatraPDF (settings: {Settings})...",
                jobName, fileSizeKb, targetPrinter.Name, printSettings ?? "default");

            // Snapshot active spooler job IDs before render
            var beforeJobIds = GetActiveJobIds(targetPrinter.Name);

            // Launch SumatraPDF safely via ArgumentList: -print-to <PrinterName> [-print-settings <Settings>] -silent <Path>
            var psi = new ProcessStartInfo
            {
                FileName = sumatraPath,
                CreateNoWindow = true,
                UseShellExecute = false,
                RedirectStandardError = true,
                RedirectStandardOutput = true
            };
            psi.ArgumentList.Add("-print-to");
            psi.ArgumentList.Add(targetPrinter.Name);
            if (!string.IsNullOrEmpty(printSettings))
            {
                psi.ArgumentList.Add("-print-settings");
                psi.ArgumentList.Add(printSettings);
            }
            psi.ArgumentList.Add("-silent");
            psi.ArgumentList.Add(tempFile);

            using var process = Process.Start(psi);
            if (process == null)
            {
                return new PrintJobResponse
                {
                    Success = false,
                    Printer = targetPrinter.Name,
                    Error = "Failed to launch SumatraPDF rendering process."
                };
            }

            var exited = await WaitForExitAsync(process, TimeSpan.FromSeconds(60), ct);
            if (!exited)
            {
                try { process.Kill(); } catch { }
                return new PrintJobResponse
                {
                    Success = false,
                    Printer = targetPrinter.Name,
                    Error = "SumatraPDF render process timed out after 60 seconds."
                };
            }

            // Monitor spooler for new job ID
            int? detectedJobId = null;
            var pollDeadline = DateTime.UtcNow.AddSeconds(6);
            while (DateTime.UtcNow < pollDeadline && !ct.IsCancellationRequested)
            {
                var currentJobIds = GetActiveJobIds(targetPrinter.Name);
                var newJobs = currentJobIds.Except(beforeJobIds).ToList();
                if (newJobs.Count > 0)
                {
                    detectedJobId = newJobs.First();
                    break;
                }
                await Task.Delay(500, ct);
            }

            if (detectedJobId.HasValue)
            {
                if (options != null && options.Priority != PrintJobPriority.Normal)
                {
                    await TrySetSpoolerJobPriorityAsync(targetPrinter.Name, detectedJobId.Value, options.Priority, ct);
                }

                _logger.LogInformation("Print job #{JobId} successfully accepted by Windows Spooler for '{Printer}'",
                    detectedJobId.Value, targetPrinter.Name);

                return new PrintJobResponse
                {
                    Success = true,
                    Verified = true,
                    JobId = detectedJobId.Value,
                    Printer = targetPrinter.Name,
                    Priority = options?.Priority.ToString() ?? "Normal",
                    Method = "SumatraPDF",
                    FileSizeKb = fileSizeKb,
                    Message = $"Job #{detectedJobId.Value} accepted by Windows Print Spooler for {targetPrinter.Name}."
                };
            }

            if (process.ExitCode != 0)
            {
                var errOut = await process.StandardError.ReadToEndAsync(ct);
                _logger.LogWarning("SumatraPDF exited with code {ExitCode} for '{Printer}': {Err}",
                    process.ExitCode, targetPrinter.Name, errOut);
                return new PrintJobResponse
                {
                    Success = false,
                    Verified = false,
                    Status = "RenderFailed",
                    Printer = targetPrinter.Name,
                    Priority = options?.Priority.ToString() ?? "Normal",
                    Method = "SumatraPDF",
                    FileSizeKb = fileSizeKb,
                    Error = string.IsNullOrWhiteSpace(errOut)
                        ? $"SumatraPDF failed before spooling (exit code {process.ExitCode})."
                        : $"SumatraPDF failed: {errOut.Trim()}"
                };
            }

            _logger.LogWarning("Print command executed for '{Printer}', but no active spooler job ID was confirmed.", targetPrinter.Name);

            return new PrintJobResponse
            {
                Success = true,
                Verified = false,
                Status = "submitted_unverified",
                JobId = null,
                Printer = targetPrinter.Name,
                Priority = options?.Priority.ToString() ?? "Normal",
                Method = "SumatraPDF",
                FileSizeKb = fileSizeKb,
                Message = $"Print job submitted via SumatraPDF for {targetPrinter.Name}, but Windows spooler confirmation was unverified."
            };
        }
        finally
        {
            try
            {
                if (File.Exists(tempFile))
                {
                    File.Delete(tempFile);
                }
            }
            catch
            {
                // Ignore transient cleanup errors
            }
        }
    }

    private static string GetDefaultPrinterName()
    {
        uint bufferSize = 256;
        var sb = new StringBuilder((int)bufferSize);
        if (WinSpool.GetDefaultPrinter(sb, ref bufferSize))
        {
            return sb.ToString();
        }
        return string.Empty;
    }

    private static string TranslatePrinterStatus(uint status)
    {
        if (status == 0) return "Normal";
        var states = new List<string>();
        if ((status & WinSpool.PRINTER_STATUS_PAUSED) != 0) states.Add("Paused");
        if ((status & WinSpool.PRINTER_STATUS_ERROR) != 0) states.Add("Error");
        if ((status & WinSpool.PRINTER_STATUS_PAPER_JAM) != 0) states.Add("Paper Jam");
        if ((status & WinSpool.PRINTER_STATUS_PAPER_OUT) != 0) states.Add("Paper Out");
        if ((status & WinSpool.PRINTER_STATUS_OFFLINE) != 0) states.Add("Offline");
        if ((status & WinSpool.PRINTER_STATUS_BUSY) != 0) states.Add("Busy");
        if ((status & WinSpool.PRINTER_STATUS_PRINTING) != 0) states.Add("Printing");
        if ((status & WinSpool.PRINTER_STATUS_TONER_LOW) != 0) states.Add("Toner Low");
        if ((status & WinSpool.PRINTER_STATUS_NO_TONER) != 0) states.Add("No Toner");
        if ((status & WinSpool.PRINTER_STATUS_DOOR_OPEN) != 0) states.Add("Door Open");

        return states.Count > 0 ? string.Join(", ", states) : "Normal";
    }

    private (bool? SupportsColor, bool? SupportsDuplex, List<string> PaperSizes) QueryDriverCapabilities(
        string printerName,
        string portName)
    {
        if (!OperatingSystem.IsWindows() || string.IsNullOrWhiteSpace(printerName))
        {
            return (null, null, []);
        }

        bool? supportsColor = null;
        bool? supportsDuplex = null;
        var paperSizes = new List<string>();

        try
        {
            var colorRes = WinSpool.DeviceCapabilities(printerName, portName, WinSpool.DC_COLORDEVICE, IntPtr.Zero, IntPtr.Zero);
            if (colorRes == 1) supportsColor = true;
            else if (colorRes == 0) supportsColor = false;

            var duplexRes = WinSpool.DeviceCapabilities(printerName, portName, WinSpool.DC_DUPLEX, IntPtr.Zero, IntPtr.Zero);
            if (duplexRes == 1) supportsDuplex = true;
            else if (duplexRes == 0) supportsDuplex = false;

            var paperCount = WinSpool.DeviceCapabilities(printerName, portName, WinSpool.DC_PAPERNAMES, IntPtr.Zero, IntPtr.Zero);
            if (paperCount > 0 && paperCount <= 256)
            {
                const int charsPerEntry = 64;
                const int bytesPerEntry = charsPerEntry * 2;
                var buf = Marshal.AllocHGlobal(paperCount * bytesPerEntry);
                try
                {
                    var returned = WinSpool.DeviceCapabilities(printerName, portName, WinSpool.DC_PAPERNAMES, buf, IntPtr.Zero);
                    var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    for (int i = 0; i < Math.Min(returned, paperCount); i++)
                    {
                        var raw = Marshal.PtrToStringUni(IntPtr.Add(buf, i * bytesPerEntry), charsPerEntry);
                        var clean = raw?.Split('\0')[0].Trim();
                        if (string.IsNullOrWhiteSpace(clean)) continue;
                        var normalized = NormalizePaperLabel(clean);
                        if (normalized != null && seen.Add(normalized))
                        {
                            paperSizes.Add(normalized);
                        }
                    }
                }
                finally
                {
                    Marshal.FreeHGlobal(buf);
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "DeviceCapabilities query failed for {Printer}", printerName);
        }

        return (supportsColor, supportsDuplex, paperSizes);
    }

    public static string? NormalizePaperLabel(string raw)
    {
        var lower = raw.ToLowerInvariant();
        if (lower.Contains("a4")) return "A4";
        if (lower.Contains("letter")) return "Letter";
        if (lower.Contains("legal")) return "Legal";
        if (lower.Contains("a5")) return "A5";
        if (lower.Contains("a3")) return "A3";
        return null;
    }

    public static List<string> BuildFaultReasons(uint status)
    {
        var list = new List<string>();
        if ((status & WinSpool.PRINTER_STATUS_PAPER_JAM) != 0)
            list.Add("Paper jam detected on printer");
        if ((status & WinSpool.PRINTER_STATUS_PAPER_OUT) != 0)
            list.Add("Paper tray is empty");
        if ((status & WinSpool.PRINTER_STATUS_DOOR_OPEN) != 0)
            list.Add("Printer cover is open");
        if ((status & WinSpool.PRINTER_STATUS_NO_TONER) != 0)
            list.Add("Toner or ink cartridge is empty");
        else if ((status & WinSpool.PRINTER_STATUS_TONER_LOW) != 0)
            list.Add("Toner or ink is running low");
        if ((status & WinSpool.PRINTER_STATUS_OFFLINE) != 0)
            list.Add("Printer is offline");
        if ((status & WinSpool.PRINTER_STATUS_ERROR) != 0 && list.Count == 0)
            list.Add("Printer reported an error");
        return list;
    }

    private int GetActiveJobCount(string printerName)
    {
        return GetActiveJobIds(printerName).Count;
    }

    private HashSet<int> GetActiveJobIds(string printerName)
    {
        var jobIds = new HashSet<int>();
        foreach (var job in EnumeratePrinterJobs(printerName))
        {
            jobIds.Add((int)job.JobId);
        }
        return jobIds;
    }

    private WinSpool.JOB_INFO_1? FindJobInSpooler(string printerName, int jobId)
    {
        foreach (var job in EnumeratePrinterJobs(printerName))
        {
            if ((int)job.JobId == jobId)
            {
                return job;
            }
        }
        return null;
    }

    private List<WinSpool.JOB_INFO_1> EnumeratePrinterJobs(string printerName)
    {
        var jobs = new List<WinSpool.JOB_INFO_1>();
        if (!OperatingSystem.IsWindows())
        {
            return jobs;
        }

        try
        {
            if (WinSpool.OpenPrinter(printerName, out var hPrinter, IntPtr.Zero))
            {
                try
                {
                    uint cbNeeded = 0;
                    uint pcReturned = 0;
                    WinSpool.EnumJobs(hPrinter, 0, 100, 1, IntPtr.Zero, 0, out cbNeeded, out _);
                    if (cbNeeded > 0)
                    {
                        var pJobs = Marshal.AllocHGlobal((int)cbNeeded);
                        try
                        {
                            if (WinSpool.EnumJobs(hPrinter, 0, 100, 1, pJobs, cbNeeded, out _, out pcReturned))
                            {
                                var structSize = Marshal.SizeOf<WinSpool.JOB_INFO_1>();
                                for (int i = 0; i < pcReturned; i++)
                                {
                                    var pJob = IntPtr.Add(pJobs, i * structSize);
                                    var job = Marshal.PtrToStructure<WinSpool.JOB_INFO_1>(pJob);
                                    jobs.Add(job);
                                }
                            }
                        }
                        finally
                        {
                            Marshal.FreeHGlobal(pJobs);
                        }
                    }
                }
                finally
                {
                    WinSpool.ClosePrinter(hPrinter);
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "WinSpool.EnumJobs failed for {Printer}", printerName);
        }

        return jobs;
    }

    private string? ResolveSumatraPdfPath()
    {
        if (!string.IsNullOrWhiteSpace(_options.SumatraPdfPath) && File.Exists(_options.SumatraPdfPath))
        {
            return _options.SumatraPdfPath;
        }

        var candidates = new List<string>
        {
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "bin", "SumatraPDF.exe")),
            Path.Combine(AppContext.BaseDirectory, "bin", "SumatraPDF.exe"),
            Path.Combine(AppContext.BaseDirectory, "SumatraPDF.exe"),
            Path.Combine(Directory.GetCurrentDirectory(), "windows_agent", "bin", "SumatraPDF.exe"),
            Path.Combine(Directory.GetCurrentDirectory(), "windows_connector", "bin", "SumatraPDF.exe"),
            Path.Combine(Directory.GetCurrentDirectory(), "bin", "SumatraPDF.exe"),
            @"C:\Program Files\SumatraPDF\SumatraPDF.exe",
            @"C:\Program Files (x86)\SumatraPDF\SumatraPDF.exe",
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SumatraPDF", "SumatraPDF.exe")
        };

        foreach (var candidate in candidates)
        {
            if (File.Exists(candidate))
            {
                return candidate;
            }
        }

        return null;
    }

    private List<PrinterInfo> FallbackGetPrinters()
    {
        var list = new List<PrinterInfo>();
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -Command \"Get-Printer | Select-Object Name, ShareName, DriverName, PortName, Shared, Default | ConvertTo-Json\"",
                RedirectStandardOutput = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var p = Process.Start(psi);
            if (p != null)
            {
                var json = p.StandardOutput.ReadToEnd();
                p.WaitForExit(5000);
                if (!string.IsNullOrWhiteSpace(json))
                {
                    using var doc = System.Text.Json.JsonDocument.Parse(json);
                    if (doc.RootElement.ValueKind == System.Text.Json.JsonValueKind.Array)
                    {
                        foreach (var elem in doc.RootElement.EnumerateArray())
                        {
                            list.Add(ParsePrinterJsonElement(elem));
                        }
                    }
                    else if (doc.RootElement.ValueKind == System.Text.Json.JsonValueKind.Object)
                    {
                        list.Add(ParsePrinterJsonElement(doc.RootElement));
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "PowerShell Get-Printer fallback failed.");
        }
        return list;
    }

    private static PrinterInfo ParsePrinterJsonElement(System.Text.Json.JsonElement elem)
    {
        return new PrinterInfo
        {
            Name = elem.TryGetProperty("Name", out var n) ? n.GetString() ?? "" : "",
            ShareName = elem.TryGetProperty("ShareName", out var s) ? s.GetString() ?? "" : "",
            DriverName = elem.TryGetProperty("DriverName", out var d) ? d.GetString() ?? "" : "",
            PortName = elem.TryGetProperty("PortName", out var p) ? p.GetString() ?? "" : "",
            IsDefault = elem.TryGetProperty("Default", out var def) && def.GetBoolean(),
            IsShared = elem.TryGetProperty("Shared", out var sh) && sh.GetBoolean(),
            Status = "Normal"
        };
    }

    private static async Task<bool> WaitForExitAsync(Process process, TimeSpan timeout, CancellationToken ct)
    {
        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        cts.CancelAfter(timeout);
        try
        {
            await process.WaitForExitAsync(cts.Token);
            return true;
        }
        catch (OperationCanceledException)
        {
            return false;
        }
    }
}
