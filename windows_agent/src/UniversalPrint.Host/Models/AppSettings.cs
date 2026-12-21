using System.Text.Json.Serialization;

namespace UniversalPrint.Host.Models;

public class AppSettings
{
    [JsonPropertyName("startWithWindows")]
    public bool StartWithWindows { get; set; } = false;

    [JsonPropertyName("minimizeToTrayOnClose")]
    public bool MinimizeToTrayOnClose { get; set; } = true;

    [JsonPropertyName("startMinimized")]
    public bool StartMinimized { get; set; } = false;

    [JsonPropertyName("agentPort")]
    public int AgentPort { get; set; } = 9123;

    [JsonPropertyName("discoveryPort")]
    public int DiscoveryPort { get; set; } = 9124;

    [JsonPropertyName("dataDirectory")]
    public string DataDirectory { get; set; } = @"C:\ProgramData\UniversalPrintAgent";

    [JsonPropertyName("darkMode")]
    public bool DarkMode { get; set; } = false;

    [JsonPropertyName("updateManifestUrl")]
    public string UpdateManifestUrl { get; set; } = string.Empty;
}
