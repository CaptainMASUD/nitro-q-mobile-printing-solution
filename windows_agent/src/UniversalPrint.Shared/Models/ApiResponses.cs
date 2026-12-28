using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class DiscoveryResponse
{
    [JsonPropertyName("service")]
    public string Service { get; set; } = "Universal Print Connector";

    [JsonPropertyName("version")]
    public string Version { get; set; } = "2.0.0";

    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = Environment.MachineName;

    [JsonPropertyName("os")]
    public string Os { get; set; } = Environment.OSVersion.VersionString;

    [JsonPropertyName("paired")]
    public bool Paired { get; set; }

    [JsonPropertyName("requiresPairing")]
    public bool RequiresPairing { get; set; } = true;

    [JsonPropertyName("tls")]
    public bool Tls { get; set; } = true;

    [JsonPropertyName("certificateSha256")]
    public string CertificateSha256 { get; set; } = string.Empty;

    [JsonPropertyName("ipAddresses")]
    public List<string> IpAddresses { get; set; } = [];
}

public class PairResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("paired")]
    public bool Paired { get; set; }

    [JsonPropertyName("authToken")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? AuthToken { get; set; }

    [JsonPropertyName("token")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Token => AuthToken;

    [JsonPropertyName("deviceId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? DeviceId { get; set; }

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; }

    [JsonPropertyName("isBlocked")]
    public bool IsBlocked { get; set; }

    [JsonPropertyName("message")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Message { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

public class HealthResponse
{
    [JsonPropertyName("status")]
    public string Status { get; set; } = "healthy";

    [JsonPropertyName("version")]
    public string Version { get; set; } = "2.0.0";

    [JsonPropertyName("authenticated")]
    public bool Authenticated { get; set; } = true;

    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = Environment.MachineName;

    [JsonPropertyName("hostname")]
    public string Hostname => MachineName;

    [JsonPropertyName("os")]
    public string Os { get; set; } = Environment.OSVersion.VersionString;

    [JsonPropertyName("spoolerService")]
    public string SpoolerService { get; set; } = "Running";

    [JsonPropertyName("activeJobs")]
    public int ActiveJobs { get; set; }

    [JsonPropertyName("printerCount")]
    public int PrinterCount { get; set; }

    [JsonPropertyName("deviceId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? DeviceId { get; set; }

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; }

    [JsonPropertyName("isBlocked")]
    public bool IsBlocked { get; set; }

    [JsonPropertyName("fileAccessExpiresAtUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FileAccessExpiresAtUtc { get; set; }

    [JsonPropertyName("fileSessionActive")]
    public bool FileSessionActive { get; set; }

    [JsonPropertyName("sessionTimeoutMinutes")]
    public int SessionTimeoutMinutes { get; set; } = 15;

    [JsonPropertyName("officeConversionAvailable")]
    public bool OfficeConversionAvailable { get; set; }

    [JsonPropertyName("timestamp")]
    public string Timestamp { get; set; } = DateTime.UtcNow.ToString("o");
}

public class PrintersResponse
{
    [JsonPropertyName("printers")]
    public List<PrinterInfo> Printers { get; set; } = [];
}

public class PrinterStatusResponse
{
    [JsonPropertyName("printer")]
    public string Printer { get; set; } = string.Empty;

    [JsonPropertyName("isOnline")]
    public bool IsOnline { get; set; }

    [JsonPropertyName("printerStatus")]
    public string PrinterStatus { get; set; } = "Ready";

    [JsonPropertyName("status")]
    public string Status => PrinterStatus;

    [JsonPropertyName("activeJobs")]
    public int ActiveJobs { get; set; }

    [JsonPropertyName("isDefault")]
    public bool IsDefault { get; set; }

    [JsonPropertyName("supportsColor")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? SupportsColor { get; set; }

    [JsonPropertyName("supportsDuplex")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? SupportsDuplex { get; set; }

    [JsonPropertyName("supportedPaperSizes")]
    public List<string> SupportedPaperSizes { get; set; } = [];

    [JsonPropertyName("hasPaperJam")]
    public bool HasPaperJam { get; set; }

    [JsonPropertyName("isPaperOut")]
    public bool IsPaperOut { get; set; }

    [JsonPropertyName("isDoorOpen")]
    public bool IsDoorOpen { get; set; }

    [JsonPropertyName("isTonerLow")]
    public bool IsTonerLow { get; set; }

    [JsonPropertyName("isNoToner")]
    public bool IsNoToner { get; set; }

    [JsonPropertyName("inkTonerStatus")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? InkTonerStatus { get; set; }

    [JsonPropertyName("faultReasons")]
    public List<string> FaultReasons { get; set; } = [];
}

public class PrintJobResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("verified")]
    public bool Verified { get; set; }

    [JsonPropertyName("queued")]
    public bool Queued { get; set; }

    [JsonPropertyName("duplicate")]
    public bool Duplicate { get; set; }

    [JsonPropertyName("jobUuid")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? JobUuid { get; set; }

    [JsonPropertyName("status")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Status { get; set; }

    [JsonPropertyName("priority")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Priority { get; set; }

    [JsonPropertyName("scheduledAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? ScheduledAt { get; set; }

    [JsonPropertyName("jobId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? JobId { get; set; }

    [JsonPropertyName("printer")]
    public string Printer { get; set; } = string.Empty;

    [JsonPropertyName("method")]
    public string Method { get; set; } = "SumatraPDF";

    [JsonPropertyName("fileSizeKb")]
    public long FileSizeKb { get; set; }

    [JsonPropertyName("totalPages")]
    public int TotalPages { get; set; }

    [JsonPropertyName("message")]
    public string Message { get; set; } = string.Empty;

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

public class ErrorResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; } = false;

    [JsonPropertyName("error")]
    public string Error { get; set; } = string.Empty;
}

public class JobStatusResponse
{
    [JsonPropertyName("jobId")]
    public int JobId { get; set; }

    [JsonPropertyName("jobUuid")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? JobUuid { get; set; }

    [JsonPropertyName("printer")]
    public string Printer { get; set; } = string.Empty;

    [JsonPropertyName("documentName")]
    public string DocumentName { get; set; } = string.Empty;

    [JsonPropertyName("status")]
    public string Status { get; set; } = "Unknown";

    [JsonPropertyName("priority")]
    public string Priority { get; set; } = "Normal";

    [JsonPropertyName("inSpooler")]
    public bool InSpooler { get; set; }

    [JsonPropertyName("isTerminal")]
    public bool IsTerminal { get; set; }

    [JsonPropertyName("hasError")]
    public bool HasError { get; set; }

    [JsonPropertyName("confirmedPrinted")]
    public bool ConfirmedPrinted { get; set; }

    [JsonPropertyName("outcomeUncertain")]
    public bool OutcomeUncertain { get; set; }

    [JsonPropertyName("pagesPrinted")]
    public int PagesPrinted { get; set; }

    [JsonPropertyName("totalPages")]
    public int TotalPages { get; set; }

    [JsonPropertyName("progressPercent")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? ProgressPercent { get; set; }

    [JsonPropertyName("retryCount")]
    public int RetryCount { get; set; }

    [JsonPropertyName("maxRetries")]
    public int MaxRetries { get; set; }

    [JsonPropertyName("scheduledAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? ScheduledAt { get; set; }

    [JsonPropertyName("nextRetryAt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? NextRetryAt { get; set; }

    [JsonPropertyName("canPause")]
    public bool CanPause { get; set; }

    [JsonPropertyName("canResume")]
    public bool CanResume { get; set; }

    [JsonPropertyName("canCancel")]
    public bool CanCancel { get; set; }

    [JsonPropertyName("message")]
    public string Message { get; set; } = string.Empty;

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

public class JobControlResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("jobId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? JobId { get; set; }

    [JsonPropertyName("jobUuid")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? JobUuid { get; set; }

    [JsonPropertyName("status")]
    public string Status { get; set; } = string.Empty;

    [JsonPropertyName("canPause")]
    public bool CanPause { get; set; }

    [JsonPropertyName("canResume")]
    public bool CanResume { get; set; }

    [JsonPropertyName("canCancel")]
    public bool CanCancel { get; set; }

    [JsonPropertyName("message")]
    public string Message { get; set; } = string.Empty;

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

public class JobsListResponse
{
    [JsonPropertyName("jobs")]
    public List<PrintJobRecord> Jobs { get; set; } = [];
}
