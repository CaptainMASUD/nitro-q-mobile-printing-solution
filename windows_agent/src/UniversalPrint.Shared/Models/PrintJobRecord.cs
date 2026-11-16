using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class PrintJobRecord
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");

    [JsonPropertyName("jobId")]
    public int JobId { get; set; }

    [JsonPropertyName("documentName")]
    public string DocumentName { get; set; } = "Document";

    [JsonPropertyName("printerName")]
    public string PrinterName { get; set; } = string.Empty;

    [JsonPropertyName("clientName")]
    public string ClientName { get; set; } = "Mobile Client";

    [JsonPropertyName("submittedAt")]
    public DateTime SubmittedAt { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("sizeBytes")]
    public long SizeBytes { get; set; }

    [JsonPropertyName("status")]
    public string Status { get; set; } = "Completed"; // Completed, Spooled, Failed, Rejected

    [JsonPropertyName("verified")]
    public bool Verified { get; set; } = true;

    [JsonPropertyName("errorMessage")]
    public string? ErrorMessage { get; set; }
}
