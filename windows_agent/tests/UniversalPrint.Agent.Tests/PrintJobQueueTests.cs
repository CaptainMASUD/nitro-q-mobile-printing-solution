using System.Text;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public sealed class PrintJobQueueTests : IDisposable
{
    private readonly string _tempDir;
    private static readonly byte[] MinimalPdfBytes = Encoding.ASCII.GetBytes(
        "%PDF-1.4\n1 0 obj<</Type /Catalog /Pages 2 0 R>>endobj\n2 0 obj<</Type /Pages /Kids[3 0 R 4 0 R]/Count 2>>endobj\n3 0 obj<</Type /Page /Parent 2 0 R>>endobj\n4 0 obj<</Type /Page /Parent 2 0 R>>endobj\n%%EOF");

    public PrintJobQueueTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"UPQueue_Test_{Guid.NewGuid():N}");
        Directory.CreateDirectory(_tempDir);
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_tempDir)) Directory.Delete(_tempDir, true);
        }
        catch { }
    }

    private sealed class FakePrintService : IPrintService
    {
        private int _nextJobId = 500;
        public int LastCreatedJobId { get; private set; }
        public List<(string DocumentName, PrintJobPriority Priority)> DispatchOrder { get; } = [];
        public Dictionary<int, JobStatusResponse> SpoolerJobs { get; } = new();
        public List<(int JobId, SpoolerJobCommand Command)> CommandsReceived { get; } = [];
        public Func<string, AgentPrintOptions?, PrintJobResponse>? CustomPrintHandler { get; set; }
        public TaskCompletionSource<bool>? BlockPrintUntil { get; set; }
        public bool FailNextControl { get; set; }

        public Task<List<PrinterInfo>> GetPrintersAsync(CancellationToken ct = default) =>
            Task.FromResult(new List<PrinterInfo>
            {
                new() { Name = "HP LaserJet Pro M12a", IsDefault = true, Status = "Normal" }
            });

        public Task<PrinterStatusResponse> GetPrinterStatusAsync(string printerName, CancellationToken ct = default) =>
            Task.FromResult(new PrinterStatusResponse { Printer = printerName, IsOnline = true, PrinterStatus = "Normal" });

        public Task<JobStatusResponse> GetJobStatusAsync(string printerName, int jobId, CancellationToken ct = default)
        {
            if (SpoolerJobs.TryGetValue(jobId, out var status))
            {
                return Task.FromResult(status);
            }
            return Task.FromResult(new JobStatusResponse
            {
                JobId = jobId,
                Printer = printerName,
                Status = "Sent to printer",
                InSpooler = false,
                IsTerminal = true,
                ConfirmedPrinted = false
            });
        }

        public Task<SpoolerControlResult> ControlSpoolerJobAsync(string printerName, int jobId, SpoolerJobCommand command, CancellationToken ct = default)
        {
            CommandsReceived.Add((jobId, command));
            if (FailNextControl || !SpoolerJobs.ContainsKey(jobId))
            {
                return Task.FromResult(new SpoolerControlResult(false, false, "NotInSpooler", "Job already left spooler.", "JobNotInSpooler"));
            }

            if (command == SpoolerJobCommand.Pause)
            {
                SpoolerJobs[jobId].Status = "Paused";
                SpoolerJobs[jobId].CanPause = false;
                SpoolerJobs[jobId].CanResume = true;
            }
            else if (command == SpoolerJobCommand.Resume)
            {
                SpoolerJobs[jobId].Status = "Printing";
                SpoolerJobs[jobId].CanPause = true;
                SpoolerJobs[jobId].CanResume = false;
            }
            else if (command == SpoolerJobCommand.Cancel)
            {
                SpoolerJobs[jobId].Status = "Cancelled";
                SpoolerJobs[jobId].IsTerminal = true;
                SpoolerJobs[jobId].HasError = true;
            }

            return Task.FromResult(new SpoolerControlResult(true, true, SpoolerJobs[jobId].Status, $"Applied {command}"));
        }

        public Task<bool> TrySetSpoolerJobPriorityAsync(string printerName, int jobId, PrintJobPriority priority, CancellationToken ct = default) =>
            Task.FromResult(true);

        public async Task<PrintJobResponse> PrintPdfAsync(
            string printerName,
            string jobName,
            Stream pdfStream,
            long contentLength,
            AgentPrintOptions? options = null,
            CancellationToken ct = default)
        {
            if (BlockPrintUntil != null)
            {
                await BlockPrintUntil.Task.WaitAsync(ct);
            }

            var prio = options?.Priority ?? PrintJobPriority.Normal;
            DispatchOrder.Add((jobName, prio));

            if (CustomPrintHandler != null)
            {
                return CustomPrintHandler(jobName, options);
            }

            var id = Interlocked.Increment(ref _nextJobId);
            LastCreatedJobId = id;
            SpoolerJobs[id] = new JobStatusResponse
            {
                JobId = id,
                Printer = printerName,
                DocumentName = jobName,
                Status = "Printing",
                InSpooler = true,
                TotalPages = 4,
                PagesPrinted = 2,
                ProgressPercent = 50,
                CanPause = true,
                CanCancel = true
            };
            return new PrintJobResponse
            {
                Success = true,
                Verified = true,
                JobId = id,
                Printer = printerName,
                Status = "Printing",
                Message = $"Job #{id} accepted."
            };
        }

        public Task<bool> IsSpoolerServiceRunningAsync(CancellationToken ct = default) => Task.FromResult(true);
    }

    private PrintJobQueueService CreateService(FakePrintService fakePrint)
    {
        var opts = Options.Create(new AgentOptions
        {
            DataDirectory = _tempDir,
            JobFileRetentionHours = 1,
            SchedulerTickMs = 50
        });
        return new PrintJobQueueService(opts, fakePrint, NullLogger<PrintJobQueueService>.Instance);
    }

    [Fact]
    public async Task ScheduledJob_PersistsAcrossRestart_AndExecutesWhenDue()
    {
        var fake = new FakePrintService();
        var queue = CreateService(fake);

        using var ms = new MemoryStream(MinimalPdfBytes);
        var scheduledResp = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            PrinterName: "HP LaserJet Pro M12a",
            DocumentName: "NightReport.pdf",
            ClientName: "Phone",
            PdfStream: ms,
            ContentLength: MinimalPdfBytes.Length,
            Options: new AgentPrintOptions { Priority = PrintJobPriority.High },
            ScheduledAtUtc: DateTime.UtcNow.AddSeconds(2),
            WaitForDispatch: false));

        Assert.True(scheduledResp.Success);
        Assert.True(scheduledResp.Queued);
        Assert.Equal("Scheduled", scheduledResp.Status);
        Assert.NotNull(scheduledResp.JobUuid);
        Assert.Empty(fake.DispatchOrder);

        // Recreate queue simulating Windows Service reboot/restart while mobile app is closed
        var restartedQueue = CreateService(fake);
        var persisted = await restartedQueue.GetJobsAsync();
        Assert.Single(persisted);
        Assert.Equal("Scheduled", persisted[0].Status);

        await Task.Delay(2300);
        await restartedQueue.ProcessTickAsync();
        await Task.Delay(150);

        Assert.Single(fake.DispatchOrder);
        Assert.Equal("NightReport.pdf", fake.DispatchOrder[0].DocumentName);
    }

    [Fact]
    public async Task PriorityQueue_DoesNotInterruptActiveJob_AndOrdersPendingUrgentFirst()
    {
        var fake = new FakePrintService();
        var queue = CreateService(fake);

        // Put one active job in spooler (Printing state)
        fake.SpoolerJobs[500] = new JobStatusResponse
        {
            JobId = 500,
            Printer = "HP LaserJet Pro M12a",
            DocumentName = "ActiveDoc.pdf",
            Status = "Printing",
            InSpooler = true,
            TotalPages = 5,
            PagesPrinted = 1,
            CanPause = true,
            CanCancel = true
        };

        // Enqueue an active Printing job + 3 queued jobs of varying priorities while active job prints
        using var sActive = new MemoryStream(MinimalPdfBytes);
        fake.CustomPrintHandler = (name, _) => new PrintJobResponse
        {
            Success = true,
            Verified = true,
            JobId = 500,
            Printer = "HP LaserJet Pro M12a",
            Status = "Printing"
        };
        await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "ActiveDoc.pdf", "Phone", sActive, MinimalPdfBytes.Length,
            new AgentPrintOptions { Priority = PrintJobPriority.Normal }, WaitForDispatch: true));
        fake.CustomPrintHandler = null;

        // While ActiveDoc (#500) is actively printing, submit Low, Urgent, Normal
        await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "LowDoc.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions { Priority = PrintJobPriority.Low }, WaitForDispatch: false));
        await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "NormalDoc.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions { Priority = PrintJobPriority.Normal }, WaitForDispatch: false));
        await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "UrgentDoc.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions { Priority = PrintJobPriority.Urgent }, WaitForDispatch: false));

        // Tick while #500 is still Printing -> pending jobs MUST NOT interrupt ActiveDoc
        await queue.ProcessTickAsync();
        await Task.Delay(100);
        Assert.Single(fake.DispatchOrder);

        // Complete #500 one job at a time and tick
        fake.SpoolerJobs[500] = new JobStatusResponse
        {
            JobId = 500, Printer = "HP LaserJet Pro M12a", Status = "Printed", ConfirmedPrinted = true, IsTerminal = true, InSpooler = true
        };

        for (var round = 0; round < 3; round++)
        {
            await queue.ProcessTickAsync();
            await Task.Delay(150);
            var latestId = fake.LastCreatedJobId;
            fake.SpoolerJobs[latestId] = new JobStatusResponse
            {
                JobId = latestId, Printer = "HP LaserJet Pro M12a", Status = "Printed", ConfirmedPrinted = true, IsTerminal = true, InSpooler = true
            };
        }

        Assert.Equal(4, fake.DispatchOrder.Count);
        Assert.Equal(["ActiveDoc.pdf", "UrgentDoc.pdf", "NormalDoc.pdf", "LowDoc.pdf"], fake.DispatchOrder.Select(d => d.DocumentName).ToArray());
    }

    [Fact]
    public async Task PauseResumeCancel_SynchronizesWithSpoolerAndPreSpoolState()
    {
        var fake = new FakePrintService();
        var queue = CreateService(fake);

        // 1. Pre-spool scheduled pause/resume/cancel
        var scheduled = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "Later.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions(), ScheduledAtUtc: DateTime.UtcNow.AddMinutes(10), WaitForDispatch: false));

        var pausePre = await queue.PauseJobAsync(scheduled.JobUuid!);
        Assert.True(pausePre.Success);
        Assert.Equal("Paused", pausePre.Status);
        Assert.True(pausePre.CanResume);

        var resumePre = await queue.ResumeJobAsync(scheduled.JobUuid!);
        Assert.True(resumePre.Success);
        Assert.Equal("Scheduled", resumePre.Status);
        Assert.True(resumePre.CanPause);

        // 2. Active WinSpool pause, resume, cancel
        var immediate = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "ActiveSpool.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions(), WaitForDispatch: true));
        Assert.True(immediate.Success);
        Assert.NotNull(immediate.JobId);

        var pauseSpool = await queue.PauseJobAsync(immediate.JobUuid!);
        Assert.True(pauseSpool.Success);
        Assert.Equal("Paused", pauseSpool.Status);

        var resumeSpool = await queue.ResumeJobAsync(immediate.JobUuid!);
        Assert.True(resumeSpool.Success);
        Assert.Equal("Printing", resumeSpool.Status);

        var cancelSpool = await queue.CancelJobAsync(immediate.JobUuid!);
        Assert.True(cancelSpool.Success);
        Assert.Equal("Cancelled", cancelSpool.Status);
        Assert.False(cancelSpool.CanCancel);
        Assert.Contains(fake.CommandsReceived, c => c.JobId == immediate.JobId && c.Command == SpoolerJobCommand.Pause);
        Assert.Contains(fake.CommandsReceived, c => c.JobId == immediate.JobId && c.Command == SpoolerJobCommand.Resume);
        Assert.Contains(fake.CommandsReceived, c => c.JobId == immediate.JobId && c.Command == SpoolerJobCommand.Cancel);
    }

    [Fact]
    public async Task DuplicatePrevention_BlocksRetryOnUncertainOutcome_AndDeduplicatesClientJobId()
    {
        var fake = new FakePrintService();
        var queue = CreateService(fake);

        // Uncertain outcome must never auto-retry
        fake.CustomPrintHandler = (_, _) => new PrintJobResponse
        {
            Success = true,
            Verified = false,
            Status = "submitted_unverified",
            Printer = "HP LaserJet Pro M12a",
            Message = "Submitted but unverified"
        };

        var uncertain = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "OnceOnly.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions(), ClientJobId: "client-uuid-1", MaxRetries: 3, RetryIntervalSeconds: 5, WaitForDispatch: true));

        Assert.True(uncertain.Success);
        var status = await queue.GetJobStatusAsync(uncertain.JobUuid!);
        Assert.NotNull(status);
        Assert.True(status!.OutcomeUncertain);
        Assert.False(status.ConfirmedPrinted);
        Assert.Equal(0, status.RetryCount);

        // Idempotent duplicate clientJobId returns tracked job without reprinting
        var dup = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "OnceOnly.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions(), ClientJobId: "client-uuid-1", WaitForDispatch: false));
        Assert.True(dup.Duplicate);
        Assert.Equal(uncertain.JobUuid, dup.JobUuid);
        Assert.Single(fake.DispatchOrder);

        // Pure recoverable pre-spool error (no JobId, OutcomeUncertain == false) DOES retry once recovered
        var failCount = 0;
        fake.CustomPrintHandler = (_, _) =>
        {
            failCount++;
            if (failCount == 1)
            {
                return new PrintJobResponse { Success = false, Status = "RenderFailed", Printer = "HP LaserJet Pro M12a", Error = "Transient render glitch" };
            }
            return new PrintJobResponse { Success = true, Verified = true, JobId = 777, Printer = "HP LaserJet Pro M12a", Status = "Printing" };
        };

        var recoverable = await queue.EnqueueOrPrintAsync(new PrintEnqueueRequest(
            "HP LaserJet Pro M12a", "Recoverable.pdf", "Phone", new MemoryStream(MinimalPdfBytes), MinimalPdfBytes.Length,
            new AgentPrintOptions(), ClientJobId: "client-uuid-2", MaxRetries: 2, RetryIntervalSeconds: 5, WaitForDispatch: true));

        Assert.False(recoverable.Success);
        var retryStatus = await queue.GetJobStatusAsync(recoverable.JobUuid!);
        Assert.NotNull(retryStatus);
        Assert.Equal(1, retryStatus!.RetryCount);
        Assert.Equal("Queued", retryStatus.Status);

        Assert.False(PrintJobQueueService.IsSafeToAutoRetry(new PrintJobRecord { JobId = 42, RetryCount = 0, MaxRetries = 3 }));
        Assert.False(PrintJobQueueService.IsSafeToAutoRetry(new PrintJobRecord { OutcomeUncertain = true, RetryCount = 0, MaxRetries = 3 }));
        Assert.True(PrintJobQueueService.IsSafeToAutoRetry(new PrintJobRecord { JobId = 0, OutcomeUncertain = false, RetryCount = 0, MaxRetries = 3 }));
    }
}
