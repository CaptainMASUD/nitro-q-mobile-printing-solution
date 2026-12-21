using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class PrintJobRecord
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");

    [JsonPropertyName("jobId")]
    public int JobId { get; set; }

    [JsonPropertyName("clientJobId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? ClientJobId { get; set; }

    [JsonPropertyName("documentName")]
    public string DocumentName { get; set; } = "Document";

    [JsonPropertyName("printerName")]
    public string PrinterName { get; set; } = string.Empty;

    [JsonPropertyName("clientName")]
    public string ClientName { get; set; } = "Mobile Client";

    [JsonPropertyName("submittedAt")]
    public DateTime SubmittedAt { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("scheduledAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? ScheduledAt { get; set; }

    [JsonPropertyName("startedAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? StartedAt { get; set; }

    [JsonPropertyName("completedAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? CompletedAt { get; set; }

    [JsonPropertyName("sizeBytes")]
    public long SizeBytes { get; set; }

    [JsonPropertyName("status")]
    public string Status { get; set; } = "Completed"; // Queued, Scheduled, Processing, Printing, Paused, Completed, SentToPrinter, Failed, Cancelled

    [JsonPropertyName("priority")]
    public string Priority { get; set; } = "Normal"; // Low, Normal, High, Urgent

    [JsonPropertyName("copies")]
    public int Copies { get; set; } = 1;

    [JsonPropertyName("totalPages")]
    public int TotalPages { get; set; }

    [JsonPropertyName("pagesPrinted")]
    public int PagesPrinted { get; set; }

    [JsonPropertyName("optionsSummary")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? OptionsSummary { get; set; }

    [JsonPropertyName("verified")]
    public bool Verified { get; set; } = true;

    [JsonPropertyName("confirmedPrinted")]
    public bool ConfirmedPrinted { get; set; }

    [JsonPropertyName("outcomeUncertain")]
    public bool OutcomeUncertain { get; set; }

    [JsonPropertyName("retryCount")]
    public int RetryCount { get; set; }

    [JsonPropertyName("maxRetries")]
    public int MaxRetries { get; set; }

    [JsonPropertyName("retryIntervalSeconds")]
    public int RetryIntervalSeconds { get; set; } = 15;

    [JsonPropertyName("nextRetryAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? NextRetryAt { get; set; }

    [JsonPropertyName("canPause")]
    public bool CanPause { get; set; }

    [JsonPropertyName("canResume")]
    public bool CanResume { get; set; }

    [JsonPropertyName("canCancel")]
    public bool CanCancel { get; set; }

    [JsonPropertyName("errorMessage")]
    public string? ErrorMessage { get; set; }

    [JsonPropertyName("statusMessage")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? StatusMessage { get; set; }

    [JsonIgnore]
    public int PriorityWeight => AgentPrintOptions.ParsePriority(Priority) switch
    {
        PrintJobPriority.Urgent => 3,
        PrintJobPriority.High => 2,
        PrintJobPriority.Normal => 1,
        _ => 0
    };
}
