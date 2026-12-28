using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class SharedFolderInfo
{
    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("path")]
    public string Path { get; set; } = string.Empty;

    [JsonPropertyName("description")]
    public string Description { get; set; } = string.Empty;

    [JsonPropertyName("isSpecial")]
    public bool IsSpecial { get; set; } // e.g., C$, ADMIN$, IPC$

    [JsonPropertyName("type")]
    public string Type { get; set; } = "Disk Drive";

    [JsonPropertyName("exists")]
    public bool Exists { get; set; } = true;

    [JsonPropertyName("accessSummary")]
    public string AccessSummary { get; set; } = string.Empty;

    [JsonPropertyName("exposesEveryone")]
    public bool ExposesEveryone { get; set; }

    [JsonPropertyName("isSensitiveBlocked")]
    public bool IsSensitiveBlocked { get; set; }

    [JsonPropertyName("securityNote")]
    public string? SecurityNote { get; set; }
}
