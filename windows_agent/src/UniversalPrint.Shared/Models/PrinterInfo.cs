using System.Net;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace UniversalPrint.Shared.Models;

public class PrinterInfo
{
    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("shareName")]
    public string ShareName { get; set; } = string.Empty;

    [JsonPropertyName("driverName")]
    public string DriverName { get; set; } = string.Empty;

    [JsonPropertyName("portName")]
    public string PortName { get; set; } = string.Empty;

    [JsonPropertyName("isDefault")]
    public bool IsDefault { get; set; }

    [JsonPropertyName("isShared")]
    public bool IsShared { get; set; }

    [JsonPropertyName("status")]
    public string Status { get; set; } = "Normal";

    [JsonPropertyName("isOnline")]
    public bool IsOnline { get; set; } = true;

    [JsonPropertyName("printerType")]
    public string PrinterType { get; set; } = "Local"; // Local, Network, USB, Virtual

    [JsonPropertyName("activeJobs")]
    public int ActiveJobs { get; set; }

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

    [JsonPropertyName("isRemoteHostPrinter")]
    public bool IsRemoteHostPrinter { get; set; }

    [JsonPropertyName("remoteHostId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? RemoteHostId { get; set; }

    [JsonPropertyName("remoteHostName")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? RemoteHostName { get; set; }

    [JsonPropertyName("remoteHostIp")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? RemoteHostIp { get; set; }

    [JsonPropertyName("remotePrinterName")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? RemotePrinterName { get; set; }
}

public class DiscoveredPrinterCandidate
{
    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("kind")]
    public string Kind { get; set; } = "ipp"; // nitroq, ipp, raw, smb, usb

    [JsonPropertyName("host")]
    public string Host { get; set; } = string.Empty;

    [JsonPropertyName("port")]
    public int Port { get; set; }

    [JsonPropertyName("uncPath")]
    public string UncPath { get; set; } = string.Empty;

    [JsonPropertyName("detail")]
    public string Detail { get; set; } = string.Empty;

    [JsonPropertyName("suggestedDriver")]
    public string SuggestedDriver { get; set; } = "Microsoft IPP Class Driver";

    [JsonPropertyName("certificateSha256")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? CertificateSha256 { get; set; }

    [JsonPropertyName("allIps")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public List<string>? AllIps { get; set; }
}

public static partial class PrinterValidation
{
    [GeneratedRegex(@"^[a-zA-Z0-9][a-zA-Z0-9.\-]{0,126}[a-zA-Z0-9]?$", RegexOptions.Compiled)]
    private static partial Regex HostnameRegex();

    [GeneratedRegex(@"^\\\\[a-zA-Z0-9._\-]{1,64}\\[^\\/:*?""<>|\r\n;`&|$]{1,128}$", RegexOptions.Compiled)]
    private static partial Regex UncPrinterRegex();

    public static bool IsValidHostOrIp(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return false;
        var clean = raw.Trim();
        if (IPAddress.TryParse(clean, out _)) return true;
        return HostnameRegex().IsMatch(clean) && !clean.Contains("..");
    }

    public static bool IsValidUncPrinterPath(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return false;
        var clean = raw.Trim();
        return UncPrinterRegex().IsMatch(clean);
    }

    public static string SanitizeDisplayName(string? raw, string fallback = "Network Printer")
    {
        if (string.IsNullOrWhiteSpace(raw)) return fallback;
        var sb = new System.Text.StringBuilder(raw.Length);
        foreach (var ch in raw.Trim())
        {
            if (char.IsControl(ch)) continue;
            if (ch is '\'' or '"' or ';' or '&' or '|' or '`' or '$' or '<' or '>') continue;
            sb.Append(ch);
            if (sb.Length >= 120) break;
        }
        var result = sb.ToString().Trim();
        return string.IsNullOrWhiteSpace(result) ? fallback : result;
    }
}
