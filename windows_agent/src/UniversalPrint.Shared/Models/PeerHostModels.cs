using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class DiscoveredNitroQHost
{
    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = string.Empty;

    [JsonPropertyName("osVersion")]
    public string OsVersion { get; set; } = string.Empty;

    [JsonPropertyName("primaryIp")]
    public string PrimaryIp { get; set; } = string.Empty;

    [JsonPropertyName("ipAddresses")]
    public List<string> IpAddresses { get; set; } = [];

    [JsonPropertyName("port")]
    public int Port { get; set; } = 9123;

    [JsonPropertyName("certificateSha256")]
    public string CertificateSha256 { get; set; } = string.Empty;

    [JsonPropertyName("alreadyConnected")]
    public bool AlreadyConnected { get; set; }
}

public class PeerHostSummary
{
    [JsonPropertyName("hostId")]
    public string HostId { get; set; } = string.Empty;

    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = string.Empty;

    [JsonPropertyName("hostIp")]
    public string HostIp { get; set; } = string.Empty;

    [JsonPropertyName("allIps")]
    public List<string> AllIps { get; set; } = [];

    [JsonPropertyName("port")]
    public int Port { get; set; } = 9123;

    [JsonPropertyName("certificateSha256")]
    public string CertificateSha256 { get; set; } = string.Empty;

    [JsonPropertyName("isOnline")]
    public bool IsOnline { get; set; }

    [JsonPropertyName("printerCount")]
    public int PrinterCount { get; set; }

    [JsonPropertyName("connectedAtUtc")]
    public DateTime ConnectedAtUtc { get; set; }

    [JsonPropertyName("lastSyncedAtUtc")]
    public DateTime? LastSyncedAtUtc { get; set; }

    [JsonPropertyName("lastError")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? LastError { get; set; }

    [JsonPropertyName("printers")]
    public List<PrinterInfo> Printers { get; set; } = [];
}

public class StoredPeerHostRecord
{
    [JsonPropertyName("hostId")]
    public string HostId { get; set; } = string.Empty;

    [JsonPropertyName("machineName")]
    public string MachineName { get; set; } = string.Empty;

    [JsonPropertyName("hostIp")]
    public string HostIp { get; set; } = string.Empty;

    [JsonPropertyName("allIps")]
    public List<string> AllIps { get; set; } = [];

    [JsonPropertyName("port")]
    public int Port { get; set; } = 9123;

    [JsonPropertyName("certificateSha256")]
    public string CertificateSha256 { get; set; } = string.Empty;

    [JsonPropertyName("encryptedAuthToken")]
    public string EncryptedAuthToken { get; set; } = string.Empty;

    [JsonPropertyName("localDeviceId")]
    public string LocalDeviceId { get; set; } = string.Empty;

    [JsonPropertyName("connectedAtUtc")]
    public DateTime ConnectedAtUtc { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("lastSyncedAtUtc")]
    public DateTime? LastSyncedAtUtc { get; set; }

    [JsonPropertyName("isOnline")]
    public bool IsOnline { get; set; } = true;

    [JsonPropertyName("lastError")]
    public string? LastError { get; set; }

    [JsonPropertyName("cachedPrinters")]
    public List<PrinterInfo> CachedPrinters { get; set; } = [];
}

public static class PeerHostLinkParser
{
    public static string NormalizeFingerprint(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return string.Empty;
        var clean = new string(raw.Where(Uri.IsHexDigit).ToArray()).ToUpperInvariant();
        return clean;
    }

    public static string NormalizePin(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return string.Empty;
        return new string(raw.Where(char.IsDigit).ToArray());
    }

    public static bool TryParsePairingLink(
        string? rawInput,
        out string host,
        out int port,
        out string code,
        out string certSha256)
    {
        host = string.Empty;
        port = 9123;
        code = string.Empty;
        certSha256 = string.Empty;

        if (string.IsNullOrWhiteSpace(rawInput)) return false;
        var trimmed = rawInput.Trim();
        if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri)) return false;
        if (!string.Equals(uri.Scheme, "universalprint", StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(uri.Scheme, "nitroq", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        var query = uri.Query.TrimStart('?');
        foreach (var part in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var idx = part.IndexOf('=');
            if (idx <= 0) continue;
            var key = Uri.UnescapeDataString(part[..idx]).Trim().ToLowerInvariant();
            var val = Uri.UnescapeDataString(part[(idx + 1)..]).Trim();

            switch (key)
            {
                case "host":
                case "ip":
                    host = val;
                    break;
                case "port":
                    if (int.TryParse(val, out var parsedPort) && parsedPort is > 0 and <= 65535)
                        port = parsedPort;
                    break;
                case "code":
                case "pin":
                    code = NormalizePin(val);
                    break;
                case "cert":
                case "fingerprint":
                    certSha256 = val;
                    break;
            }
        }

        return !string.IsNullOrWhiteSpace(host) && code.Length == 8;
    }
}
