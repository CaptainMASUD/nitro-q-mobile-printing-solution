using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Spooler;

public enum SpoolerJobCommand
{
    Pause,
    Resume,
    Cancel
}

public sealed record SpoolerControlResult(
    bool Success,
    bool FoundInSpooler,
    string Status,
    string Message,
    string? Error = null);

public interface IPrintService
{
    Task<List<PrinterInfo>> GetPrintersAsync(CancellationToken ct = default);
    Task<PrinterStatusResponse> GetPrinterStatusAsync(string printerName, CancellationToken ct = default);
    Task<JobStatusResponse> GetJobStatusAsync(string printerName, int jobId, CancellationToken ct = default);
    Task<SpoolerControlResult> ControlSpoolerJobAsync(string printerName, int jobId, SpoolerJobCommand command, CancellationToken ct = default);
    Task<bool> TrySetSpoolerJobPriorityAsync(string printerName, int jobId, PrintJobPriority priority, CancellationToken ct = default);
    Task<PrintJobResponse> PrintPdfAsync(
        string printerName,
        string jobName,
        Stream pdfStream,
        long contentLength,
        AgentPrintOptions? options = null,
        CancellationToken ct = default);
    Task<bool> IsSpoolerServiceRunningAsync(CancellationToken ct = default);
}
