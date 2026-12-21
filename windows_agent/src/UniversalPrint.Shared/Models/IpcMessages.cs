using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public static class IpcActions
{
    public const string GetStatus = "status";
    public const string GetPrinters = "get_printers";
    public const string GetDevices = "get_devices";
    public const string GetJobs = "get_jobs";
    public const string RotatePairingCode = "rotate_pairing_code";
    public const string RevokeDevice = "revoke_device";
    public const string ClearJobs = "clear_jobs";
    public const string PauseJob = "pause_job";
    public const string ResumeJob = "resume_job";
    public const string CancelJob = "cancel_job";
    public const string GetSecurityState = "get_security_state";
    public const string SetFileSharingEnabled = "set_file_sharing_enabled";
    public const string SetFileDeviceLimit = "set_file_device_limit";
    public const string SetSessionTimeout = "set_session_timeout";
    public const string GenerateSecureFileQr = "generate_secure_file_qr";
    public const string SetDevicePermission = "set_device_permission";
    public const string SetDeviceBlocked = "set_device_blocked";
    public const string RevokeFileAccess = "revoke_file_access";
    public const string SaveAuthorizedFolder = "save_authorized_folder";
    public const string RemoveAuthorizedFolder = "remove_authorized_folder";
    public const string GetAuditLogs = "get_audit_logs";
    public const string ClearAuditLogs = "clear_audit_logs";
    public const string SubmitPrintJob = "submit_print_job";
}

public sealed class IpcPrintSubmission
{
    [JsonPropertyName("printerName")]
    public string PrinterName { get; set; } = string.Empty;

    [JsonPropertyName("documentName")]
    public string DocumentName { get; set; } = "Desktop Document.pdf";

    [JsonPropertyName("clientName")]
    public string ClientName { get; set; } = "Windows Desktop";

    [JsonPropertyName("pdfBase64")]
    public string PdfBase64 { get; set; } = string.Empty;

    [JsonPropertyName("copies")]
    public int Copies { get; set; } = 1;

    [JsonPropertyName("orientation")]
    public string? Orientation { get; set; } = "portrait";

    [JsonPropertyName("paperSize")]
    public string? PaperSize { get; set; } = "A4";

    [JsonPropertyName("pageRange")]
    public string? PageRange { get; set; }

    [JsonPropertyName("fitToPage")]
    public bool FitToPage { get; set; } = true;

    [JsonPropertyName("priority")]
    public string? Priority { get; set; } = "Normal";

    [JsonPropertyName("scheduledAtUtc")]
    public DateTime? ScheduledAtUtc { get; set; }

    [JsonPropertyName("waitForDispatch")]
    public bool WaitForDispatch { get; set; } = true;
}

public class IpcRequest
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");

    [JsonPropertyName("action")]
    public string Action { get; set; } = string.Empty;

    [JsonPropertyName("parameter")]
    public string? Parameter { get; set; }
}

public class IpcResponse
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = string.Empty;

    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("error")]
    public string? Error { get; set; }

    [JsonPropertyName("message")]
    public string? Message { get; set; }

    [JsonPropertyName("dataJson")]
    public string? DataJson { get; set; }

    public static IpcResponse Ok(string id, string? dataJson = null, string? message = null) =>
        new() { Id = id, Success = true, DataJson = dataJson, Message = message };

    public static IpcResponse Fail(string id, string error, string message) =>
        new() { Id = id, Success = false, Error = error, Message = message };
}
