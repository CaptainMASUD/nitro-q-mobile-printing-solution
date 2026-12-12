using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Spooler;

public interface IPrintService
{
    Task<List<PrinterInfo>> GetPrintersAsync(CancellationToken ct = default);
    Task<PrinterStatusResponse> GetPrinterStatusAsync(string printerName, CancellationToken ct = default);
    Task<JobStatusResponse> GetJobStatusAsync(string printerName, int jobId, CancellationToken ct = default);
    Task<PrintJobResponse> PrintPdfAsync(
        string printerName,
        string jobName,
        Stream pdfStream,
        long contentLength,
        AgentPrintOptions? options = null,
        CancellationToken ct = default);
    Task<bool> IsSpoolerServiceRunningAsync(CancellationToken ct = default);
}
