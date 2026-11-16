using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class HostConnectionInfo
{
    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = Environment.MachineName;

    [JsonPropertyName("osVersion")]
    public string OsVersion { get; set; } = Environment.OSVersion.VersionString;

    [JsonPropertyName("httpsPort")]
    public int HttpsPort { get; set; } = 9123;

    [JsonPropertyName("discoveryPort")]
    public int DiscoveryPort { get; set; } = 9124;

    [JsonPropertyName("certificateSha256")]
    public string CertificateSha256 { get; set; } = string.Empty;

    [JsonPropertyName("ipAddresses")]
    public List<string> IpAddresses { get; set; } = [];

    [JsonPropertyName("serviceStatus")]
    public string ServiceStatus { get; set; } = "Unknown"; // Running, Stopped, Paused, NotInstalled

    [JsonPropertyName("isAgentResponding")]
    public bool IsAgentResponding { get; set; }

    [JsonPropertyName("activePairingCode")]
    public string ActivePairingCode { get; set; } = string.Empty;

    [JsonPropertyName("pairedDevicesCount")]
    public int PairedDevicesCount { get; set; }

    [JsonPropertyName("printersCount")]
    public int PrintersCount { get; set; }
}
