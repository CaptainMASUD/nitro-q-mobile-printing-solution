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

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("isBlocked")]
    public bool IsBlocked { get; set; }

    [JsonPropertyName("fileAccessAuthorizedAtUtc")]
    public DateTime? FileAccessAuthorizedAtUtc { get; set; }

    [JsonPropertyName("fileAccessExpiresAtUtc")]
    public DateTime? FileAccessExpiresAtUtc { get; set; }

    [JsonPropertyName("allowedFolderIds")]
    public List<string> AllowedFolderIds { get; set; } = [];

    [JsonPropertyName("securitySchemaVersion")]
    public int SecuritySchemaVersion { get; set; } = 0;

    [JsonPropertyName("filePinSalt")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FilePinSalt { get; set; }

    [JsonPropertyName("filePinHash")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FilePinHash { get; set; }

    [JsonPropertyName("fileBiometricKeyHash")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FileBiometricKeyHash { get; set; }

    [JsonPropertyName("failedFilePinAttempts")]
    public int FailedFilePinAttempts { get; set; }

    [JsonPropertyName("filePinLockedUntilUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FilePinLockedUntilUtc { get; set; }

    [JsonIgnore]
    public bool HasFileAccessPin =>
        !string.IsNullOrEmpty(FilePinSalt) && !string.IsNullOrEmpty(FilePinHash);

    [JsonIgnore]
    public bool HasFileAccess =>
        !IsBlocked &&
        PermissionLevel != DevicePermissionLevel.PrintOnly &&
        (!FileAccessExpiresAtUtc.HasValue || FileAccessExpiresAtUtc.Value > DateTime.UtcNow);

    public bool IsFileAccessActiveAt(DateTime utcNow) =>
        !IsBlocked &&
        PermissionLevel != DevicePermissionLevel.PrintOnly &&
        (!FileAccessExpiresAtUtc.HasValue || FileAccessExpiresAtUtc.Value > utcNow);
}

public class PairedDeviceSummary
{
    [JsonPropertyName("deviceId")]
    public string DeviceId { get; set; } = string.Empty;

    [JsonPropertyName("deviceName")]
    public string DeviceName { get; set; } = string.Empty;

    [JsonPropertyName("pairedAt")]
    public DateTime PairedAt { get; set; }

    [JsonPropertyName("lastUsedAt")]
    public DateTime LastUsedAt { get; set; }

    [JsonPropertyName("remoteIp")]
    public string RemoteIp { get; set; } = string.Empty;

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("isBlocked")]
    public bool IsBlocked { get; set; }

    [JsonPropertyName("fileAccessAuthorizedAtUtc")]
    public DateTime? FileAccessAuthorizedAtUtc { get; set; }

    [JsonPropertyName("fileAccessExpiresAtUtc")]
    public DateTime? FileAccessExpiresAtUtc { get; set; }

    [JsonPropertyName("allowedFolderIds")]
    public List<string> AllowedFolderIds { get; set; } = [];

    [JsonPropertyName("hasActiveFileAccess")]
    public bool HasActiveFileAccess { get; set; }

    [JsonPropertyName("hasActiveFileSession")]
    public bool HasActiveFileSession { get; set; }

    [JsonPropertyName("hasFileAccessPin")]
    public bool HasFileAccessPin { get; set; }
}
