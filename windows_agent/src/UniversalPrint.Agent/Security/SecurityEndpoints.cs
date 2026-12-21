using System.Text.Json;
using Microsoft.AspNetCore.Http;
using UniversalPrint.Agent.Files;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Security;

public static class SecurityEndpoints
{
    public static void MapSecurityAndFileEndpoints(
        this WebApplication app,
        Func<HttpContext, ITokenVault, PairedDevice?> tryGetTokenDevice,
        Func<HttpContext, ITokenVault, bool> authenticateAdmin)
    {
        PairedDevice? AuthenticateMobile(
            HttpContext ctx,
            ITokenVault vault,
            ISecurityPolicyService policy,
            out IResult? failureResult)
        {
            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            var device = tryGetTokenDevice(ctx, vault);
            if (device == null)
            {
                policy.RecordAudit(
                    "AuthFailed", "unknown", "Unauthenticated Client", remoteIp,
                    ctx.Request.Path, ctx.Request.Path, "Denied",
                    "Missing or invalid device auth token.");
                failureResult = Results.Json(
                    new { error = "Unauthorized: invalid or missing device auth token", code = "UNAUTHORIZED" },
                    statusCode: StatusCodes.Status401Unauthorized);
                return null;
            }

            if (device.IsBlocked)
            {
                policy.RecordAudit(
                    "BlockedDeviceAccess", device.DeviceId, device.DeviceName, remoteIp,
                    ctx.Request.Path, ctx.Request.Path, "Denied",
                    "Blocked device attempted request.");
                failureResult = Results.Json(
                    new { error = "Forbidden: this device has been blocked by the administrator.", code = "DEVICE_BLOCKED" },
                    statusCode: StatusCodes.Status403Forbidden);
                return null;
            }

            var claimedDeviceId = ctx.Request.Headers["X-Device-Id"].ToString().Trim();
            if (!string.IsNullOrWhiteSpace(claimedDeviceId) &&
                !string.Equals(claimedDeviceId, device.DeviceId, StringComparison.OrdinalIgnoreCase))
            {
                policy.RecordAudit(
                    "DeviceIdentitySpoof", device.DeviceId, device.DeviceName, remoteIp,
                    ctx.Request.Path, claimedDeviceId, "Denied",
                    "Claimed X-Device-Id header does not match authenticated token identity.");
                failureResult = Results.Json(
                    new { error = "Forbidden: device identity mismatch.", code = "DEVICE_MISMATCH" },
                    statusCode: StatusCodes.Status403Forbidden);
                return null;
            }

            failureResult = null;
            return device;
        }

        // POST /files/pair - Atomic single-use 60s device-bound Secure File Access QR redemption
        app.MapPost("/files/pair", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            var device = AuthenticateMobile(ctx, vault, policy, out var fail);
            if (fail != null || device == null)
            {
                if (tryGetTokenDevice(ctx, vault) == null)
                {
                    return Results.Json(
                        new FilePairRedeemResponse
                        {
                            Success = false,
                            Code = "PAIR_FIRST_REQUIRED",
                            FileSharingEnabled = policy.IsFileSharingEnabled,
                            Error = "Device must already be paired with this Windows PC using Standard Printer QR or PIN before activating Secure File Access."
                        },
                        statusCode: StatusCodes.Status401Unauthorized);
                }
                return fail!;
            }

            var qrSecret = ctx.Request.Headers["X-Secure-Qr-Token"].ToString();
            if (string.IsNullOrWhiteSpace(qrSecret))
            {
                qrSecret = ctx.Request.Query["token"].ToString();
            }

            var deviceName = ctx.Request.Headers["X-Device-Name"].ToString();
            if (string.IsNullOrWhiteSpace(deviceName))
            {
                deviceName = device.DeviceName;
            }
            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";

            var result = policy.RedeemSecureFileQr(
                qrSecret,
                device.DeviceId,
                deviceName,
                remoteIp,
                device.AuthToken);

            if (result.Success)
            {
                return Results.Ok(result);
            }

            var status = result.Code switch
            {
                "QR_INVALID" or "QR_MISSING" or "UNAUTHORIZED" or "PAIR_FIRST_REQUIRED" => StatusCodes.Status401Unauthorized,
                "QR_ALREADY_USED" => StatusCodes.Status409Conflict,
                _ => StatusCodes.Status403Forbidden
            };
            return Results.Json(result, statusCode: status);
        });

        // POST /files/pin/setup - Registers salted PBKDF2 File Access PIN and optional biometric key on Agent
        app.MapPost("/files/pin/setup", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            var device = AuthenticateMobile(ctx, vault, policy, out var fail);
            if (fail != null || device == null) return fail!;

            JsonElement payload;
            try
            {
                payload = await JsonSerializer.DeserializeAsync<JsonElement>(ctx.Request.Body);
            }
            catch
            {
                return Results.BadRequest(new { success = false, code = "INVALID_BODY", error = "Invalid JSON payload." });
            }

            var newPin = payload.TryGetProperty("filePin", out var pEl) && pEl.ValueKind == JsonValueKind.String
                ? pEl.GetString() ?? string.Empty
                : string.Empty;
            var currentPin = payload.TryGetProperty("currentPin", out var cEl) && cEl.ValueKind == JsonValueKind.String
                ? cEl.GetString()
                : null;
            var biometricKey = payload.TryGetProperty("biometricKey", out var bEl) && bEl.ValueKind == JsonValueKind.String
                ? bEl.GetString()
                : null;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            var claimedDeviceId = ctx.Request.Headers["X-Device-Id"].ToString();
            var sessionToken = ctx.Request.Headers["X-File-Session-Token"].ToString();

            var (ok, statusCode, code, error) = policy.ConfigureFilePinAndBiometrics(
                device,
                claimedDeviceId,
                sessionToken,
                currentPin,
                newPin,
                biometricKey,
                remoteIp);

            return ok
                ? Results.Ok(new { success = true, hasFilePinConfigured = true })
                : Results.Json(new { success = false, code, error }, statusCode: statusCode);
        });

        // POST /files/session/unlock
        app.MapPost("/files/session/unlock", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            var device = AuthenticateMobile(ctx, vault, policy, out var fail);
            if (fail != null || device == null) return fail!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            var claimedDeviceId = ctx.Request.Headers["X-Device-Id"].ToString();
            var filePin = ctx.Request.Headers["X-File-Pin"].ToString();
            var bioKey = ctx.Request.Headers["X-File-Bio-Key"].ToString();

            var res = policy.UnlockFileSession(device, claimedDeviceId, remoteIp, filePin, bioKey);
            return res.Success
                ? Results.Ok(res)
                : Results.Json(res, statusCode: StatusCodes.Status403Forbidden);
        });

        // POST /files/session/lock
        app.MapPost("/files/session/lock", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            var device = AuthenticateMobile(ctx, vault, policy, out var fail);
            if (fail != null || device == null) return fail!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            policy.LockFileSession(device, remoteIp);
            return Results.Ok(new { success = true, locked = true });
        });

        FileAuthEvaluation? AuthorizeFileEndpoint(
            HttpContext ctx,
            ITokenVault vault,
            ISecurityPolicyService policy,
            string action,
            string target,
            bool requireWrite,
            out PairedDevice? device,
            out IResult? errorResult)
        {
            device = AuthenticateMobile(ctx, vault, policy, out errorResult);
            if (errorResult != null || device == null)
            {
                return null;
            }

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            var claimedDeviceId = ctx.Request.Headers["X-Device-Id"].ToString();
            var sessionToken = ctx.Request.Headers["X-File-Session-Token"].ToString();

            var eval = policy.EvaluateFileRequest(
                device,
                claimedDeviceId,
                sessionToken,
                remoteIp,
                action,
                target,
                requireWrite);

            if (!eval.Allowed)
            {
                errorResult = Results.Json(
                    new { error = eval.ErrorMessage, code = eval.ErrorCode },
                    statusCode: eval.StatusCode);
                return eval;
            }

            errorResult = null;
            return eval;
        }

        // GET /files/shares
        app.MapGet("/files/shares", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            AuthorizeFileEndpoint(ctx, vault, policy, "ListAuthorizedShares", "/", false, out var device, out var err);
            if (err != null || device == null) return err!;

            var shares = files.GetAuthorizedShares(device.DeviceId);
            policy.RecordAudit(
                "FolderAccess", device.DeviceId, device.DeviceName,
                ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
                "ListAuthorizedShares", $"Count={shares.Count}", "Allowed",
                $"Listed {shares.Count} authorized folder(s).");
            return Results.Ok(new FileSharesResponse { Shares = shares });
        });

        // GET /files/list
        app.MapGet("/files/list", (HttpContext ctx, string? share, string? path, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "ListFolder", $"{cleanShare}/{cleanPath}", false, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                var listing = files.ListEntries(device.DeviceId, cleanShare, cleanPath);
                policy.RecordAudit(
                    "FolderAccess", device.DeviceId, device.DeviceName, remoteIp,
                    "ListFolder", $"{cleanShare}/{cleanPath}", "Allowed",
                    $"Listed {listing.Entries.Count} entry/entries.");
                return Results.Ok(listing);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedFolderAccess", device.DeviceId, device.DeviceName, remoteIp,
                    "ListFolder", $"{cleanShare}/{cleanPath}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_FOLDER" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (Exception ex) when (ex is ArgumentException or DirectoryNotFoundException)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // GET /files/download
        app.MapGet("/files/download", (HttpContext ctx, string? share, string? path, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "DownloadFile", $"{cleanShare}/{cleanPath}", false, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                var (stream, fileName, contentType) = files.OpenReadFile(device.DeviceId, cleanShare, cleanPath);
                policy.RecordAudit(
                    "FileDownload", device.DeviceId, device.DeviceName, remoteIp,
                    "DownloadFile", $"{cleanShare}/{cleanPath}", "Allowed",
                    $"Served file '{fileName}' for download.");
                return Results.File(stream, contentType, fileDownloadName: fileName, enableRangeProcessing: true);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedFileAccess", device.DeviceId, device.DeviceName, remoteIp,
                    "DownloadFile", $"{cleanShare}/{cleanPath}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_FOLDER" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (FileNotFoundException ex)
            {
                return Results.NotFound(new { error = ex.Message });
            }
            catch (ArgumentException ex)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // POST /files/upload
        app.MapPost("/files/upload", async (HttpContext ctx, string? share, string? path, string? fileName, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            var cleanName = fileName ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "UploadFile", $"{cleanShare}/{cleanPath}/{cleanName}", true, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                const long maxUploadBytes = 100L * 1024 * 1024;
                var entry = await files.SaveUploadedFileAsync(
                    device.DeviceId,
                    cleanShare,
                    cleanPath,
                    cleanName,
                    ctx.Request.Body,
                    maxUploadBytes,
                    ctx.RequestAborted);
                policy.RecordAudit(
                    "FileUpload", device.DeviceId, device.DeviceName, remoteIp,
                    "UploadFile", $"{cleanShare}/{entry.RelativePath}", "Allowed",
                    $"Uploaded '{entry.Name}' ({entry.SizeBytes} bytes).");
                return Results.Ok(entry);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedUpload", device.DeviceId, device.DeviceName, remoteIp,
                    "UploadFile", $"{cleanShare}/{cleanPath}/{cleanName}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_WRITE" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (Exception ex) when (ex is ArgumentException or DirectoryNotFoundException or InvalidOperationException)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // POST /files/mkdir
        app.MapPost("/files/mkdir", (HttpContext ctx, string? share, string? path, string? name, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            var cleanName = name ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "CreateFolder", $"{cleanShare}/{cleanPath}/{cleanName}", true, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                var created = files.CreateDirectory(device.DeviceId, cleanShare, cleanPath, cleanName);
                policy.RecordAudit(
                    "FolderCreated", device.DeviceId, device.DeviceName, remoteIp,
                    "CreateFolder", $"{cleanShare}/{created.RelativePath}", "Allowed",
                    $"Created folder '{created.Name}'.");
                return Results.Ok(created);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedMkdir", device.DeviceId, device.DeviceName, remoteIp,
                    "CreateFolder", $"{cleanShare}/{cleanPath}/{cleanName}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_WRITE" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (ArgumentException ex)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // POST /files/print - Enforces full file authorization & audits shared file printing directly
        app.MapPost("/files/print", async (
            HttpContext ctx,
            string? share,
            string? path,
            string? printer,
            int? copies,
            string? orientation,
            string? paperSize,
            bool? fitToPage,
            ITokenVault vault,
            ISecurityPolicyService policy,
            IAgentFileService files,
            IPrintJobQueueService jobQueue) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "SharedFilePrint", $"{cleanShare}/{cleanPath}", false, out var device, out var err);
            if (err != null || device == null) return err!;

            if (string.IsNullOrWhiteSpace(printer))
            {
                return Results.BadRequest(new { error = "Missing required query parameter: printer." });
            }

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                var (fullPath, fileName) = files.ResolvePrintableFile(device.DeviceId, cleanShare, cleanPath);
                var fi = new FileInfo(fullPath);
                var printOptions = new AgentPrintOptions
                {
                    Copies = Math.Clamp(copies ?? 1, 1, 99),
                    Orientation = orientation,
                    PaperSize = paperSize,
                    FitToPage = fitToPage ?? true
                };

                await using var stream = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                var result = await jobQueue.EnqueueOrPrintAsync(
                    new PrintEnqueueRequest(
                        PrinterName: printer.Trim(),
                        DocumentName: fileName,
                        ClientName: device.DeviceName,
                        PdfStream: stream,
                        ContentLength: fi.Length,
                        Options: printOptions,
                        WaitForDispatch: true),
                    ctx.RequestAborted);

                policy.RecordAudit(
                    "SharedFilePrint",
                    device.DeviceId,
                    device.DeviceName,
                    remoteIp,
                    "PrintSharedFile",
                    $"{cleanShare}/{cleanPath} -> {printer}",
                    result.Success ? "Allowed" : "Failed",
                    result.Success ? $"Submitted Job #{result.JobId}." : (result.Error ?? "Print submission failed."));

                return result.Success ? Results.Ok(result) : Results.BadRequest(result);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedSharedPrint", device.DeviceId, device.DeviceName, remoteIp,
                    "PrintSharedFile", $"{cleanShare}/{cleanPath}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_FOLDER" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (FileNotFoundException ex)
            {
                return Results.NotFound(new { error = ex.Message });
            }
            catch (ArgumentException ex)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // POST /files/rename - Renames an authorized file or subfolder (requires FilesReadWrite + ReadWrite folder)
        app.MapPost("/files/rename", (HttpContext ctx, string? share, string? path, string? newName, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            var cleanNew = newName ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "RenameEntry", $"{cleanShare}/{cleanPath} -> {cleanNew}", true, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                var updated = files.RenameEntry(device.DeviceId, cleanShare, cleanPath, cleanNew);
                policy.RecordAudit("EntryRenamed", device.DeviceId, device.DeviceName, remoteIp,
                    "RenameEntry", $"{cleanShare}/{cleanPath} -> {updated.RelativePath}", "Allowed",
                    $"Renamed entry to '{updated.Name}'.");
                return Results.Ok(updated);
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedRename", device.DeviceId, device.DeviceName, remoteIp,
                    "RenameEntry", $"{cleanShare}/{cleanPath}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_WRITE" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (FileNotFoundException ex)
            {
                return Results.NotFound(new { error = ex.Message });
            }
            catch (Exception ex) when (ex is ArgumentException or InvalidOperationException)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // POST /files/delete - Deletes an authorized file or subfolder (requires FilesReadWrite + ReadWrite folder)
        app.MapPost("/files/delete", (HttpContext ctx, string? share, string? path, ITokenVault vault, ISecurityPolicyService policy, IAgentFileService files) =>
        {
            var cleanShare = share ?? string.Empty;
            var cleanPath = path ?? string.Empty;
            AuthorizeFileEndpoint(ctx, vault, policy, "DeleteEntry", $"{cleanShare}/{cleanPath}", true, out var device, out var err);
            if (err != null || device == null) return err!;

            var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            try
            {
                files.DeleteEntry(device.DeviceId, cleanShare, cleanPath);
                policy.RecordAudit("EntryDeleted", device.DeviceId, device.DeviceName, remoteIp,
                    "DeleteEntry", $"{cleanShare}/{cleanPath}", "Allowed",
                    $"Deleted entry '{cleanPath}'.");
                return Results.Ok(new { success = true, deleted = cleanPath });
            }
            catch (UnauthorizedAccessException ex)
            {
                policy.RecordAudit("UnauthorizedDelete", device.DeviceId, device.DeviceName, remoteIp,
                    "DeleteEntry", $"{cleanShare}/{cleanPath}", "Denied", ex.Message);
                return Results.Json(new { error = ex.Message, code = "FORBIDDEN_WRITE" }, statusCode: StatusCodes.Status403Forbidden);
            }
            catch (FileNotFoundException ex)
            {
                return Results.NotFound(new { error = ex.Message });
            }
            catch (ArgumentException ex)
            {
                return Results.BadRequest(new { error = ex.Message });
            }
        });

        // ==========================================
        // ADMIN LOOPBACK SECURITY CONTROL ENDPOINTS
        // ==========================================
        var sec = app.MapGroup("/admin/security");

        sec.MapGet("/state", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized: Admin management access required." }, statusCode: StatusCodes.Status401Unauthorized);
            return Results.Ok(policy.GetControlState());
        });

        sec.MapPost("/master", (HttpContext ctx, bool enabled, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            var (ok, error) = policy.SetFileSharingEnabled(enabled);
            return ok ? Results.Ok(policy.GetControlState()) : Results.BadRequest(new { error });
        });

        sec.MapPost("/limit", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);

            var payload = await JsonSerializer.DeserializeAsync<JsonElement>(ctx.Request.Body);
            int? maxDevices = null;
            if (payload.ValueKind == JsonValueKind.Object &&
                payload.TryGetProperty("maxFileDevices", out var prop) &&
                prop.ValueKind == JsonValueKind.Number)
            {
                maxDevices = prop.GetInt32();
            }

            var (ok, error) = policy.SetMaxFileDevices(maxDevices);
            return ok
                ? Results.Ok(policy.GetControlState())
                : Results.Conflict(new { error });
        });

        sec.MapPost("/session-timeout", (HttpContext ctx, int minutes, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            var (ok, error) = policy.SetSessionTimeoutMinutes(minutes);
            return ok ? Results.Ok(policy.GetControlState()) : Results.BadRequest(new { error });
        });

        sec.MapPost("/folders", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);

            var rule = await JsonSerializer.DeserializeAsync<AuthorizedFolderRule>(ctx.Request.Body);
            if (rule == null) return Results.BadRequest(new { error = "Invalid folder rule." });

            var (ok, saved, error) = policy.SaveAuthorizedFolder(rule);
            return ok ? Results.Ok(new { rule = saved, state = policy.GetControlState() }) : Results.BadRequest(new { error });
        });

        sec.MapDelete("/folders/{folderId}", (HttpContext ctx, string folderId, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            var ok = policy.RemoveAuthorizedFolder(folderId);
            return ok ? Results.Ok(policy.GetControlState()) : Results.NotFound(new { error = "Folder rule not found." });
        });

        sec.MapPost("/devices/{deviceId}/permission", async (HttpContext ctx, string deviceId, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);

            var payload = await JsonSerializer.DeserializeAsync<JsonElement>(ctx.Request.Body);
            var perm = DevicePermissionLevel.PrintOnly;
            if (payload.TryGetProperty("permissionLevel", out var permEl))
            {
                if (permEl.ValueKind == JsonValueKind.String &&
                    Enum.TryParse<DevicePermissionLevel>(permEl.GetString(), true, out var parsed))
                {
                    perm = parsed;
                }
                else if (permEl.ValueKind == JsonValueKind.Number)
                {
                    perm = (DevicePermissionLevel)permEl.GetInt32();
                }
            }

            List<string>? allowedFolderIds = null;
            if (payload.TryGetProperty("allowedFolderIds", out var folderEl) && folderEl.ValueKind == JsonValueKind.Array)
            {
                allowedFolderIds = folderEl.EnumerateArray()
                    .Where(e => e.ValueKind == JsonValueKind.String)
                    .Select(e => e.GetString() ?? string.Empty)
                    .Where(s => !string.IsNullOrWhiteSpace(s))
                    .ToList();
            }

            DateTime? expiresAt = null;
            if (payload.TryGetProperty("fileAccessExpiresAtUtc", out var expEl) && expEl.ValueKind == JsonValueKind.String &&
                DateTime.TryParse(expEl.GetString(), out var parsedDt))
            {
                expiresAt = parsedDt.ToUniversalTime();
            }

            var (ok, error) = policy.SetDevicePermission(deviceId, perm, allowedFolderIds, expiresAt);
            return ok ? Results.Ok(policy.GetControlState()) : Results.Conflict(new { error });
        });

        sec.MapPost("/devices/{deviceId}/revoke-files", (HttpContext ctx, string deviceId, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            var (ok, error) = policy.RevokeFileAccess(deviceId);
            return ok ? Results.Ok(policy.GetControlState()) : Results.NotFound(new { error });
        });

        sec.MapPost("/devices/{deviceId}/block", (HttpContext ctx, string deviceId, bool blocked, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            var (ok, error) = policy.SetDeviceBlocked(deviceId, blocked);
            return ok ? Results.Ok(policy.GetControlState()) : Results.NotFound(new { error });
        });

        sec.MapPost("/qr", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);

            var payload = await JsonSerializer.DeserializeAsync<JsonElement>(ctx.Request.Body);
            string? targetDeviceId = payload.TryGetProperty("targetDeviceId", out var tEl) && tEl.ValueKind == JsonValueKind.String
                ? tEl.GetString()
                : null;

            var perm = DevicePermissionLevel.FilesRead;
            if (payload.TryGetProperty("permissionLevel", out var pEl))
            {
                if (pEl.ValueKind == JsonValueKind.String && Enum.TryParse<DevicePermissionLevel>(pEl.GetString(), true, out var parsed))
                {
                    perm = parsed;
                }
            }

            int? durationHours = payload.TryGetProperty("accessDurationHours", out var dEl) && dEl.ValueKind == JsonValueKind.Number
                ? dEl.GetInt32()
                : null;

            var res = policy.IssueSecureFileQr(targetDeviceId, perm, durationHours);
            return res.Success ? Results.Ok(res) : Results.Conflict(res);
        });

        sec.MapGet("/audit", (HttpContext ctx, int? limit, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            return Results.Ok(policy.GetAuditLogs(limit ?? 200));
        });

        sec.MapPost("/audit/clear", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy) =>
        {
            if (!authenticateAdmin(ctx, vault))
                return Results.Json(new { error = "Unauthorized" }, statusCode: StatusCodes.Status401Unauthorized);
            policy.ClearAuditLogs();
            return Results.Ok(new { success = true });
        });
    }
}
