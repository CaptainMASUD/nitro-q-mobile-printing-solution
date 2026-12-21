using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text.Json;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Security;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Shared.Common;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Agent.Ipc;

public class NamedPipeIpcServer : BackgroundService
{
    private readonly ITokenVault _vault;
    private readonly ISecurityPolicyService _securityPolicy;
    private readonly IPrintService _printService;
    private readonly IPrintJobQueueService _jobQueue;
    private readonly ICertificateService _certs;
    private readonly AgentOptions _options;
    private readonly ILogger<NamedPipeIpcServer> _logger;

    public NamedPipeIpcServer(
        ITokenVault vault,
        ISecurityPolicyService securityPolicy,
        IPrintService printService,
        IPrintJobQueueService jobQueue,
        ICertificateService certs,
        IOptions<AgentOptions> options,
        ILogger<NamedPipeIpcServer> logger)
    {
        _vault = vault;
        _securityPolicy = securityPolicy;
        _printService = printService;
        _jobQueue = jobQueue;
        _certs = certs;
        _options = options.Value;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!OperatingSystem.IsWindows())
        {
            _logger.LogInformation("Named Pipe IPC server is only supported on Windows.");
            return;
        }

        _logger.LogInformation("Starting secure Named Pipe IPC server: \\\\.\\pipe\\{PipeName}", AgentConstants.NamedPipeName);

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var pipeSecurity = new PipeSecurity();
                // Block any remote/SMB network access to the local management pipe.
                pipeSecurity.AddAccessRule(new PipeAccessRule(
                    new SecurityIdentifier(WellKnownSidType.NetworkSid, null),
                    PipeAccessRights.FullControl,
                    AccessControlType.Deny));
                pipeSecurity.AddAccessRule(new PipeAccessRule(
                    new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null),
                    PipeAccessRights.FullControl,
                    AccessControlType.Allow));
                pipeSecurity.AddAccessRule(new PipeAccessRule(
                    new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null),
                    PipeAccessRights.FullControl,
                    AccessControlType.Allow));
                pipeSecurity.AddAccessRule(new PipeAccessRule(
                    new SecurityIdentifier(WellKnownSidType.AuthenticatedUserSid, null),
                    PipeAccessRights.ReadWrite,
                    AccessControlType.Allow));

                var pipeServer = NamedPipeServerStreamAcl.Create(
                    AgentConstants.NamedPipeName,
                    PipeDirection.InOut,
                    NamedPipeServerStream.MaxAllowedServerInstances,
                    PipeTransmissionMode.Byte,
                    PipeOptions.Asynchronous,
                    inBufferSize: 65536,
                    outBufferSize: 65536,
                    pipeSecurity);

                await pipeServer.WaitForConnectionAsync(stoppingToken);

                // Process client connection asynchronously in background so server can accept next client
                _ = Task.Run(async () =>
                {
                    try
                    {
                        using (pipeServer)
                        {
                            await ProcessClientAsync(pipeServer, stoppingToken);
                        }
                    }
                    catch (Exception ex)
                    {
                        _logger.LogDebug(ex, "Named Pipe client connection terminated.");
                    }
                }, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error accepting Named Pipe connection. Retrying in 1 second...");
                await Task.Delay(1000, stoppingToken);
            }
        }
    }

    private async Task ProcessClientAsync(NamedPipeServerStream pipeServer, CancellationToken ct)
    {
        using var reader = new StreamReader(pipeServer, System.Text.Encoding.UTF8, leaveOpen: true);
        using var writer = new StreamWriter(pipeServer, System.Text.Encoding.UTF8, leaveOpen: true) { AutoFlush = true };

        while (pipeServer.IsConnected && !ct.IsCancellationRequested)
        {
            var line = await reader.ReadLineAsync(ct);
            if (line == null) break; // Client disconnected
            if (string.IsNullOrWhiteSpace(line)) continue;

            IpcRequest? req;
            try
            {
                req = JsonSerializer.Deserialize<IpcRequest>(line, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
            }
            catch
            {
                await writer.WriteLineAsync(JsonSerializer.Serialize(IpcResponse.Fail("unknown", "InvalidJson", "Request could not be deserialized.")));
                continue;
            }

            if (req == null) continue;

            var resp = await HandleRequestAsync(pipeServer, req, ct);
            var respJson = JsonSerializer.Serialize(resp);
            await writer.WriteLineAsync(respJson);
        }
    }

    private async Task<IpcResponse> HandleRequestAsync(NamedPipeServerStream pipeServer, IpcRequest req, CancellationToken ct)
    {
        switch (req.Action.ToLowerInvariant())
        {
            case IpcActions.GetStatus:
                var statusData = new
                {
                    service = AgentConstants.DisplayName,
                    version = "2.0.0",
                    machineName = Environment.MachineName,
                    os = Environment.OSVersion.VersionString,
                    pairingCode = _vault.PairingCode,
                    pairedDeviceCount = _vault.GetPairedDevices().Count,
                    certSha256 = _certs.GetCertificateSha256(),
                    status = "Running"
                };
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(statusData));

            case IpcActions.GetPrinters:
                var printers = await _printService.GetPrintersAsync(ct);
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(printers));

            case IpcActions.GetDevices:
                var devices = _vault.GetPairedDevices()
                    .Select(d => new PairedDevice
                    {
                        DeviceId = d.DeviceId,
                        DeviceName = d.DeviceName,
                        AuthToken = string.Empty,
                        PairedAt = d.PairedAt,
                        LastUsedAt = d.LastUsedAt,
                        RemoteIp = d.RemoteIp,
                        PermissionLevel = d.PermissionLevel,
                        IsBlocked = d.IsBlocked,
                        FileAccessAuthorizedAtUtc = d.FileAccessAuthorizedAtUtc,
                        FileAccessExpiresAtUtc = d.FileAccessExpiresAtUtc,
                        AllowedFolderIds = [.. d.AllowedFolderIds],
                        SecuritySchemaVersion = d.SecuritySchemaVersion
                    })
                    .ToList();
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(devices));

            case IpcActions.GetJobs:
                var jobs = await _jobQueue.GetJobsAsync(ct);
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(jobs));

            case IpcActions.GetSecurityState:
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()));

            case IpcActions.GetAuditLogs:
                var limit = int.TryParse(req.Parameter, out var lim) ? lim : 200;
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetAuditLogs(limit)));

            case IpcActions.SubmitPrintJob:
                // Any authenticated local Windows desktop user may print locally (NetworkSid is explicitly denied on the pipe ACL).
                return await HandleSubmitPrintJobAsync(req.Id, req.Parameter, _jobQueue, _options.MaxUploadSizeBytes, ct);

            // ==========================================
            // PRIVILEGED ACTIONS (Require Administrator)
            // ==========================================
            case IpcActions.SetFileSharingEnabled:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                var enabled = bool.TryParse(req.Parameter, out var enVal) && enVal;
                var (masterOk, masterErr) = _securityPolicy.SetFileSharingEnabled(enabled);
                return masterOk
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "PolicyError", masterErr ?? "Could not update file sharing setting.");

            case IpcActions.SetFileDeviceLimit:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                int? maxDevs = null;
                if (!string.IsNullOrWhiteSpace(req.Parameter) &&
                    !string.Equals(req.Parameter, "unlimited", StringComparison.OrdinalIgnoreCase) &&
                    int.TryParse(req.Parameter, out var parsedLimit))
                {
                    maxDevs = parsedLimit;
                }
                var (limitOk, limitErr) = _securityPolicy.SetMaxFileDevices(maxDevs);
                return limitOk
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "LimitError", limitErr ?? "Could not update file device limit.");

            case IpcActions.SetSessionTimeout:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                if (!int.TryParse(req.Parameter, out var mins))
                    return IpcResponse.Fail(req.Id, "InvalidParameter", "Expected timeout minutes integer.");
                var (toOk, toErr) = _securityPolicy.SetSessionTimeoutMinutes(mins);
                return toOk
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "PolicyError", toErr ?? "Could not update session timeout.");

            case IpcActions.GenerateSecureFileQr:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                string? qrTarget = null;
                var qrPerm = DevicePermissionLevel.FilesRead;
                int? qrHours = null;
                if (!string.IsNullOrWhiteSpace(req.Parameter))
                {
                    using var doc = JsonDocument.Parse(req.Parameter);
                    if (doc.RootElement.TryGetProperty("targetDeviceId", out var tEl) && tEl.ValueKind == JsonValueKind.String)
                        qrTarget = tEl.GetString();
                    if (doc.RootElement.TryGetProperty("permissionLevel", out var pEl) && pEl.ValueKind == JsonValueKind.String)
                        Enum.TryParse(pEl.GetString(), true, out qrPerm);
                    if (doc.RootElement.TryGetProperty("accessDurationHours", out var hEl) && hEl.ValueKind == JsonValueKind.Number)
                        qrHours = hEl.GetInt32();
                }
                var qrRes = _securityPolicy.IssueSecureFileQr(qrTarget, qrPerm, qrHours);
                return qrRes.Success
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(qrRes))
                    : IpcResponse.Fail(req.Id, "QrIssueFailed", qrRes.Error ?? "Could not generate Secure File QR.");

            case IpcActions.SetDevicePermission:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                if (string.IsNullOrWhiteSpace(req.Parameter))
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing device permission payload.");
                using (var doc = JsonDocument.Parse(req.Parameter))
                {
                    var devId = doc.RootElement.TryGetProperty("deviceId", out var dEl) ? dEl.GetString() ?? "" : "";
                    var perm = DevicePermissionLevel.PrintOnly;
                    if (doc.RootElement.TryGetProperty("permissionLevel", out var pEl) && pEl.ValueKind == JsonValueKind.String)
                        Enum.TryParse(pEl.GetString(), true, out perm);
                    List<string>? folders = null;
                    if (doc.RootElement.TryGetProperty("allowedFolderIds", out var fEl) && fEl.ValueKind == JsonValueKind.Array)
                    {
                        folders = fEl.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString() ?? "").Where(s => !string.IsNullOrWhiteSpace(s)).ToList();
                    }
                    DateTime? expiresAt = null;
                    if (doc.RootElement.TryGetProperty("fileAccessExpiresAtUtc", out var expEl) &&
                        expEl.ValueKind == JsonValueKind.String &&
                        DateTime.TryParse(expEl.GetString(), out var parsedExp))
                    {
                        expiresAt = parsedExp.ToUniversalTime();
                    }
                    var (pOk, pErr) = _securityPolicy.SetDevicePermission(devId, perm, folders, expiresAt);
                    return pOk
                        ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                        : IpcResponse.Fail(req.Id, "PermissionError", pErr ?? "Could not update device permission.");
                }

            case IpcActions.RevokeFileAccess:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                if (string.IsNullOrWhiteSpace(req.Parameter))
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing required deviceId parameter.");
                var (revOk, revErr) = _securityPolicy.RevokeFileAccess(req.Parameter);
                return revOk
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "NotFound", revErr ?? "Device not found.");

            case IpcActions.SetDeviceBlocked:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                if (string.IsNullOrWhiteSpace(req.Parameter))
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing block payload.");
                using (var doc = JsonDocument.Parse(req.Parameter))
                {
                    var devId = doc.RootElement.TryGetProperty("deviceId", out var dEl) ? dEl.GetString() ?? "" : "";
                    var blk = doc.RootElement.TryGetProperty("blocked", out var bEl) && bEl.GetBoolean();
                    var (blkOk, blkErr) = _securityPolicy.SetDeviceBlocked(devId, blk);
                    return blkOk
                        ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                        : IpcResponse.Fail(req.Id, "NotFound", blkErr ?? "Device not found.");
                }

            case IpcActions.SaveAuthorizedFolder:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                var folderRule = string.IsNullOrWhiteSpace(req.Parameter) ? null : JsonSerializer.Deserialize<AuthorizedFolderRule>(req.Parameter);
                if (folderRule == null)
                    return IpcResponse.Fail(req.Id, "InvalidParameter", "Invalid folder rule.");
                var (fOk, _, fErr) = _securityPolicy.SaveAuthorizedFolder(folderRule);
                return fOk
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "FolderError", fErr ?? "Could not save authorized folder.");

            case IpcActions.RemoveAuthorizedFolder:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                if (string.IsNullOrWhiteSpace(req.Parameter))
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing folderId.");
                return _securityPolicy.RemoveAuthorizedFolder(req.Parameter)
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(_securityPolicy.GetControlState()))
                    : IpcResponse.Fail(req.Id, "NotFound", "Folder not found.");

            case IpcActions.ClearAuditLogs:
                if (!IsClientAdministrator(pipeServer))
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                _securityPolicy.ClearAuditLogs();
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = true }));

            case IpcActions.RotatePairingCode:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                var newCode = _vault.RotatePairingCode();
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = true, newCode }));

            case IpcActions.RevokeDevice:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                if (string.IsNullOrWhiteSpace(req.Parameter))
                {
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing required deviceId parameter.");
                }
                var targetDev = _vault.GetDeviceById(req.Parameter);
                var revoked = _vault.RevokeDevice(req.Parameter);
                if (revoked)
                {
                    _securityPolicy.InvalidateDeviceSessions(req.Parameter);
                    _securityPolicy.RecordAudit("DeviceRevoked", req.Parameter, targetDev?.DeviceName ?? req.Parameter,
                        "127.0.0.1", "RevokeDevice", req.Parameter, "Revoked",
                        "Full device pairing and file access revoked by administrator.");
                }
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = revoked, deviceId = req.Parameter }));

            case IpcActions.ClearJobs:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                await _jobQueue.ClearHistoryAsync(ct);
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = true }));

            case IpcActions.PauseJob:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                if (string.IsNullOrWhiteSpace(req.Parameter))
                {
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing required jobId parameter.");
                }
                var pauseRes = await _jobQueue.PauseJobAsync(req.Parameter, ct);
                return pauseRes.Success
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(pauseRes))
                    : IpcResponse.Fail(req.Id, "JobControlFailed", pauseRes.Error ?? pauseRes.Message);

            case IpcActions.ResumeJob:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                if (string.IsNullOrWhiteSpace(req.Parameter))
                {
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing required jobId parameter.");
                }
                var resumeRes = await _jobQueue.ResumeJobAsync(req.Parameter, ct);
                return resumeRes.Success
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(resumeRes))
                    : IpcResponse.Fail(req.Id, "JobControlFailed", resumeRes.Error ?? resumeRes.Message);

            case IpcActions.CancelJob:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                if (string.IsNullOrWhiteSpace(req.Parameter))
                {
                    return IpcResponse.Fail(req.Id, "MissingParameter", "Missing required jobId parameter.");
                }
                var cancelRes = await _jobQueue.CancelJobAsync(req.Parameter, ct);
                return cancelRes.Success
                    ? IpcResponse.Ok(req.Id, JsonSerializer.Serialize(cancelRes))
                    : IpcResponse.Fail(req.Id, "JobControlFailed", cancelRes.Error ?? cancelRes.Message);

            default:
                return IpcResponse.Fail(req.Id, "UnknownAction", $"Action '{req.Action}' is not supported.");
        }
    }

    public static async Task<IpcResponse> HandleSubmitPrintJobAsync(
        string requestId,
        string? parameterJson,
        IPrintJobQueueService jobQueue,
        int maxUploadSizeBytes,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(parameterJson))
        {
            return IpcResponse.Fail(requestId, "MissingParameter", "Print request details were empty.");
        }

        IpcPrintSubmission? submission;
        try
        {
            submission = JsonSerializer.Deserialize<IpcPrintSubmission>(
                parameterJson,
                new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
        }
        catch
        {
            return IpcResponse.Fail(requestId, "InvalidParameter", "Print request format could not be read.");
        }

        if (submission == null || string.IsNullOrWhiteSpace(submission.PrinterName))
        {
            return IpcResponse.Fail(requestId, "InvalidParameter", "Please select a printer before printing.");
        }

        if (string.IsNullOrWhiteSpace(submission.PdfBase64))
        {
            return IpcResponse.Fail(requestId, "InvalidParameter", "The document file is empty.");
        }

        // Fast upper-bound check before Base64 decoding to avoid large allocations.
        var estimatedBytes = (submission.PdfBase64.Length / 4L) * 3L;
        if (estimatedBytes > maxUploadSizeBytes + 4096)
        {
            return IpcResponse.Fail(
                requestId,
                "PayloadTooLarge",
                $"Document exceeds the maximum size limit of {maxUploadSizeBytes / (1024 * 1024)} MB.");
        }

        byte[] pdfBytes;
        try
        {
            pdfBytes = Convert.FromBase64String(submission.PdfBase64);
        }
        catch (FormatException)
        {
            return IpcResponse.Fail(requestId, "InvalidPayload", "The prepared PDF data is corrupted.");
        }

        if (pdfBytes.Length == 0)
        {
            return IpcResponse.Fail(requestId, "InvalidPayload", "The prepared PDF document is empty.");
        }

        if (pdfBytes.Length > maxUploadSizeBytes)
        {
            return IpcResponse.Fail(
                requestId,
                "PayloadTooLarge",
                $"Document exceeds the maximum size limit of {maxUploadSizeBytes / (1024 * 1024)} MB.");
        }

        // Verify standard PDF signature (%PDF-) so corrupted files fail with an immediate clear error.
        if (pdfBytes.Length < 5 ||
            pdfBytes[0] != 0x25 || pdfBytes[1] != 0x50 || pdfBytes[2] != 0x44 ||
            pdfBytes[3] != 0x46 || pdfBytes[4] != 0x2D)
        {
            return IpcResponse.Fail(requestId, "InvalidPdf", "Only valid PDF documents can be sent to the printer service.");
        }

        var options = new AgentPrintOptions
        {
            Copies = Math.Clamp(submission.Copies, 1, 99),
            Orientation = string.IsNullOrWhiteSpace(submission.Orientation) ? "portrait" : submission.Orientation.Trim().ToLowerInvariant(),
            PaperSize = string.IsNullOrWhiteSpace(submission.PaperSize) ? "A4" : submission.PaperSize.Trim(),
            PageRange = string.IsNullOrWhiteSpace(submission.PageRange) ? null : submission.PageRange.Trim(),
            FitToPage = submission.FitToPage,
            Priority = AgentPrintOptions.ParsePriority(submission.Priority)
        };

        var docName = string.IsNullOrWhiteSpace(submission.DocumentName)
            ? "Desktop Document.pdf"
            : submission.DocumentName.Trim();
        var clientName = string.IsNullOrWhiteSpace(submission.ClientName)
            ? $"Windows Desktop ({Environment.UserName})"
            : submission.ClientName.Trim();

        await using var ms = new MemoryStream(pdfBytes, writable: false);
        var printRes = await jobQueue.EnqueueOrPrintAsync(
            new PrintEnqueueRequest(
                PrinterName: submission.PrinterName.Trim(),
                DocumentName: docName,
                ClientName: clientName,
                PdfStream: ms,
                ContentLength: pdfBytes.Length,
                Options: options,
                ScheduledAtUtc: submission.ScheduledAtUtc?.ToUniversalTime(),
                WaitForDispatch: submission.WaitForDispatch),
            ct);

        return IpcResponse.Ok(requestId, JsonSerializer.Serialize(printRes));
    }

    private static bool IsClientAdministrator(NamedPipeServerStream pipeServer)
    {
        bool isAdmin = false;
        try
        {
            pipeServer.RunAsClient(() =>
            {
                using var identity = WindowsIdentity.GetCurrent();
                var principal = new WindowsPrincipal(identity);
                isAdmin = principal.IsInRole(WindowsBuiltInRole.Administrator);
            });
        }
        catch
        {
            isAdmin = false;
        }
        return isAdmin;
    }
}
