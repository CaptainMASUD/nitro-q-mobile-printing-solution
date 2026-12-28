using System.Net;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Discovery;
using UniversalPrint.Shared.Models;
using UniversalPrint.Agent.Security;
using UniversalPrint.Agent.Spooler;

var builder = WebApplication.CreateBuilder(args);

// 1. Windows Service Hosting Support
builder.Host.UseWindowsService();

// 2. Configuration & Options
var agentOptions = new AgentOptions();
for (int i = 0; i < args.Length; i++)
{
    if (args[i].Equals("--port", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
    {
        if (int.TryParse(args[i + 1], out var p)) agentOptions.Port = p;
    }
    else if (args[i].Equals("--discovery-port", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
    {
        if (int.TryParse(args[i + 1], out var dp)) agentOptions.DiscoveryPort = dp;
    }
    else if (args[i].Equals("--data-dir", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
    {
        agentOptions.DataDirectory = args[i + 1];
    }
    else if (args[i].Equals("--sumatra-path", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
    {
        agentOptions.SumatraPdfPath = args[i + 1];
    }
}

builder.Services.Configure<AgentOptions>(opt =>
{
    opt.Port = agentOptions.Port;
    opt.DiscoveryPort = agentOptions.DiscoveryPort;
    opt.DataDirectory = agentOptions.DataDirectory;
    opt.SumatraPdfPath = agentOptions.SumatraPdfPath;
    opt.MaxUploadSizeBytes = agentOptions.MaxUploadSizeBytes;
});

// 3. Register Core Services
builder.Services.AddSingleton<ICertificateService, CertificateService>();
builder.Services.AddSingleton<ITokenVault, DpapiTokenVault>();
builder.Services.AddSingleton<ISecurityPolicyService, SecurityPolicyService>();
builder.Services.AddSingleton<IPrintService, WindowsPrintService>();
builder.Services.AddSingleton<IOfficeDocumentConverter, OfficeDocumentConverter>();
builder.Services.AddSingleton<UniversalPrint.Agent.Files.IAgentFileService, UniversalPrint.Agent.Files.AgentFileService>();
builder.Services.AddSingleton<PrintJobQueueService>();
builder.Services.AddSingleton<IPrintJobQueueService>(sp => sp.GetRequiredService<PrintJobQueueService>());
builder.Services.AddHostedService<PrintJobSchedulerWorker>();
builder.Services.AddHostedService<UdpDiscoveryBroadcaster>();
builder.Services.AddHostedService<UniversalPrint.Agent.Ipc.NamedPipeIpcServer>();

// 4. Configure Kestrel HTTPS with Self-Signed Certificate
builder.WebHost.ConfigureKestrel((context, serverOptions) =>
{
    serverOptions.Limits.MaxRequestBodySize = agentOptions.MaxUploadSizeBytes;

    serverOptions.ConfigureHttpsDefaults(httpsOptions =>
    {
        var certService = serverOptions.ApplicationServices.GetRequiredService<ICertificateService>();
        httpsOptions.ServerCertificate = certService.GetOrCreateCertificate();
        httpsOptions.SslProtocols = System.Security.Authentication.SslProtocols.Tls12 |
                                    System.Security.Authentication.SslProtocols.Tls13;
    });

    serverOptions.Listen(IPAddress.Any, agentOptions.Port, listenOptions =>
    {
        listenOptions.UseHttps();
    });
});

var app = builder.Build();

// 5. Auth Helpers
PairedDevice? TryGetTokenDevice(HttpContext ctx, ITokenVault vault)
{
    string? token = null;

    if (ctx.Request.Headers.TryGetValue("Authorization", out var authHeader) && !string.IsNullOrWhiteSpace(authHeader))
    {
        token = authHeader.ToString();
    }
    else if (ctx.Request.Headers.TryGetValue("X-Print-Auth-Token", out var tokenHeader) && !string.IsNullOrWhiteSpace(tokenHeader))
    {
        token = tokenHeader.ToString();
    }

    return vault.ValidateToken(token, out var device) ? device : null;
}

IResult? AuthenticateMobileOrReject(HttpContext ctx, ITokenVault vault, ISecurityPolicyService policy, out PairedDevice? device)
{
    var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
    device = TryGetTokenDevice(ctx, vault);
    if (device == null)
    {
        policy.RecordAudit("AuthFailed", "unknown", "Unauthenticated Client", remoteIp,
            ctx.Request.Path, ctx.Request.Path, "Denied", "Invalid or missing auth token.");
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    if (device.IsBlocked)
    {
        policy.RecordAudit("BlockedDeviceAccess", device.DeviceId, device.DeviceName, remoteIp,
            ctx.Request.Path, ctx.Request.Path, "Denied", "Blocked device attempted access.");
        return Results.Json(new { error = "Forbidden: this device has been blocked by the administrator.", code = "DEVICE_BLOCKED" }, statusCode: StatusCodes.Status403Forbidden);
    }

    var claimedDeviceId = ctx.Request.Headers["X-Device-Id"].ToString().Trim();
    if (!string.IsNullOrWhiteSpace(claimedDeviceId) &&
        !string.Equals(claimedDeviceId, device.DeviceId, StringComparison.OrdinalIgnoreCase))
    {
        policy.RecordAudit("DeviceIdentitySpoof", device.DeviceId, device.DeviceName, remoteIp,
            ctx.Request.Path, claimedDeviceId, "Denied", "Claimed X-Device-Id mismatch.");
        return Results.Json(new { error = "Forbidden: device identity mismatch.", code = "DEVICE_MISMATCH" }, statusCode: StatusCodes.Status403Forbidden);
    }

    return null;
}

// 6. Minimal API Endpoints

// GET /discover
app.MapGet("/discover", (ICertificateService certs, ITokenVault vault) =>
{
    var devices = vault.GetPairedDevices();
    return Results.Ok(new DiscoveryResponse
    {
        Service = "Universal Print Connector",
        Version = "2.0.0",
        MachineName = Environment.MachineName,
        Os = Environment.OSVersion.VersionString,
        Paired = devices.Count > 0,
        RequiresPairing = true,
        Tls = true,
        CertificateSha256 = certs.GetCertificateSha256(),
        IpAddresses = UniversalPrint.Agent.Discovery.UdpDiscoveryBroadcaster.GetActiveLocalIPv4s()
    });
});

// POST /pair
app.MapPost("/pair", (HttpContext ctx, ITokenVault vault, ISecurityPolicyService securityPolicy) =>
{
    var pairingCode = ctx.Request.Headers["X-Pairing-Code"].ToString();
    var deviceId = ctx.Request.Headers["X-Device-Id"].ToString();
    var deviceName = ctx.Request.Headers["X-Device-Name"].ToString();
    var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";

    if (string.IsNullOrWhiteSpace(pairingCode))
    {
        return Results.BadRequest(new PairResponse
        {
            Success = false,
            Paired = false,
            Error = "Missing required header: X-Pairing-Code."
        });
    }

    var (success, authToken, error) = vault.PairDevice(pairingCode, deviceId, deviceName, remoteIp);
    if (!success)
    {
        securityPolicy.RecordAudit("StandardPairingFailed", deviceId, deviceName, remoteIp,
            "PairDevice", "StandardPrinterQR", "Denied", error ?? "Pairing rejected.");
        var status = error?.Contains("blocked", StringComparison.OrdinalIgnoreCase) == true
            ? StatusCodes.Status403Forbidden
            : StatusCodes.Status401Unauthorized;
        return Results.Json(new PairResponse
        {
            Success = false,
            Paired = false,
            Error = error
        }, statusCode: status);
    }

    var pairedDevice = vault.GetDeviceById(deviceId);
    var perm = pairedDevice?.PermissionLevel ?? DevicePermissionLevel.PrintOnly;
    securityPolicy.RecordAudit("PrinterPaired", pairedDevice?.DeviceId ?? deviceId, pairedDevice?.DeviceName ?? deviceName, remoteIp,
        "PairDevice", perm.ToString(), "Allowed", "Device paired via Standard Printer pairing (Print Only by default).");

    return Results.Ok(new PairResponse
    {
        Success = true,
        Paired = true,
        AuthToken = authToken,
        DeviceId = pairedDevice?.DeviceId ?? deviceId,
        PermissionLevel = perm,
        FileSharingEnabled = securityPolicy.IsFileSharingEnabled,
        IsBlocked = pairedDevice?.IsBlocked ?? false,
        Message = $"Device successfully paired with {Environment.MachineName}."
    });
});

// GET /health
app.MapGet("/health", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintService printService, IPrintJobQueueService jobQueue, IOfficeDocumentConverter officeConverter) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out var device);
    if (fail != null || device == null)
    {
        return fail!;
    }

    var spoolerRunning = await printService.IsSpoolerServiceRunningAsync();
    var printers = await printService.GetPrintersAsync();
    var jobs = await jobQueue.GetJobsAsync(ctx.RequestAborted);
    var activeJobs = jobs.Count(j => !PrintJobQueueService.IsTerminalStatus(j.Status));

    return Results.Ok(new HealthResponse
    {
        Status = spoolerRunning ? "healthy" : "degraded",
        Version = "2.0.0",
        Authenticated = true,
        MachineName = Environment.MachineName,
        Os = Environment.OSVersion.VersionString,
        SpoolerService = spoolerRunning ? "Running" : "Stopped",
        ActiveJobs = activeJobs,
        PrinterCount = printers.Count,
        DeviceId = device.DeviceId,
        PermissionLevel = device.PermissionLevel,
        FileSharingEnabled = securityPolicy.IsFileSharingEnabled,
        IsBlocked = device.IsBlocked,
        FileAccessExpiresAtUtc = device.FileAccessExpiresAtUtc,
        FileSessionActive = securityPolicy.HasActiveFileSession(device.DeviceId),
        SessionTimeoutMinutes = securityPolicy.DefaultFileSessionMinutes,
        OfficeConversionAvailable = officeConverter.IsAvailable,
        Timestamp = DateTime.UtcNow.ToString("o")
    });
});

// GET /printers
app.MapGet("/printers", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintService printService) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var printers = await printService.GetPrintersAsync();
    return Results.Ok(new PrintersResponse
    {
        Printers = printers
    });
});

// GET /status
app.MapGet("/status", async (HttpContext ctx, string? printer, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintService printService) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    if (string.IsNullOrWhiteSpace(printer))
    {
        return Results.BadRequest(new { error = "Missing required query parameter: printer." });
    }

    var status = await printService.GetPrinterStatusAsync(printer);
    if (status.PrinterStatus == "NotFound")
    {
        return Results.NotFound(new { error = $"Printer '{printer}' not found." });
    }

    return Results.Ok(status);
});

// GET /jobs - List managed print queue and job history for paired mobile clients
app.MapGet("/jobs", async (HttpContext ctx, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var jobs = await jobQueue.GetJobsAsync(ctx.RequestAborted);
    return Results.Ok(new JobsListResponse { Jobs = jobs });
});

// GET /jobs/{jobId} - Live queue & spooler job progress (supports UUID or integer spooler JobId)
app.MapGet("/jobs/{jobId}", async (HttpContext ctx, string jobId, string? printer, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var jobStatus = await jobQueue.GetJobStatusAsync(jobId, printer, ctx.RequestAborted);
    if (jobStatus == null)
    {
        return Results.NotFound(new { error = $"Job '{jobId}' was not found." });
    }

    return Results.Ok(jobStatus);
});

// POST /jobs/{jobId}/pause
app.MapPost("/jobs/{jobId}/pause", async (HttpContext ctx, string jobId, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var res = await jobQueue.PauseJobAsync(jobId, ctx.RequestAborted);
    if (res.Status == "NotFound") return Results.NotFound(res);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

// POST /jobs/{jobId}/resume
app.MapPost("/jobs/{jobId}/resume", async (HttpContext ctx, string jobId, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var res = await jobQueue.ResumeJobAsync(jobId, ctx.RequestAborted);
    if (res.Status == "NotFound") return Results.NotFound(res);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

// POST /jobs/{jobId}/cancel
app.MapPost("/jobs/{jobId}/cancel", async (HttpContext ctx, string jobId, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var res = await jobQueue.CancelJobAsync(jobId, ctx.RequestAborted);
    if (res.Status == "NotFound") return Results.NotFound(res);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

// POST /jobs/{jobId}/priority
app.MapPost("/jobs/{jobId}/priority", async (HttpContext ctx, string jobId, string? priority, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var parsed = AgentPrintOptions.ParsePriority(priority);
    var res = await jobQueue.UpdatePriorityAsync(jobId, parsed, ctx.RequestAborted);
    if (res.Status == "NotFound") return Results.NotFound(res);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

// DELETE /jobs/{jobId}
app.MapDelete("/jobs/{jobId}", async (HttpContext ctx, string jobId, ITokenVault vault, ISecurityPolicyService securityPolicy, IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out _);
    if (fail != null) return fail;

    var removed = await jobQueue.DeleteJobAsync(jobId, ctx.RequestAborted);
    return removed
        ? Results.Ok(new { success = true, jobId })
        : Results.NotFound(new { error = $"Job '{jobId}' not found or currently printing." });
});

// POST /print
app.MapPost("/print", async (
    HttpContext ctx,
    string? printer,
    string? jobName,
    int? copies,
    string? pageRange,
    string? orientation,
    string? paperSize,
    bool? fitToPage,
    string? priority,
    string? scheduledAt,
    string? clientJobId,
    int? maxRetries,
    int? retryIntervalSec,
    int? totalPages,
    bool? asyncQueue,
    ITokenVault vault,
    ISecurityPolicyService securityPolicy,
    IPrintJobQueueService jobQueue) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out var device);
    if (fail != null) return fail;

    if (string.IsNullOrWhiteSpace(printer))
    {
        return Results.BadRequest(new PrintJobResponse
        {
            Success = false,
            Error = "Missing required query parameter: printer."
        });
    }

    DateTime? scheduledAtUtc = null;
    if (!string.IsNullOrWhiteSpace(scheduledAt))
    {
        if (!DateTimeOffset.TryParse(
                scheduledAt,
                System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.AssumeUniversal | System.Globalization.DateTimeStyles.AdjustToUniversal,
                out var parsedDto))
        {
            return Results.BadRequest(new PrintJobResponse
            {
                Success = false,
                Printer = printer,
                Error = "Invalid scheduledAt timestamp. Expected ISO-8601 UTC format."
            });
        }
        scheduledAtUtc = parsedDto.UtcDateTime;
    }

    var printOptions = new AgentPrintOptions
    {
        Copies = copies ?? 1,
        PageRange = pageRange,
        Orientation = orientation,
        PaperSize = paperSize,
        FitToPage = fitToPage ?? true,
        Priority = AgentPrintOptions.ParsePriority(priority)
    };
    if (!printOptions.TryBuildSumatraPrintSettings(out _, out var optionError))
    {
        return Results.BadRequest(new PrintJobResponse
        {
            Success = false,
            Printer = printer,
            Error = optionError ?? "Invalid print options."
        });
    }

    var effectiveJobName = string.IsNullOrWhiteSpace(jobName) ? "Mobile Document" : jobName.Trim();
    var length = ctx.Request.ContentLength ?? 0;

    var result = await jobQueue.EnqueueOrPrintAsync(
        new PrintEnqueueRequest(
            PrinterName: printer,
            DocumentName: effectiveJobName,
            ClientName: device?.DeviceName ?? "Mobile Client",
            PdfStream: ctx.Request.Body,
            ContentLength: length,
            Options: printOptions,
            ScheduledAtUtc: scheduledAtUtc,
            ClientJobId: clientJobId,
            MaxRetries: maxRetries ?? 0,
            RetryIntervalSeconds: retryIntervalSec ?? 15,
            TotalPagesHint: totalPages ?? 0,
            WaitForDispatch: !(asyncQueue ?? false)),
        ctx.RequestAborted);

    if (!result.Success)
    {
        return Results.BadRequest(result);
    }

    return Results.Ok(result);
});

// POST /convert - Convert Office documents (.doc, .docx, .rtf, .xls, .xlsx, .xlsm) to exact PDF using headless LibreOffice if available
app.MapPost("/convert", async (
    HttpContext ctx,
    string? filename,
    ITokenVault vault,
    ISecurityPolicyService securityPolicy,
    IOfficeDocumentConverter officeConverter) =>
{
    var fail = AuthenticateMobileOrReject(ctx, vault, securityPolicy, out var device);
    if (fail != null || device == null) return fail!;

    var targetName = string.IsNullOrWhiteSpace(filename) ? "document.docx" : Path.GetFileName(filename.Trim());
    if (!officeConverter.IsSupportedExtension(targetName))
    {
        return Results.BadRequest(new
        {
            success = false,
            code = "UNSUPPORTED_FORMAT",
            error = "Supported formats for conversion: .doc, .docx, .rtf, .xls, .xlsx, .xlsm"
        });
    }

    if (!officeConverter.IsAvailable)
    {
        return Results.Json(new
        {
            success = false,
            code = "CONVERTER_UNAVAILABLE",
            error = "Exact Office conversion (LibreOffice) is not installed on this Windows host."
        }, statusCode: StatusCodes.Status501NotImplemented);
    }

    if (ctx.Request.ContentLength is long contentLen && contentLen > OfficeDocumentConverter.MaxInputBytes)
    {
        return Results.Json(new
        {
            success = false,
            code = "PAYLOAD_TOO_LARGE",
            error = $"Document exceeds maximum {OfficeDocumentConverter.MaxInputBytes / (1024 * 1024)} MB conversion limit."
        }, statusCode: StatusCodes.Status413PayloadTooLarge);
    }

    using var ms = new MemoryStream();
    var buffer = new byte[81920];
    int totalRead = 0;
    int read;
    while ((read = await ctx.Request.Body.ReadAsync(buffer, ctx.RequestAborted)) > 0)
    {
        totalRead += read;
        if (totalRead > OfficeDocumentConverter.MaxInputBytes)
        {
            return Results.Json(new
            {
                success = false,
                code = "PAYLOAD_TOO_LARGE",
                error = $"Document exceeds maximum {OfficeDocumentConverter.MaxInputBytes / (1024 * 1024)} MB conversion limit."
            }, statusCode: StatusCodes.Status413PayloadTooLarge);
        }
        ms.Write(buffer, 0, read);
    }

    var result = await officeConverter.ConvertToPdfAsync(ms.ToArray(), targetName, ctx.RequestAborted);
    var remoteIp = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
    if (!result.Success || result.PdfBytes == null)
    {
        securityPolicy.RecordAudit(
            "OfficeConvert",
            device.DeviceId,
            device.DeviceName,
            remoteIp,
            "/convert",
            targetName,
            result.ConverterUnavailable ? "Unavailable" : "Failed",
            result.Error ?? "Conversion failed");
        if (result.ConverterUnavailable)
        {
            return Results.Json(new
            {
                success = false,
                code = "CONVERTER_UNAVAILABLE",
                error = result.Error
            }, statusCode: StatusCodes.Status501NotImplemented);
        }
        if (result.UnsupportedFormat)
        {
            return Results.BadRequest(new { success = false, code = "UNSUPPORTED_FORMAT", error = result.Error });
        }
        return Results.Json(new { success = false, code = "CONVERSION_FAILED", error = result.Error }, statusCode: StatusCodes.Status500InternalServerError);
    }

    securityPolicy.RecordAudit(
        "OfficeConvert",
        device.DeviceId,
        device.DeviceName,
        remoteIp,
        "/convert",
        targetName,
        "Allowed",
        $"Converted {targetName} to PDF ({result.PdfBytes.Length} bytes)");
    var pdfName = Path.ChangeExtension(targetName, ".pdf") ?? "converted.pdf";
    return Results.File(result.PdfBytes, "application/pdf", pdfName);
});

// ==========================================
// AUTHORIZED SHARED FOLDER FILE ACCESS & SECURITY ENDPOINTS
// ==========================================
app.MapSecurityAndFileEndpoints(TryGetTokenDevice, AuthenticateAdminRequest);

// ==========================================
// ADMIN / LOCALHOST MANAGEMENT ENDPOINTS
// ==========================================
static bool AuthenticateAdminRequest(HttpContext ctx, ITokenVault vault)
{
    // Reject forwarded proxy requests explicitly to prevent reverse proxy spoofing
    if (ctx.Request.Headers.ContainsKey("X-Forwarded-For") || ctx.Request.Headers.ContainsKey("Forwarded"))
    {
        return false;
    }

    var ip = ctx.Connection.RemoteIpAddress;
    if (ip == null)
    {
        return false;
    }

    // Normalize IPv4-mapped IPv6 loopback (e.g. ::ffff:127.0.0.1)
    if (ip.IsIPv4MappedToIPv6)
    {
        ip = ip.MapToIPv4();
    }

    if (!System.Net.IPAddress.IsLoopback(ip))
    {
        return false;
    }

    var token = ctx.Request.Headers["X-Admin-Token"].ToString();
    if (string.IsNullOrWhiteSpace(token))
    {
        token = ctx.Request.Headers["Authorization"].ToString();
    }
    return vault.ValidateAdminToken(token);
}

var admin = app.MapGroup("/admin");

admin.MapGet("/status", (HttpContext ctx, ITokenVault vault, ICertificateService certs) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    return Results.Ok(new
    {
        service = "Universal Print Windows Agent",
        version = "2.0.0",
        machineName = Environment.MachineName,
        os = Environment.OSVersion.VersionString,
        pairingCode = vault.PairingCode,
        pairedDeviceCount = vault.GetPairedDevices().Count,
        certSha256 = certs.GetCertificateSha256()
    });
});

admin.MapPost("/pairing/rotate", (HttpContext ctx, ITokenVault vault) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var newCode = vault.RotatePairingCode();
    return Results.Ok(new { success = true, newCode });
});

admin.MapGet("/devices", (HttpContext ctx, ITokenVault vault) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    return Results.Ok(vault.GetPairedDevices());
});

admin.MapPost("/devices/revoke", (HttpContext ctx, string? deviceId, ITokenVault vault, ISecurityPolicyService policy) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    if (string.IsNullOrWhiteSpace(deviceId))
    {
        return Results.BadRequest(new { error = "Missing required query parameter: deviceId" });
    }

    var removed = vault.RevokeDevice(deviceId);
    if (removed)
    {
        policy.InvalidateDeviceSessions(deviceId);
        policy.RecordAudit("DeviceRevoked", deviceId, deviceId,
            ctx.Connection.RemoteIpAddress?.ToString() ?? "127.0.0.1",
            "RevokeDevice", deviceId, "Revoked",
            "Full device pairing and active file sessions revoked.");
    }
    return Results.Ok(new { success = removed, deviceId });
});

admin.MapGet("/jobs", async (HttpContext ctx, ITokenVault vault, IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var jobs = await jobQueue.GetJobsAsync(ctx.RequestAborted);
    return Results.Ok(jobs);
});

admin.MapPost("/jobs/clear", async (HttpContext ctx, ITokenVault vault, IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    await jobQueue.ClearHistoryAsync(ctx.RequestAborted);
    return Results.Ok(new { success = true });
});

admin.MapPost("/jobs/{jobId}/pause", async (HttpContext ctx, string jobId, ITokenVault vault, IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }
    var res = await jobQueue.PauseJobAsync(jobId, ctx.RequestAborted);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

admin.MapPost("/jobs/{jobId}/resume", async (HttpContext ctx, string jobId, ITokenVault vault, IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }
    var res = await jobQueue.ResumeJobAsync(jobId, ctx.RequestAborted);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

admin.MapPost("/jobs/{jobId}/cancel", async (HttpContext ctx, string jobId, ITokenVault vault, IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }
    var res = await jobQueue.CancelJobAsync(jobId, ctx.RequestAborted);
    return res.Success ? Results.Ok(res) : Results.Conflict(res);
});

admin.MapPost("/print", async (
    HttpContext ctx,
    string? printer,
    string? jobName,
    int? copies,
    string? orientation,
    ITokenVault vault,
    IPrintJobQueueService jobQueue) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }
    if (string.IsNullOrWhiteSpace(printer))
    {
        return Results.BadRequest(new PrintJobResponse { Success = false, Error = "Missing required query parameter: printer." });
    }

    var printOptions = new AgentPrintOptions
    {
        Copies = Math.Clamp(copies ?? 1, 1, 99),
        Orientation = orientation,
        FitToPage = true
    };
    var effectiveJobName = string.IsNullOrWhiteSpace(jobName) ? "Desktop Host Print.pdf" : jobName.Trim();
    var length = ctx.Request.ContentLength ?? 0;
    var result = await jobQueue.EnqueueOrPrintAsync(
        new PrintEnqueueRequest(
            PrinterName: printer,
            DocumentName: effectiveJobName,
            ClientName: "Desktop Host",
            PdfStream: ctx.Request.Body,
            ContentLength: length,
            Options: printOptions,
            WaitForDispatch: true),
        ctx.RequestAborted);

    return result.Success ? Results.Ok(result) : Results.BadRequest(result);
});

// 7. Interactive Startup Banner
var certSha = app.Services.GetRequiredService<ICertificateService>().GetCertificateSha256();
var vaultService = app.Services.GetRequiredService<ITokenVault>();

app.Logger.LogInformation(">>> PAIRING CODE: {Code} <<<", vaultService.PairingCode);

if (Environment.UserInteractive)
{
    Console.ForegroundColor = ConsoleColor.Cyan;
    Console.WriteLine("==========================================================");
    Console.WriteLine(" UNIVERSAL PRINT - WINDOWS AGENT (.NET 10 LTS)");
    Console.WriteLine("==========================================================");
    Console.ResetColor();
    Console.WriteLine($" HTTPS Port:        {agentOptions.Port}");
    Console.WriteLine($" Discovery Port:   {agentOptions.DiscoveryPort} (UDP)");
    Console.WriteLine($" Cert SHA-256:      {certSha}");
    Console.WriteLine();
    Console.ForegroundColor = ConsoleColor.Green;
    Console.WriteLine($" >>> PAIRING CODE:  {vaultService.PairingCode} <<<");
    Console.ResetColor();
    Console.WriteLine(" Enter this 8-digit code in the Universal Print mobile app.");
    Console.WriteLine("==========================================================");
}

app.Run();
