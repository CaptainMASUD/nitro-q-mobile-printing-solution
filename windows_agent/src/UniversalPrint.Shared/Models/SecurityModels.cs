using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

[JsonConverter(typeof(JsonStringEnumConverter))]
public enum DevicePermissionLevel
{
    PrintOnly = 0,
    FilesRead = 1,
    FilesReadWrite = 2
}

[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FolderAccessMode
{
    ReadOnly = 0,
    ReadWrite = 1
}

public class AuthorizedFolderRule
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..12];

    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("path")]
    public string Path { get; set; } = string.Empty;

    [JsonPropertyName("accessMode")]
    public FolderAccessMode AccessMode { get; set; } = FolderAccessMode.ReadOnly;

    [JsonPropertyName("allowedDeviceIds")]
    public List<string> AllowedDeviceIds { get; set; } = [];

    [JsonPropertyName("createdAtUtc")]
    public DateTime CreatedAtUtc { get; set; } = DateTime.UtcNow;
}

public class SecurityPolicyConfig
{
    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; } = false;

    /// <summary>
    /// Null means unlimited authorized file-sharing devices.
    /// Defaults to 5; file sharing remains disabled until FileSharingEnabled is explicitly turned ON.
    /// </summary>
    [JsonPropertyName("maxFileDevices")]
    public int? MaxFileDevices { get; set; } = 5;

    [JsonPropertyName("defaultFileSessionMinutes")]
    public int DefaultFileSessionMinutes { get; set; } = 15;

    [JsonPropertyName("authorizedFolders")]
    public List<AuthorizedFolderRule> AuthorizedFolders { get; set; } = [];

    [JsonPropertyName("schemaVersion")]
    public int SchemaVersion { get; set; } = 2;
}

public class SecureFileQrTokenRecord
{
    public string TokenId { get; set; } = string.Empty;
    public string Secret { get; set; } = string.Empty;
    public string? TargetDeviceId { get; set; }
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.FilesRead;
    public int? AccessDurationHours { get; set; }
    public DateTime CreatedAtUtc { get; set; } = DateTime.UtcNow;
    public DateTime ExpiresAtUtc { get; set; }
    public bool Redeemed { get; set; }
    public DateTime? RedeemedAtUtc { get; set; }
    public string? RedeemedByDeviceId { get; set; }
}

public class FileSessionGrant
{
    public string SessionToken { get; set; } = string.Empty;
    public string DeviceId { get; set; } = string.Empty;
    public DateTime IssuedAtUtc { get; set; } = DateTime.UtcNow;
    public DateTime LastActivityUtc { get; set; } = DateTime.UtcNow;
    public int TimeoutMinutes { get; set; } = 15;

    public DateTime ExpiresAtUtc => LastActivityUtc.AddMinutes(Math.Clamp(TimeoutMinutes, 1, 1440));
    public bool IsExpired(DateTime utcNow) => utcNow > ExpiresAtUtc;
}

public class SecurityAuditEntry
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..12];

    [JsonPropertyName("timestampUtc")]
    public DateTime TimestampUtc { get; set; } = DateTime.UtcNow;

    [JsonPropertyName("eventType")]
    public string EventType { get; set; } = string.Empty;

    [JsonPropertyName("deviceId")]
    public string DeviceId { get; set; } = string.Empty;

    [JsonPropertyName("deviceName")]
    public string DeviceName { get; set; } = string.Empty;

    [JsonPropertyName("remoteIp")]
    public string RemoteIp { get; set; } = string.Empty;

    [JsonPropertyName("action")]
    public string Action { get; set; } = string.Empty;

    [JsonPropertyName("target")]
    public string Target { get; set; } = string.Empty;

    [JsonPropertyName("outcome")]
    public string Outcome { get; set; } = string.Empty;

    [JsonPropertyName("details")]
    public string Details { get; set; } = string.Empty;
}

public class DeviceLimitSummary
{
    [JsonPropertyName("maxFileDevices")]
    public int? MaxFileDevices { get; set; }

    [JsonPropertyName("authorizedCount")]
    public int AuthorizedCount { get; set; }

    [JsonPropertyName("usedSlots")]
    public int UsedSlots { get; set; }

    [JsonPropertyName("availableSlots")]
    public int? AvailableSlots { get; set; }

    [JsonPropertyName("isUnlimited")]
    public bool IsUnlimited => !MaxFileDevices.HasValue;

    [JsonPropertyName("limitLabel")]
    public string LimitLabel => MaxFileDevices.HasValue ? MaxFileDevices.Value.ToString() : "Unlimited";
}

public class SecurityControlStateDto
{
    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; }

    [JsonPropertyName("defaultFileSessionMinutes")]
    public int DefaultFileSessionMinutes { get; set; } = 15;

    [JsonPropertyName("deviceLimit")]
    public DeviceLimitSummary DeviceLimit { get; set; } = new();

    [JsonPropertyName("authorizedFolders")]
    public List<AuthorizedFolderRule> AuthorizedFolders { get; set; } = [];

    [JsonPropertyName("devices")]
    public List<PairedDeviceSummary> Devices { get; set; } = [];

    [JsonPropertyName("auditLogs")]
    public List<SecurityAuditEntry> AuditLogs { get; set; } = [];
}

public class SecureQrIssueResult
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("error")]
    public string? Error { get; set; }

    [JsonPropertyName("tokenId")]
    public string TokenId { get; set; } = string.Empty;

    [JsonPropertyName("secret")]
    public string Secret { get; set; } = string.Empty;

    [JsonPropertyName("targetDeviceId")]
    public string? TargetDeviceId { get; set; }

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.FilesRead;

    [JsonPropertyName("createdAtUtc")]
    public DateTime CreatedAtUtc { get; set; }

    [JsonPropertyName("expiresAtUtc")]
    public DateTime ExpiresAtUtc { get; set; }
}
