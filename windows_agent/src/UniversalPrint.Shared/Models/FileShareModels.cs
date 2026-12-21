using System.Text.Json.Serialization;

namespace UniversalPrint.Shared.Models;

public class AgentShareEntry
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = string.Empty;

    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("description")]
    public string Description { get; set; } = string.Empty;

    [JsonPropertyName("path")]
    public string Path { get; set; } = string.Empty;

    [JsonPropertyName("accessMode")]
    public FolderAccessMode AccessMode { get; set; } = FolderAccessMode.ReadOnly;

    [JsonPropertyName("canWrite")]
    public bool CanWrite { get; set; }
}

public class AgentFileEntry
{
    [JsonPropertyName("name")]
    public string Name { get; set; } = string.Empty;

    [JsonPropertyName("relativePath")]
    public string RelativePath { get; set; } = string.Empty;

    [JsonPropertyName("isDirectory")]
    public bool IsDirectory { get; set; }

    [JsonPropertyName("sizeBytes")]
    public long SizeBytes { get; set; }

    [JsonPropertyName("lastModifiedUtc")]
    public DateTime LastModifiedUtc { get; set; }

    [JsonPropertyName("extension")]
    public string Extension { get; set; } = string.Empty;
}

public class AgentFileListResponse
{
    [JsonPropertyName("share")]
    public string Share { get; set; } = string.Empty;

    [JsonPropertyName("currentPath")]
    public string CurrentPath { get; set; } = string.Empty;

    [JsonPropertyName("canWrite")]
    public bool CanWrite { get; set; }

    [JsonPropertyName("entries")]
    public List<AgentFileEntry> Entries { get; set; } = [];
}

public class FileSharesResponse
{
    [JsonPropertyName("shares")]
    public List<AgentShareEntry> Shares { get; set; } = [];
}

public class FilePairRedeemResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }

    [JsonPropertyName("code")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Code { get; set; }

    [JsonPropertyName("deviceId")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? DeviceId { get; set; }

    [JsonPropertyName("authToken")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? AuthToken { get; set; }

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; }

    [JsonPropertyName("fileSessionToken")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FileSessionToken { get; set; }

    [JsonPropertyName("fileSessionExpiresAtUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FileSessionExpiresAtUtc { get; set; }

    [JsonPropertyName("fileAccessExpiresAtUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FileAccessExpiresAtUtc { get; set; }

    [JsonPropertyName("sessionTimeoutMinutes")]
    public int SessionTimeoutMinutes { get; set; } = 15;

    [JsonPropertyName("hasFilePinConfigured")]
    public bool HasFilePinConfigured { get; set; }

    [JsonPropertyName("authorizedShares")]
    public List<AgentShareEntry> AuthorizedShares { get; set; } = [];

    [JsonPropertyName("message")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Message { get; set; }
}

public class FileSessionResponse
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("code")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Code { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }

    [JsonPropertyName("hasFilePinConfigured")]
    public bool HasFilePinConfigured { get; set; }

    [JsonPropertyName("fileSessionToken")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FileSessionToken { get; set; }

    [JsonPropertyName("fileSessionExpiresAtUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FileSessionExpiresAtUtc { get; set; }

    [JsonPropertyName("permissionLevel")]
    public DevicePermissionLevel PermissionLevel { get; set; } = DevicePermissionLevel.PrintOnly;

    [JsonPropertyName("fileSharingEnabled")]
    public bool FileSharingEnabled { get; set; }

    [JsonPropertyName("fileAccessExpiresAtUtc")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? FileAccessExpiresAtUtc { get; set; }

    [JsonPropertyName("sessionTimeoutMinutes")]
    public int SessionTimeoutMinutes { get; set; } = 15;
}
