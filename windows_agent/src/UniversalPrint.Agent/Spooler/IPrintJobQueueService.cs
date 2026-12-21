using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Spooler;

public sealed record PrintEnqueueRequest(
    string PrinterName,
    string DocumentName,
    string ClientName,
    Stream PdfStream,
    long ContentLength,
    AgentPrintOptions Options,
    DateTime? ScheduledAtUtc = null,
    string? ClientJobId = null,
    int MaxRetries = 0,
    int RetryIntervalSeconds = 15,
    int TotalPagesHint = 0,
    bool WaitForDispatch = true);

public interface IPrintJobQueueService
{
    Task<PrintJobResponse> EnqueueOrPrintAsync(PrintEnqueueRequest request, CancellationToken ct = default);
    Task<List<PrintJobRecord>> GetJobsAsync(CancellationToken ct = default);
    Task<JobStatusResponse?> GetJobStatusAsync(string jobIdentifier, string? printerName = null, CancellationToken ct = default);
    Task<JobControlResponse> PauseJobAsync(string jobIdentifier, CancellationToken ct = default);
    Task<JobControlResponse> ResumeJobAsync(string jobIdentifier, CancellationToken ct = default);
    Task<JobControlResponse> CancelJobAsync(string jobIdentifier, CancellationToken ct = default);
    Task<JobControlResponse> UpdatePriorityAsync(string jobIdentifier, PrintJobPriority priority, CancellationToken ct = default);
    Task<bool> DeleteJobAsync(string jobIdentifier, CancellationToken ct = default);
    Task ClearHistoryAsync(CancellationToken ct = default);
    Task ProcessTickAsync(CancellationToken ct = default);
}
