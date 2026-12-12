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
}

public class PrintJobResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("verified")]
    public bool Verified { get; set; }

    [JsonPropertyName("status")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Status { get; set; }

    [JsonPropertyName("jobId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? JobId { get; set; }

    [JsonPropertyName("printer")]
    public string Printer { get; set; } = string.Empty;

    [JsonPropertyName("method")]
    public string Method { get; set; } = "SumatraPDF";

    [JsonPropertyName("fileSizeKb")]
    public long FileSizeKb { get; set; }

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

    [JsonPropertyName("printer")]
    public string Printer { get; set; } = string.Empty;

    [JsonPropertyName("documentName")]
    public string DocumentName { get; set; } = string.Empty;

    [JsonPropertyName("status")]
    public string Status { get; set; } = "Unknown";

    [JsonPropertyName("inSpooler")]
    public bool InSpooler { get; set; }

    [JsonPropertyName("isTerminal")]
    public bool IsTerminal { get; set; }

    [JsonPropertyName("hasError")]
    public bool HasError { get; set; }

    [JsonPropertyName("pagesPrinted")]
    public int PagesPrinted { get; set; }

    [JsonPropertyName("totalPages")]
    public int TotalPages { get; set; }

    [JsonPropertyName("message")]
    public string Message { get; set; } = string.Empty;
}
