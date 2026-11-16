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
