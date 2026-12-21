using System.Collections.Concurrent;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Shared.Common;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Spooler;

public sealed class PrintJobQueueService : IPrintJobQueueService
{
    private sealed class ManagedJobEntry
    {
        public required PrintJobRecord Record { get; set; }
        public AgentPrintOptions Options { get; set; } = new();
        public string? PayloadFileName { get; set; }
        public bool PausedBeforeSpool { get; set; }
        public long Sequence { get; set; }
        public bool ObservedSpoolerPrinted { get; set; }
    }

    private sealed class JobStoreSnapshot
    {
        public long NextSequence { get; set; } = 1;
        public List<ManagedJobEntry> Jobs { get; set; } = [];
    }

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true
    };

    private readonly AgentOptions _options;
    private readonly IPrintService _printService;
    private readonly ILogger<PrintJobQueueService> _logger;
    private readonly string _dataDir;
    private readonly string _jobsPayloadDir;
    private readonly string _storePath;
    private readonly string _historyPath;

    private readonly SemaphoreSlim _stateLock = new(1, 1);
    private readonly SemaphoreSlim _wakeSignal = new(0, int.MaxValue);
    private readonly ConcurrentDictionary<string, SemaphoreSlim> _printerSemaphores = new(StringComparer.OrdinalIgnoreCase);
    private readonly ConcurrentDictionary<string, TaskCompletionSource<PrintJobResponse>> _pendingWaiters = new(StringComparer.OrdinalIgnoreCase);
    private readonly ConcurrentDictionary<string, CancellationTokenSource> _activeCancellations = new(StringComparer.OrdinalIgnoreCase);

    private long _nextSequence = 1;
    private readonly List<ManagedJobEntry> _entries = [];
    private DateTime _lastCleanupUtc = DateTime.MinValue;

    public PrintJobQueueService(
        IOptions<AgentOptions> options,
        IPrintService printService,
        ILogger<PrintJobQueueService> logger)
    {
        _options = options.Value;
        _printService = printService;
        _logger = logger;
        _dataDir = _options.GetDataPath();
        _jobsPayloadDir = Path.Combine(_dataDir, "jobs");
        Directory.CreateDirectory(_jobsPayloadDir);
        _storePath = Path.Combine(_dataDir, "jobs_store.json");
        _historyPath = Path.Combine(_dataDir, AgentConstants.PrintHistoryFileName);

        LoadInitialState();
    }

    public SemaphoreSlim WakeSignal => _wakeSignal;

    public static bool IsTerminalStatus(string? status)
    {
        if (string.IsNullOrWhiteSpace(status)) return false;
        return status.Equals("Completed", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Printed", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("SentToPrinter", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Sent to printer", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Failed", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Cancelled", StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsActiveSpoolStatus(string? status)
    {
        if (string.IsNullOrWhiteSpace(status)) return false;
        return status.Equals("Processing", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Printing", StringComparison.OrdinalIgnoreCase) ||
               status.Equals("Spooling", StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>
    /// Strict duplicate-prevention rule: only retry automatically when the failure occurred
    /// before an unverified/unknown printer handoff. Never retry when outcome is uncertain.
    /// </summary>
    public static bool IsSafeToAutoRetry(PrintJobRecord job, string? rawFailureStatus = null)
    {
        if (job.RetryCount >= job.MaxRetries) return false;
        if (job.ConfirmedPrinted || job.OutcomeUncertain) return false;
        if (string.Equals(rawFailureStatus, "submitted_unverified", StringComparison.OrdinalIgnoreCase)) return false;
        if (job.JobId > 0) return false; // Already handed off to Windows Spooler; avoid duplicate print
        return true;
    }

    public async Task<PrintJobResponse> EnqueueOrPrintAsync(PrintEnqueueRequest request, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(request.PrinterName))
        {
            return new PrintJobResponse
            {
                Success = false,
                Error = "Missing required query parameter: printer."
            };
        }

        if (!request.Options.TryBuildSumatraPrintSettings(out _, out var optionError))
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = request.PrinterName,
                Error = optionError ?? "Invalid print options."
            };
        }

        if (request.ContentLength <= 0)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = request.PrinterName,
                Error = "Invalid document: Document payload is empty."
            };
        }

        if (request.ContentLength > _options.MaxUploadSizeBytes)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = request.PrinterName,
                Error = $"Document exceeds maximum size limit of {_options.MaxUploadSizeBytes / (1024 * 1024)} MB."
            };
        }

        // Idempotency guard for offline retries / flaky Wi-Fi re-submissions
        if (!string.IsNullOrWhiteSpace(request.ClientJobId))
        {
            await _stateLock.WaitAsync(ct);
            try
            {
                var existing = _entries.FirstOrDefault(e =>
                    string.Equals(e.Record.ClientJobId, request.ClientJobId, StringComparison.OrdinalIgnoreCase));
                if (existing != null)
                {
                    return new PrintJobResponse
                    {
                        Success = true,
                        Duplicate = true,
                        Verified = existing.Record.Verified,
                        Queued = !IsTerminalStatus(existing.Record.Status),
                        JobUuid = existing.Record.Id,
                        JobId = existing.Record.JobId > 0 ? existing.Record.JobId : null,
                        Status = existing.Record.Status,
                        Priority = existing.Record.Priority,
                        ScheduledAt = existing.Record.ScheduledAt,
                        Printer = existing.Record.PrinterName,
                        FileSizeKb = Math.Max(1, existing.Record.SizeBytes / 1024),
                        TotalPages = existing.Record.TotalPages,
                        Message = $"Duplicate job ignored; returning tracked job '{existing.Record.Id}'."
                    };
                }
            }
            finally
            {
                _stateLock.Release();
            }
        }

        // Stage PDF safely on disk and validate %PDF- magic header + actual byte limit
        var jobUuid = Guid.NewGuid().ToString("N");
        var payloadFileName = $"{jobUuid}.pdf";
        var payloadPath = Path.Combine(_jobsPayloadDir, payloadFileName);
        long actualBytes = 0;

        try
        {
            var header = new byte[5];
            var headerRead = await ReadExactAsync(request.PdfStream, header, ct);
            if (headerRead < 5 || Encoding.ASCII.GetString(header) != "%PDF-")
            {
                return new PrintJobResponse
                {
                    Success = false,
                    Printer = request.PrinterName,
                    Error = "Invalid document: Payload is not a valid PDF (%PDF- header missing)."
                };
            }

            await using (var fs = File.Create(payloadPath))
            {
                await fs.WriteAsync(header.AsMemory(0, headerRead), ct);
                actualBytes = headerRead;
                var buffer = new byte[81920];
                int n;
                while ((n = await request.PdfStream.ReadAsync(buffer.AsMemory(0, buffer.Length), ct)) > 0)
                {
                    actualBytes += n;
                    if (actualBytes > _options.MaxUploadSizeBytes)
                    {
                        throw new InvalidOperationException(
                            $"Document exceeds maximum size limit of {_options.MaxUploadSizeBytes / (1024 * 1024)} MB.");
                    }
                    await fs.WriteAsync(buffer.AsMemory(0, n), ct);
                }
            }
        }
        catch (Exception ex)
        {
            TryDeleteFile(payloadPath);
            return new PrintJobResponse
            {
                Success = false,
                Printer = request.PrinterName,
                Error = ex.Message
            };
        }

        var now = DateTime.UtcNow;
        var isScheduledFuture = request.ScheduledAtUtc.HasValue && request.ScheduledAtUtc.Value > now;
        var estimatedPages = request.TotalPagesHint > 0 ? request.TotalPagesHint : EstimatePdfPages(payloadPath);
        var initialStatus = isScheduledFuture ? "Scheduled" : "Queued";
        var clampedRetries = Math.Clamp(request.MaxRetries, 0, 5);
        var clampedInterval = Math.Clamp(request.RetryIntervalSeconds, 5, 300);

        var entry = new ManagedJobEntry
        {
            PayloadFileName = payloadFileName,
            Options = request.Options,
            Record = new PrintJobRecord
            {
                Id = jobUuid,
                ClientJobId = string.IsNullOrWhiteSpace(request.ClientJobId) ? null : request.ClientJobId.Trim(),
                DocumentName = string.IsNullOrWhiteSpace(request.DocumentName) ? "Mobile Document" : request.DocumentName.Trim(),
                PrinterName = request.PrinterName.Trim(),
                ClientName = string.IsNullOrWhiteSpace(request.ClientName) ? "Mobile Client" : request.ClientName.Trim(),
                SubmittedAt = now,
                ScheduledAt = isScheduledFuture ? request.ScheduledAtUtc!.Value.ToUniversalTime() : null,
                SizeBytes = actualBytes,
                Status = initialStatus,
                Priority = request.Options.Priority.ToString(),
                Copies = request.Options.Copies,
                TotalPages = estimatedPages,
                OptionsSummary = BuildOptionsSummary(request.Options),
                Verified = false,
                MaxRetries = clampedRetries,
                RetryIntervalSeconds = clampedInterval,
                CanPause = true,
                CanResume = false,
                CanCancel = true,
                StatusMessage = isScheduledFuture
                    ? $"Scheduled for {request.ScheduledAtUtc!.Value.ToUniversalTime():u}"
                    : "Queued on Windows Agent"
            }
        };

        TaskCompletionSource<PrintJobResponse>? waiter = null;
        var shouldWaitSync = request.WaitForDispatch && !isScheduledFuture;
        if (shouldWaitSync)
        {
            waiter = new TaskCompletionSource<PrintJobResponse>(TaskCreationOptions.RunContinuationsAsynchronously);
            _pendingWaiters[jobUuid] = waiter;
        }

        await _stateLock.WaitAsync(ct);
        try
        {
            entry.Sequence = _nextSequence++;
            _entries.Insert(0, entry);
            PersistStateLocked();
        }
        finally
        {
            _stateLock.Release();
        }

        if (isScheduledFuture || !shouldWaitSync)
        {
            if (!isScheduledFuture)
            {
                SignalWorker();
            }

            return new PrintJobResponse
            {
                Success = true,
                Verified = false,
                Queued = true,
                JobUuid = jobUuid,
                Status = initialStatus,
                Priority = entry.Record.Priority,
                ScheduledAt = entry.Record.ScheduledAt,
                Printer = entry.Record.PrinterName,
                FileSizeKb = Math.Max(1, actualBytes / 1024),
                TotalPages = estimatedPages,
                Message = isScheduledFuture
                    ? $"Job '{entry.Record.DocumentName}' scheduled on Windows Host for {entry.Record.ScheduledAt:u}."
                    : $"Job '{entry.Record.DocumentName}' queued with {entry.Record.Priority} priority."
            };
        }

        // Immediate dispatch requested (preserving synchronous POST /print compatibility)
        // Wake worker AND also attempt immediate dispatch cycle so synchronous HTTP calls don't wait for a timer tick.
        SignalWorker();
        await ProcessTickAsync(ct);

        if (waiter != null)
        {
            if (!waiter.Task.IsCompleted)
            {
                // If an active job is currently printing on the same printer, return Queued cleanly after brief wait
                // OR await completion if timeout allows so an urgent/new request never interrupts the active printer job.
                using var waitCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                waitCts.CancelAfter(TimeSpan.FromSeconds(5));
                try
                {
                    await waiter.Task.WaitAsync(waitCts.Token);
                }
                catch (OperationCanceledException) when (!ct.IsCancellationRequested)
                {
                    _pendingWaiters.TryRemove(jobUuid, out _);
                    return await BuildCurrentResponseAsync(jobUuid);
                }
            }
            return await waiter.Task;
        }

        return await BuildCurrentResponseAsync(jobUuid);
    }

    public async Task<List<PrintJobRecord>> GetJobsAsync(CancellationToken ct = default)
    {
        await _stateLock.WaitAsync(ct);
        try
        {
            return _entries
                .Select(e => CloneRecord(e.Record))
                .OrderByDescending(r => r.SubmittedAt)
                .ToList();
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<JobStatusResponse?> GetJobStatusAsync(string jobIdentifier, string? printerName = null, CancellationToken ct = default)
    {
        ManagedJobEntry? match;
        await _stateLock.WaitAsync(ct);
        try
        {
            match = FindEntryLocked(jobIdentifier, printerName);
            if (match == null)
            {
                if (int.TryParse(jobIdentifier, out var rawSpoolId) && !string.IsNullOrWhiteSpace(printerName))
                {
                    var direct = await _printService.GetJobStatusAsync(printerName, rawSpoolId, ct);
                    return direct;
                }
                return null;
            }
        }
        finally
        {
            _stateLock.Release();
        }

        // Refresh spooler status if it has an active WinSpool ID and is non-terminal
        if (match.Record.JobId > 0 && !IsTerminalStatus(match.Record.Status))
        {
            await RefreshSingleEntryFromSpoolerAsync(match, ct);
        }

        await _stateLock.WaitAsync(ct);
        try
        {
            var latest = FindEntryLocked(match.Record.Id, null) ?? match;
            return ToJobStatusResponse(latest);
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<JobControlResponse> PauseJobAsync(string jobIdentifier, CancellationToken ct = default)
    {
        ManagedJobEntry? entry;
        int? spoolerJobId = null;
        string printerName;

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse
                {
                    Success = false,
                    Status = "NotFound",
                    Error = $"Job '{jobIdentifier}' was not found."
                };
            }

            if (IsTerminalStatus(entry.Record.Status))
            {
                return new JobControlResponse
                {
                    Success = false,
                    JobUuid = entry.Record.Id,
                    JobId = entry.Record.JobId > 0 ? entry.Record.JobId : null,
                    Status = entry.Record.Status,
                    CanPause = false,
                    CanResume = false,
                    CanCancel = false,
                    Error = $"Cannot pause a job that already finished with status '{entry.Record.Status}'."
                };
            }

            if (entry.Record.Status.Equals("Paused", StringComparison.OrdinalIgnoreCase))
            {
                return BuildControlResponse(entry, true, "Job is already paused.");
            }

            // Pre-spool pause (Queued or Scheduled): deterministic without touching WinSpool
            if (entry.Record.JobId <= 0 && !entry.Record.Status.Equals("Processing", StringComparison.OrdinalIgnoreCase))
            {
                entry.PausedBeforeSpool = true;
                entry.Record.Status = "Paused";
                entry.Record.CanPause = false;
                entry.Record.CanResume = true;
                entry.Record.CanCancel = true;
                entry.Record.StatusMessage = "Paused before printer submission.";
                PersistStateLocked();
                return BuildControlResponse(entry, true, entry.Record.StatusMessage);
            }

            spoolerJobId = entry.Record.JobId > 0 ? entry.Record.JobId : null;
            printerName = entry.Record.PrinterName;
        }
        finally
        {
            _stateLock.Release();
        }

        if (!spoolerJobId.HasValue)
        {
            return new JobControlResponse
            {
                Success = false,
                JobUuid = jobIdentifier,
                Status = "Processing",
                Error = "Job is currently transferring to the Windows Spooler; try pausing in a moment."
            };
        }

        var control = await _printService.ControlSpoolerJobAsync(printerName, spoolerJobId.Value, SpoolerJobCommand.Pause, ct);

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse { Success = false, Status = "NotFound", Error = "Job no longer exists." };
            }

            if (!control.Success)
            {
                if (!control.FoundInSpooler)
                {
                    FinalizeGoneFromSpoolerLocked(entry);
                    PersistStateLocked();
                }
                return BuildControlResponse(entry, false, control.Message, control.Message);
            }

            entry.Record.Status = "Paused";
            entry.Record.CanPause = false;
            entry.Record.CanResume = true;
            entry.Record.CanCancel = true;
            entry.Record.StatusMessage = control.Message;
            PersistStateLocked();
            return BuildControlResponse(entry, true, control.Message);
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<JobControlResponse> ResumeJobAsync(string jobIdentifier, CancellationToken ct = default)
    {
        ManagedJobEntry? entry;
        int? spoolerJobId = null;
        string printerName;

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse
                {
                    Success = false,
                    Status = "NotFound",
                    Error = $"Job '{jobIdentifier}' was not found."
                };
            }

            if (!entry.Record.Status.Equals("Paused", StringComparison.OrdinalIgnoreCase))
            {
                return BuildControlResponse(entry, false, $"Job cannot be resumed from status '{entry.Record.Status}'.", $"Job cannot be resumed from status '{entry.Record.Status}'.");
            }

            if (entry.PausedBeforeSpool || entry.Record.JobId <= 0)
            {
                entry.PausedBeforeSpool = false;
                var stillFuture = entry.Record.ScheduledAt.HasValue && entry.Record.ScheduledAt.Value > DateTime.UtcNow;
                entry.Record.Status = stillFuture ? "Scheduled" : "Queued";
                entry.Record.CanPause = true;
                entry.Record.CanResume = false;
                entry.Record.CanCancel = true;
                entry.Record.StatusMessage = stillFuture
                    ? $"Resumed schedule for {entry.Record.ScheduledAt:u}"
                    : "Resumed in priority queue";
                PersistStateLocked();
                SignalWorker();
                return BuildControlResponse(entry, true, entry.Record.StatusMessage);
            }

            spoolerJobId = entry.Record.JobId;
            printerName = entry.Record.PrinterName;
        }
        finally
        {
            _stateLock.Release();
        }

        var control = await _printService.ControlSpoolerJobAsync(printerName, spoolerJobId.Value, SpoolerJobCommand.Resume, ct);

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse { Success = false, Status = "NotFound", Error = "Job no longer exists." };
            }

            if (!control.Success)
            {
                if (!control.FoundInSpooler)
                {
                    FinalizeGoneFromSpoolerLocked(entry);
                    PersistStateLocked();
                }
                return BuildControlResponse(entry, false, control.Message, control.Message);
            }

            entry.Record.Status = control.Status == "Unknown" ? "Printing" : control.Status;
            entry.Record.CanPause = true;
            entry.Record.CanResume = false;
            entry.Record.CanCancel = true;
            entry.Record.StatusMessage = control.Message;
            PersistStateLocked();
            return BuildControlResponse(entry, true, control.Message);
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<JobControlResponse> CancelJobAsync(string jobIdentifier, CancellationToken ct = default)
    {
        ManagedJobEntry? entry;
        int? spoolerJobId = null;
        string printerName;
        string? resolvedUuid;

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse
                {
                    Success = false,
                    Status = "NotFound",
                    Error = $"Job '{jobIdentifier}' was not found."
                };
            }

            if (IsTerminalStatus(entry.Record.Status))
            {
                return BuildControlResponse(
                    entry,
                    false,
                    $"Job already ended with status '{entry.Record.Status}'.",
                    $"Cannot cancel job with status '{entry.Record.Status}'.");
            }

            resolvedUuid = entry.Record.Id;

            if (entry.Record.JobId <= 0 && !entry.Record.Status.Equals("Processing", StringComparison.OrdinalIgnoreCase))
            {
                MarkCancelledLocked(entry, "Cancelled before printer submission.");
                PersistStateLocked();
                CompleteWaiter(entry.Record.Id, new PrintJobResponse
                {
                    Success = false,
                    JobUuid = entry.Record.Id,
                    Printer = entry.Record.PrinterName,
                    Status = "Cancelled",
                    Error = "Cancelled before printer submission."
                });
                return BuildControlResponse(entry, true, "Job cancelled before printer submission.");
            }

            spoolerJobId = entry.Record.JobId > 0 ? entry.Record.JobId : null;
            printerName = entry.Record.PrinterName;
        }
        finally
        {
            _stateLock.Release();
        }

        // If actively launching SumatraPDF pre-spool, signal cancellation token first
        if (!spoolerJobId.HasValue && _activeCancellations.TryGetValue(resolvedUuid, out var cts))
        {
            try { cts.Cancel(); } catch { }
            await Task.Delay(150, ct);
            await _stateLock.WaitAsync(ct);
            try
            {
                entry = FindEntryLocked(resolvedUuid, null);
                if (entry != null && entry.Record.JobId <= 0)
                {
                    MarkCancelledLocked(entry, "Cancelled during render preparation.");
                    PersistStateLocked();
                    return BuildControlResponse(entry, true, "Job cancelled.");
                }
                spoolerJobId = entry?.Record.JobId > 0 ? entry.Record.JobId : null;
            }
            finally
            {
                _stateLock.Release();
            }
        }

        if (!spoolerJobId.HasValue)
        {
            return new JobControlResponse
            {
                Success = false,
                JobUuid = resolvedUuid,
                Status = "Processing",
                Error = "Unable to cancel while job handle is transitioning."
            };
        }

        var control = await _printService.ControlSpoolerJobAsync(printerName, spoolerJobId.Value, SpoolerJobCommand.Cancel, ct);

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(resolvedUuid, null);
            if (entry == null)
            {
                return new JobControlResponse { Success = false, Status = "NotFound", Error = "Job no longer exists." };
            }

            if (!control.Success)
            {
                if (!control.FoundInSpooler)
                {
                    FinalizeGoneFromSpoolerLocked(entry);
                    PersistStateLocked();
                }
                return BuildControlResponse(entry, false, control.Message, control.Message);
            }

            MarkCancelledLocked(entry, control.Message);
            PersistStateLocked();
            return BuildControlResponse(entry, true, control.Message);
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<JobControlResponse> UpdatePriorityAsync(string jobIdentifier, PrintJobPriority priority, CancellationToken ct = default)
    {
        ManagedJobEntry? entry;
        int? spoolerJobId = null;
        string printerName;

        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null)
            {
                return new JobControlResponse { Success = false, Status = "NotFound", Error = $"Job '{jobIdentifier}' was not found." };
            }

            if (IsTerminalStatus(entry.Record.Status))
            {
                return BuildControlResponse(entry, false, "Cannot update priority on completed job.", "Cannot update priority on completed job.");
            }

            entry.Options = new AgentPrintOptions
            {
                Copies = entry.Options.Copies,
                PageRange = entry.Options.PageRange,
                Orientation = entry.Options.Orientation,
                PaperSize = entry.Options.PaperSize,
                FitToPage = entry.Options.FitToPage,
                Priority = priority
            };
            entry.Record.Priority = priority.ToString();
            entry.Record.StatusMessage = $"Priority updated to {priority}.";
            PersistStateLocked();

            if (entry.Record.JobId > 0)
            {
                spoolerJobId = entry.Record.JobId;
            }
            printerName = entry.Record.PrinterName;
        }
        finally
        {
            _stateLock.Release();
        }

        if (spoolerJobId.HasValue)
        {
            await _printService.TrySetSpoolerJobPriorityAsync(printerName, spoolerJobId.Value, priority, ct);
        }

        SignalWorker();
        await _stateLock.WaitAsync(ct);
        try
        {
            entry = FindEntryLocked(jobIdentifier, null)!;
            return BuildControlResponse(entry, true, $"Priority set to {priority}.");
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task<bool> DeleteJobAsync(string jobIdentifier, CancellationToken ct = default)
    {
        await _stateLock.WaitAsync(ct);
        try
        {
            var entry = FindEntryLocked(jobIdentifier, null);
            if (entry == null) return false;
            if (!IsTerminalStatus(entry.Record.Status) &&
                !entry.Record.Status.Equals("Scheduled", StringComparison.OrdinalIgnoreCase) &&
                !entry.Record.Status.Equals("Queued", StringComparison.OrdinalIgnoreCase) &&
                !entry.Record.Status.Equals("Paused", StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }

            DeletePayloadFile(entry);
            _entries.Remove(entry);
            PersistStateLocked();
            return true;
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task ClearHistoryAsync(CancellationToken ct = default)
    {
        await _stateLock.WaitAsync(ct);
        try
        {
            var toRemove = _entries.Where(e => IsTerminalStatus(e.Record.Status)).ToList();
            foreach (var item in toRemove)
            {
                DeletePayloadFile(item);
                _entries.Remove(item);
            }
            PersistStateLocked();
        }
        finally
        {
            _stateLock.Release();
        }
    }

    public async Task ProcessTickAsync(CancellationToken ct = default)
    {
        var now = DateTime.UtcNow;

        // 1. Collect active spooler jobs & promote due scheduled jobs first
        List<ManagedJobEntry> activeSpoolerJobs;
        await _stateLock.WaitAsync(ct);
        try
        {
            var promoted = false;
            foreach (var entry in _entries)
            {
                if (entry.Record.Status.Equals("Scheduled", StringComparison.OrdinalIgnoreCase) &&
                    !entry.PausedBeforeSpool &&
                    entry.Record.ScheduledAt.HasValue &&
                    entry.Record.ScheduledAt.Value <= now)
                {
                    entry.Record.Status = "Queued";
                    entry.Record.StatusMessage = "Scheduled time reached; queued for printing.";
                    promoted = true;
                }
            }

            if (promoted)
            {
                PersistStateLocked();
            }

            activeSpoolerJobs = _entries
                .Where(e => e.Record.JobId > 0 && !IsTerminalStatus(e.Record.Status))
                .ToList();
        }
        finally
        {
            _stateLock.Release();
        }

        // 2. Refresh active spooler statuses first so newly finished jobs immediately unblock printers
        foreach (var active in activeSpoolerJobs)
        {
            if (ct.IsCancellationRequested) break;
            await RefreshSingleEntryFromSpoolerAsync(active, ct);
        }

        // 3. Re-evaluate free printers after polling spooler, then dispatch highest priority job per free printer
        List<string> readyPrinters;
        await _stateLock.WaitAsync(ct);
        try
        {
            var checkNow = DateTime.UtcNow;
            var busyPrinters = _entries
                .Where(e => IsActiveSpoolStatus(e.Record.Status))
                .Select(e => e.Record.PrinterName)
                .ToHashSet(StringComparer.OrdinalIgnoreCase);

            readyPrinters = _entries
                .Where(e =>
                    e.Record.Status.Equals("Queued", StringComparison.OrdinalIgnoreCase) &&
                    !e.PausedBeforeSpool &&
                    (e.Record.NextRetryAt == null || e.Record.NextRetryAt <= checkNow) &&
                    !busyPrinters.Contains(e.Record.PrinterName))
                .Select(e => e.Record.PrinterName)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToList();
        }
        finally
        {
            _stateLock.Release();
        }

        foreach (var printer in readyPrinters)
        {
            if (ct.IsCancellationRequested) break;
            _ = DispatchNextReadyJobForPrinterAsync(printer, ct);
        }

        // Periodic cleanup of orphaned/expired payload files
        if ((now - _lastCleanupUtc).TotalMinutes >= 15)
        {
            _lastCleanupUtc = now;
            await CleanupExpiredPayloadsAsync(ct);
        }
    }

    private async Task DispatchNextReadyJobForPrinterAsync(string printerName, CancellationToken ct)
    {
        var printerSem = _printerSemaphores.GetOrAdd(printerName, _ => new SemaphoreSlim(1, 1));
        if (!await printerSem.WaitAsync(0, ct))
        {
            return; // Another worker is already dispatching on this printer — never interrupt active job
        }

        try
        {
            ManagedJobEntry? candidate = null;
            string? payloadPath = null;
            var now = DateTime.UtcNow;

            await _stateLock.WaitAsync(ct);
            try
            {
                var hasActive = _entries.Any(e =>
                    string.Equals(e.Record.PrinterName, printerName, StringComparison.OrdinalIgnoreCase) &&
                    IsActiveSpoolStatus(e.Record.Status));
                if (hasActive) return;

                candidate = _entries
                    .Where(e =>
                        string.Equals(e.Record.PrinterName, printerName, StringComparison.OrdinalIgnoreCase) &&
                        e.Record.Status.Equals("Queued", StringComparison.OrdinalIgnoreCase) &&
                        !e.PausedBeforeSpool &&
                        (e.Record.NextRetryAt == null || e.Record.NextRetryAt <= now))
                    .OrderByDescending(e => e.Record.PriorityWeight)
                    .ThenBy(e => e.Record.SubmittedAt)
                    .ThenBy(e => e.Sequence)
                    .FirstOrDefault();

                if (candidate == null) return;

                payloadPath = string.IsNullOrWhiteSpace(candidate.PayloadFileName)
                    ? null
                    : Path.Combine(_jobsPayloadDir, candidate.PayloadFileName);

                if (string.IsNullOrWhiteSpace(payloadPath) || !File.Exists(payloadPath))
                {
                    candidate.Record.Status = "Failed";
                    candidate.Record.CompletedAt = now;
                    candidate.Record.CanPause = false;
                    candidate.Record.CanResume = false;
                    candidate.Record.CanCancel = false;
                    candidate.Record.ErrorMessage = "Queued PDF payload is missing or expired.";
                    candidate.Record.StatusMessage = candidate.Record.ErrorMessage;
                    PersistStateLocked();
                    CompleteWaiter(candidate.Record.Id, new PrintJobResponse
                    {
                        Success = false,
                        JobUuid = candidate.Record.Id,
                        Printer = candidate.Record.PrinterName,
                        Status = "Failed",
                        Error = candidate.Record.ErrorMessage
                    });
                    return;
                }

                candidate.Record.Status = "Processing";
                candidate.Record.StartedAt ??= now;
                candidate.Record.NextRetryAt = null;
                candidate.Record.CanPause = false;
                candidate.Record.CanResume = false;
                candidate.Record.CanCancel = true;
                candidate.Record.StatusMessage = "Rendering and submitting to Windows Print Spooler...";
                PersistStateLocked();
            }
            finally
            {
                _stateLock.Release();
            }

            using var jobCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            _activeCancellations[candidate.Record.Id] = jobCts;
            PrintJobResponse printResult;

            try
            {
                var fileInfo = new FileInfo(payloadPath);
                await using var fs = File.OpenRead(payloadPath);
                printResult = await _printService.PrintPdfAsync(
                    candidate.Record.PrinterName,
                    candidate.Record.DocumentName,
                    fs,
                    fileInfo.Length,
                    candidate.Options,
                    jobCts.Token);
            }
            catch (OperationCanceledException)
            {
                printResult = new PrintJobResponse
                {
                    Success = false,
                    Printer = candidate.Record.PrinterName,
                    Status = "Cancelled",
                    Error = "Print dispatch was cancelled."
                };
            }
            catch (Exception ex)
            {
                printResult = new PrintJobResponse
                {
                    Success = false,
                    Printer = candidate.Record.PrinterName,
                    Status = "Failed",
                    Error = ex.Message
                };
            }
            finally
            {
                _activeCancellations.TryRemove(candidate.Record.Id, out _);
            }

            await _stateLock.WaitAsync(ct);
            try
            {
                var entry = FindEntryLocked(candidate.Record.Id, null);
                if (entry == null) return;

                if (entry.Record.Status.Equals("Cancelled", StringComparison.OrdinalIgnoreCase))
                {
                    DeletePayloadFile(entry);
                    CompleteWaiter(entry.Record.Id, new PrintJobResponse
                    {
                        Success = false,
                        JobUuid = entry.Record.Id,
                        Printer = entry.Record.PrinterName,
                        Status = "Cancelled",
                        Error = "Cancelled"
                    });
                    return;
                }

                printResult.JobUuid = entry.Record.Id;
                printResult.Priority = entry.Record.Priority;
                printResult.TotalPages = entry.Record.TotalPages;

                if (!printResult.Success)
                {
                    if (IsSafeToAutoRetry(entry.Record, printResult.Status))
                    {
                        entry.Record.RetryCount += 1;
                        entry.Record.Status = "Queued";
                        entry.Record.NextRetryAt = DateTime.UtcNow.AddSeconds(entry.Record.RetryIntervalSeconds);
                        entry.Record.CanPause = true;
                        entry.Record.CanResume = false;
                        entry.Record.CanCancel = true;
                        entry.Record.ErrorMessage = printResult.Error;
                        entry.Record.StatusMessage =
                            $"Retry {entry.Record.RetryCount}/{entry.Record.MaxRetries} scheduled in {entry.Record.RetryIntervalSeconds}s: {printResult.Error}";
                    }
                    else
                    {
                        entry.Record.Status = "Failed";
                        entry.Record.CompletedAt = DateTime.UtcNow;
                        entry.Record.CanPause = false;
                        entry.Record.CanResume = false;
                        entry.Record.CanCancel = false;
                        entry.Record.ErrorMessage = printResult.Error;
                        entry.Record.StatusMessage = entry.Record.OutcomeUncertain
                            ? "Failed (outcome uncertain; auto-retry blocked to prevent duplicate printing)"
                            : (printResult.Error ?? "Print job failed.");
                        DeletePayloadFile(entry);
                    }

                    PersistStateLocked();
                    CompleteWaiter(entry.Record.Id, printResult);
                    return;
                }

                // Submitted cleanly!
                if (printResult.Verified && printResult.JobId is > 0)
                {
                    entry.Record.JobId = printResult.JobId.Value;
                    entry.Record.Verified = true;
                    entry.Record.Status = "Printing";
                    entry.Record.CanPause = true;
                    entry.Record.CanResume = false;
                    entry.Record.CanCancel = true;
                    entry.Record.StatusMessage = printResult.Message;
                    DeletePayloadFile(entry);
                }
                else
                {
                    // Sumatra exited without confirmed spooler job ID: mark unverified & DO NOT retry
                    entry.Record.Verified = false;
                    entry.Record.ConfirmedPrinted = false;
                    entry.Record.OutcomeUncertain = true;
                    entry.Record.Status = "SentToPrinter";
                    entry.Record.CompletedAt = DateTime.UtcNow;
                    entry.Record.CanPause = false;
                    entry.Record.CanResume = false;
                    entry.Record.CanCancel = false;
                    entry.Record.StatusMessage = printResult.Message;
                    DeletePayloadFile(entry);
                }

                PersistStateLocked();
                CompleteWaiter(entry.Record.Id, printResult);
            }
            finally
            {
                _stateLock.Release();
            }
        }
        finally
        {
            printerSem.Release();
        }
    }

    private async Task RefreshSingleEntryFromSpoolerAsync(ManagedJobEntry entry, CancellationToken ct)
    {
        if (entry.Record.JobId <= 0) return;

        JobStatusResponse live;
        try
        {
            live = await _printService.GetJobStatusAsync(entry.Record.PrinterName, entry.Record.JobId, ct);
        }
        catch
        {
            return;
        }

        await _stateLock.WaitAsync(ct);
        try
        {
            var current = FindEntryLocked(entry.Record.Id, null);
            if (current == null || IsTerminalStatus(current.Record.Status)) return;

            if (live.TotalPages > 0)
            {
                current.Record.TotalPages = live.TotalPages;
            }
            if (live.PagesPrinted > current.Record.PagesPrinted)
            {
                current.Record.PagesPrinted = live.PagesPrinted;
            }

            if (live.ConfirmedPrinted)
            {
                current.ObservedSpoolerPrinted = true;
                current.Record.ConfirmedPrinted = true;
                current.Record.Status = "Completed";
                current.Record.CompletedAt = DateTime.UtcNow;
                current.Record.PagesPrinted = Math.Max(current.Record.PagesPrinted, current.Record.TotalPages);
                current.Record.CanPause = false;
                current.Record.CanResume = false;
                current.Record.CanCancel = false;
                current.Record.StatusMessage = live.Message;
            }
            else if (live.Status.Equals("Cancelled", StringComparison.OrdinalIgnoreCase))
            {
                MarkCancelledLocked(current, live.Message);
            }
            else if (!live.InSpooler)
            {
                if (live.HasError)
                {
                    current.Record.OutcomeUncertain = true;
                    current.Record.ErrorMessage = live.Message;
                    current.Record.StatusMessage = live.Message;
                    current.Record.Status = "Failed";
                    current.Record.CompletedAt = DateTime.UtcNow;
                    current.Record.CanPause = false;
                    current.Record.CanResume = false;
                    current.Record.CanCancel = false;
                }
                else
                {
                    FinalizeGoneFromSpoolerLocked(current, live.Message);
                }
            }
            else
            {
                current.Record.Status = MapSpoolerStatus(live.Status);
                current.Record.CanPause = live.CanPause;
                current.Record.CanResume = live.CanResume;
                current.Record.CanCancel = live.CanCancel;
                current.Record.ErrorMessage = live.HasError ? live.Message : null;
                current.Record.StatusMessage = live.Message;
            }

            PersistStateLocked();
        }
        finally
        {
            _stateLock.Release();
        }
    }

    private void FinalizeGoneFromSpoolerLocked(ManagedJobEntry entry, string? message = null)
    {
        if (entry.ObservedSpoolerPrinted || entry.Record.ConfirmedPrinted)
        {
            entry.Record.ConfirmedPrinted = true;
            entry.Record.Status = "Completed";
            entry.Record.PagesPrinted = Math.Max(entry.Record.PagesPrinted, entry.Record.TotalPages);
            entry.Record.StatusMessage = message ?? "Confirmed printed by Windows Spooler.";
        }
        else
        {
            // Spooler handed off data to port/printer; distinguish honestly from verified output
            entry.Record.ConfirmedPrinted = false;
            entry.Record.Status = "SentToPrinter";
            entry.Record.StatusMessage = message ?? "Finished spooling on Windows; sent to printer.";
        }

        entry.Record.CompletedAt = DateTime.UtcNow;
        entry.Record.CanPause = false;
        entry.Record.CanResume = false;
        entry.Record.CanCancel = false;
        DeletePayloadFile(entry);
    }

    private static string MapSpoolerStatus(string spoolStatus)
    {
        if (spoolStatus.Equals("Paused", StringComparison.OrdinalIgnoreCase)) return "Paused";
        if (spoolStatus.Equals("Printed", StringComparison.OrdinalIgnoreCase)) return "Completed";
        if (spoolStatus.Equals("Cancelled", StringComparison.OrdinalIgnoreCase)) return "Cancelled";
        if (spoolStatus.Equals("Spooling", StringComparison.OrdinalIgnoreCase)) return "Spooling";
        if (spoolStatus.Equals("Printing", StringComparison.OrdinalIgnoreCase)) return "Printing";
        if (spoolStatus.Equals("Queued", StringComparison.OrdinalIgnoreCase)) return "Queued";
        return spoolStatus;
    }

    private void MarkCancelledLocked(ManagedJobEntry entry, string message)
    {
        entry.PausedBeforeSpool = false;
        entry.Record.Status = "Cancelled";
        entry.Record.CompletedAt = DateTime.UtcNow;
        entry.Record.CanPause = false;
        entry.Record.CanResume = false;
        entry.Record.CanCancel = false;
        entry.Record.StatusMessage = message;
        DeletePayloadFile(entry);
    }

    private async Task<PrintJobResponse> BuildCurrentResponseAsync(string jobUuid)
    {
        await _stateLock.WaitAsync();
        try
        {
            var entry = FindEntryLocked(jobUuid, null);
            if (entry == null)
            {
                return new PrintJobResponse { Success = false, JobUuid = jobUuid, Error = "Job not found." };
            }

            return new PrintJobResponse
            {
                Success = !entry.Record.Status.Equals("Failed", StringComparison.OrdinalIgnoreCase) &&
                          !entry.Record.Status.Equals("Cancelled", StringComparison.OrdinalIgnoreCase),
                Verified = entry.Record.Verified,
                Queued = !IsTerminalStatus(entry.Record.Status),
                JobUuid = entry.Record.Id,
                JobId = entry.Record.JobId > 0 ? entry.Record.JobId : null,
                Status = entry.Record.Status,
                Priority = entry.Record.Priority,
                ScheduledAt = entry.Record.ScheduledAt,
                Printer = entry.Record.PrinterName,
                FileSizeKb = Math.Max(1, entry.Record.SizeBytes / 1024),
                TotalPages = entry.Record.TotalPages,
                Message = entry.Record.StatusMessage ?? $"Job {entry.Record.Status}",
                Error = entry.Record.ErrorMessage
            };
        }
        finally
        {
            _stateLock.Release();
        }
    }

    private static JobStatusResponse ToJobStatusResponse(ManagedJobEntry entry)
    {
        var r = entry.Record;
        int? pct = r.TotalPages > 0
            ? Math.Clamp((int)Math.Round(r.PagesPrinted * 100.0 / r.TotalPages), 0, 100)
            : null;
        return new JobStatusResponse
        {
            JobId = r.JobId,
            JobUuid = r.Id,
            Printer = r.PrinterName,
            DocumentName = r.DocumentName,
            Status = r.Status,
            Priority = r.Priority,
            InSpooler = r.JobId > 0 && !IsTerminalStatus(r.Status),
            IsTerminal = IsTerminalStatus(r.Status),
            HasError = r.Status.Equals("Failed", StringComparison.OrdinalIgnoreCase) ||
                       !string.IsNullOrWhiteSpace(r.ErrorMessage),
            ConfirmedPrinted = r.ConfirmedPrinted,
            OutcomeUncertain = r.OutcomeUncertain,
            PagesPrinted = r.PagesPrinted,
            TotalPages = r.TotalPages,
            ProgressPercent = pct,
            RetryCount = r.RetryCount,
            MaxRetries = r.MaxRetries,
            ScheduledAt = r.ScheduledAt,
            NextRetryAt = r.NextRetryAt,
            CanPause = r.CanPause,
            CanResume = r.CanResume,
            CanCancel = r.CanCancel,
            Message = r.StatusMessage ?? $"{r.DocumentName}: {r.Status}",
            Error = r.ErrorMessage
        };
    }

    private static JobControlResponse BuildControlResponse(
        ManagedJobEntry entry,
        bool success,
        string message,
        string? error = null)
    {
        return new JobControlResponse
        {
            Success = success,
            JobUuid = entry.Record.Id,
            JobId = entry.Record.JobId > 0 ? entry.Record.JobId : null,
            Status = entry.Record.Status,
            CanPause = entry.Record.CanPause,
            CanResume = entry.Record.CanResume,
            CanCancel = entry.Record.CanCancel,
            Message = message,
            Error = error
        };
    }

    private ManagedJobEntry? FindEntryLocked(string jobIdentifier, string? printerName)
    {
        var byUuid = _entries.FirstOrDefault(e =>
            string.Equals(e.Record.Id, jobIdentifier, StringComparison.OrdinalIgnoreCase));
        if (byUuid != null) return byUuid;

        if (int.TryParse(jobIdentifier, out var spoolId) && spoolId > 0)
        {
            return _entries.FirstOrDefault(e =>
                e.Record.JobId == spoolId &&
                (string.IsNullOrWhiteSpace(printerName) ||
                 string.Equals(e.Record.PrinterName, printerName, StringComparison.OrdinalIgnoreCase)));
        }

        return null;
    }

    private void LoadInitialState()
    {
        try
        {
            if (File.Exists(_storePath))
            {
                var json = File.ReadAllText(_storePath);
                var snapshot = JsonSerializer.Deserialize<JobStoreSnapshot>(json, JsonOptions);
                if (snapshot != null)
                {
                    _nextSequence = Math.Max(1, snapshot.NextSequence);
                    _entries.AddRange(snapshot.Jobs);
                    RecoverInterruptedJobsAfterRestart();
                    return;
                }
            }

            if (File.Exists(_historyPath))
            {
                var legacyJson = File.ReadAllText(_historyPath);
                var legacy = JsonSerializer.Deserialize<List<PrintJobRecord>>(legacyJson, JsonOptions) ?? [];
                foreach (var r in legacy)
                {
                    _entries.Add(new ManagedJobEntry
                    {
                        Record = r,
                        Sequence = _nextSequence++
                    });
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Could not load persisted print job store.");
        }
    }

    private void RecoverInterruptedJobsAfterRestart()
    {
        var dirty = false;
        foreach (var entry in _entries)
        {
            if (entry.Record.Status.Equals("Processing", StringComparison.OrdinalIgnoreCase))
            {
                // Agent stopped mid-dispatch before SpoolerJobId confirmed:
                if (entry.Record.JobId <= 0 && !string.IsNullOrWhiteSpace(entry.PayloadFileName) &&
                    File.Exists(Path.Combine(_jobsPayloadDir, entry.PayloadFileName)))
                {
                    entry.Record.Status = "Queued";
                    entry.Record.CanPause = true;
                    entry.Record.CanCancel = true;
                    entry.Record.StatusMessage = "Re-queued safely after service restart.";
                    dirty = true;
                }
                else
                {
                    entry.Record.OutcomeUncertain = true;
                    entry.Record.Status = "Failed";
                    entry.Record.CanPause = false;
                    entry.Record.CanCancel = false;
                    entry.Record.ErrorMessage = "Service restarted before spooler confirmation.";
                    dirty = true;
                }
            }
        }

        if (dirty)
        {
            PersistStateLocked();
        }
    }

    private void PersistStateLocked()
    {
        try
        {
            if (_entries.Count > _options.MaxJobHistoryCount)
            {
                // Trim oldest terminal entries safely
                var terminal = _entries
                    .Where(e => IsTerminalStatus(e.Record.Status))
                    .OrderBy(e => e.Record.SubmittedAt)
                    .ToList();
                var toDrop = _entries.Count - _options.MaxJobHistoryCount;
                for (var i = 0; i < toDrop && i < terminal.Count; i++)
                {
                    DeletePayloadFile(terminal[i]);
                    _entries.Remove(terminal[i]);
                }
            }

            var snapshot = new JobStoreSnapshot
            {
                NextSequence = _nextSequence,
                Jobs = _entries
            };

            WriteAtomic(_storePath, JsonSerializer.Serialize(snapshot, JsonOptions));
            WriteAtomic(_historyPath, JsonSerializer.Serialize(_entries.Select(e => e.Record).ToList(), JsonOptions));
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not persist print job queue store.");
        }
    }

    private async Task CleanupExpiredPayloadsAsync(CancellationToken ct)
    {
        var cutoff = DateTime.UtcNow.AddHours(-Math.Max(1, _options.JobFileRetentionHours));
        await _stateLock.WaitAsync(ct);
        try
        {
            var referenced = _entries
                .Where(e => !IsTerminalStatus(e.Record.Status) && !string.IsNullOrWhiteSpace(e.PayloadFileName))
                .Select(e => e.PayloadFileName!)
                .ToHashSet(StringComparer.OrdinalIgnoreCase);

            if (Directory.Exists(_jobsPayloadDir))
            {
                foreach (var file in Directory.EnumerateFiles(_jobsPayloadDir, "*.pdf"))
                {
                    var name = Path.GetFileName(file);
                    if (!referenced.Contains(name))
                    {
                        var info = new FileInfo(file);
                        if (info.LastWriteTimeUtc < cutoff)
                        {
                            TryDeleteFile(file);
                        }
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Failed during expired payload cleanup.");
        }
        finally
        {
            _stateLock.Release();
        }
    }

    private void DeletePayloadFile(ManagedJobEntry entry)
    {
        if (string.IsNullOrWhiteSpace(entry.PayloadFileName)) return;
        var path = Path.Combine(_jobsPayloadDir, entry.PayloadFileName);
        TryDeleteFile(path);
        entry.PayloadFileName = null;
    }

    private static void TryDeleteFile(string path)
    {
        try
        {
            if (File.Exists(path)) File.Delete(path);
        }
        catch { }
    }

    private static void WriteAtomic(string destinationPath, string content)
    {
        var dir = Path.GetDirectoryName(destinationPath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        var temp = $"{destinationPath}.{Guid.NewGuid():N}.tmp";
        File.WriteAllText(temp, content, Encoding.UTF8);
        File.Move(temp, destinationPath, overwrite: true);
    }

    private void SignalWorker()
    {
        try { _wakeSignal.Release(); } catch { }
    }

    private void CompleteWaiter(string jobUuid, PrintJobResponse response)
    {
        if (_pendingWaiters.TryRemove(jobUuid, out var tcs))
        {
            tcs.TrySetResult(response);
        }
    }

    private static async Task<int> ReadExactAsync(Stream stream, byte[] buffer, CancellationToken ct)
    {
        var offset = 0;
        while (offset < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(offset, buffer.Length - offset), ct);
            if (n == 0) break;
            offset += n;
        }
        return offset;
    }

    private static int EstimatePdfPages(string pdfPath)
    {
        try
        {
            var bytes = File.ReadAllBytes(pdfPath);
            var text = Encoding.Latin1.GetString(bytes);
            var count = 0;
            var idx = 0;
            while ((idx = text.IndexOf("/Type /Page", idx, StringComparison.Ordinal)) >= 0)
            {
                var nextIdx = idx + 11;
                if (nextIdx >= text.Length || text[nextIdx] != 's') // exclude /Type /Pages
                {
                    count++;
                }
                idx = nextIdx;
            }
            return count;
        }
        catch
        {
            return 0;
        }
    }

    private static string BuildOptionsSummary(AgentPrintOptions options)
    {
        var parts = new List<string>
        {
            options.Copies == 1 ? "1 copy" : $"{options.Copies} copies",
            string.IsNullOrWhiteSpace(options.PageRange) ? "All pages" : $"Pages {options.PageRange}",
            string.IsNullOrWhiteSpace(options.PaperSize) ? "A4" : options.PaperSize.ToUpperInvariant(),
            string.Equals(options.Orientation, "landscape", StringComparison.OrdinalIgnoreCase) ? "Landscape" : "Portrait"
        };
        if (!options.FitToPage) parts.Add("Actual size");
        return string.Join(" • ", parts);
    }

    private static PrintJobRecord CloneRecord(PrintJobRecord source) => new()
    {
        Id = source.Id,
        JobId = source.JobId,
        ClientJobId = source.ClientJobId,
        DocumentName = source.DocumentName,
        PrinterName = source.PrinterName,
        ClientName = source.ClientName,
        SubmittedAt = source.SubmittedAt,
        ScheduledAt = source.ScheduledAt,
        StartedAt = source.StartedAt,
        CompletedAt = source.CompletedAt,
        SizeBytes = source.SizeBytes,
        Status = source.Status,
        Priority = source.Priority,
        Copies = source.Copies,
        TotalPages = source.TotalPages,
        PagesPrinted = source.PagesPrinted,
        OptionsSummary = source.OptionsSummary,
        Verified = source.Verified,
        ConfirmedPrinted = source.ConfirmedPrinted,
        OutcomeUncertain = source.OutcomeUncertain,
        RetryCount = source.RetryCount,
        MaxRetries = source.MaxRetries,
        RetryIntervalSeconds = source.RetryIntervalSeconds,
        NextRetryAt = source.NextRetryAt,
        CanPause = source.CanPause,
        CanResume = source.CanResume,
        CanCancel = source.CanCancel,
        ErrorMessage = source.ErrorMessage,
        StatusMessage = source.StatusMessage
    };
}
