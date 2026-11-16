using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class PairedDevice
{
    [JsonPropertyName("deviceId")]
    public string DeviceId { get; set; } = string.Empty;

    [JsonPropertyName("deviceName")]
    public string DeviceName { get; set; } = string.Empty;

    [JsonPropertyName("authToken")]
    public string AuthToken { get; set; } = string.Empty;

    [JsonPropertyName("pairedAt")]
    public DateTime PairedAt { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("lastUsedAt")]
    public DateTime LastUsedAt { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("remoteIp")]
    public string RemoteIp { get; set; } = string.Empty;
}
