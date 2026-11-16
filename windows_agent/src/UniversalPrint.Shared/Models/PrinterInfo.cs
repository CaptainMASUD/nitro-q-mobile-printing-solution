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
}
