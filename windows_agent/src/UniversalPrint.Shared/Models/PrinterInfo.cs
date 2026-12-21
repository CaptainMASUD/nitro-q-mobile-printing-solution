using System.Text.Json.Serialization;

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
}
