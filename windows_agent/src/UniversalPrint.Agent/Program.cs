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
builder.Services.AddSingleton<IPrintService, WindowsPrintService>();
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

// 5. Auth Helper
bool AuthenticateRequest(HttpContext ctx, ITokenVault vault, out PairedDevice? device)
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

    return vault.ValidateToken(token, out device);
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
        CertificateSha256 = certs.GetCertificateSha256()
    });
});

// POST /pair
app.MapPost("/pair", (HttpContext ctx, ITokenVault vault) =>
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
        return Results.Json(new PairResponse
        {
            Success = false,
            Paired = false,
            Error = error
        }, statusCode: StatusCodes.Status401Unauthorized);
    }

    return Results.Ok(new PairResponse
    {
        Success = true,
        Paired = true,
        AuthToken = authToken,
        DeviceId = deviceId,
        Message = $"Device successfully paired with {Environment.MachineName}."
    });
});

// GET /health
app.MapGet("/health", async (HttpContext ctx, ITokenVault vault, IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out var device))
    {
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var spoolerRunning = await printService.IsSpoolerServiceRunningAsync();
    var printers = await printService.GetPrintersAsync();

    return Results.Ok(new HealthResponse
    {
        Status = spoolerRunning ? "healthy" : "degraded",
        Version = "2.0.0",
        Authenticated = true,
        MachineName = Environment.MachineName,
        SpoolerService = spoolerRunning ? "Running" : "Stopped",
        ActiveJobs = 0,
        PrinterCount = printers.Count,
        Timestamp = DateTime.UtcNow.ToString("o")
    });
});

// GET /printers
app.MapGet("/printers", async (HttpContext ctx, ITokenVault vault, IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out var device))
    {
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var printers = await printService.GetPrintersAsync();
    return Results.Ok(new PrintersResponse
    {
        Printers = printers
    });
});

// GET /status
app.MapGet("/status", async (HttpContext ctx, string? printer, ITokenVault vault, IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out var device))
    {
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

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

// GET /jobs/{jobId} - Live spooler job progress for paired mobile clients
app.MapGet("/jobs/{jobId:int}", async (HttpContext ctx, int jobId, string? printer, ITokenVault vault, IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out _))
    {
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var effectivePrinter = printer?.Trim();
    var docName = string.Empty;
    try
    {
        var historyFile = Path.Combine(agentOptions.GetDataPath(), AgentConstants.PrintHistoryFileName);
        if (File.Exists(historyFile))
        {
            var existingJson = File.ReadAllText(historyFile);
            var jobs = System.Text.Json.JsonSerializer.Deserialize<List<PrintJobRecord>>(existingJson) ?? [];
            var match = jobs.FirstOrDefault(j => j.JobId == jobId &&
                (string.IsNullOrWhiteSpace(effectivePrinter) ||
                 string.Equals(j.PrinterName, effectivePrinter, StringComparison.OrdinalIgnoreCase)));
            if (match != null)
            {
                if (string.IsNullOrWhiteSpace(effectivePrinter))
                {
                    effectivePrinter = match.PrinterName;
                }
                docName = match.DocumentName;
            }
        }
    }
    catch
    {
    }

    if (string.IsNullOrWhiteSpace(effectivePrinter))
    {
        return Results.NotFound(new { error = $"Printer for job #{jobId} could not be determined." });
    }

    var jobStatus = await printService.GetJobStatusAsync(effectivePrinter, jobId, ctx.RequestAborted);
    if (string.IsNullOrWhiteSpace(jobStatus.DocumentName) && !string.IsNullOrWhiteSpace(docName))
    {
        jobStatus.DocumentName = docName;
    }

    return Results.Ok(jobStatus);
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
    ITokenVault vault,
    IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out var device))
    {
        return Results.Json(new { error = "Unauthorized: invalid or missing device auth token" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    if (string.IsNullOrWhiteSpace(printer))
    {
        return Results.BadRequest(new PrintJobResponse
        {
            Success = false,
            Error = "Missing required query parameter: printer."
        });
    }

    var printOptions = new AgentPrintOptions
    {
        Copies = copies ?? 1,
        PageRange = pageRange,
        Orientation = orientation,
        PaperSize = paperSize,
        FitToPage = fitToPage ?? true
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

    var result = await printService.PrintPdfAsync(printer, effectiveJobName, ctx.Request.Body, length, printOptions, ctx.RequestAborted);

    // Record into history.json
    try
    {
        var historyFile = Path.Combine(agentOptions.GetDataPath(), AgentConstants.PrintHistoryFileName);
        var jobs = new List<PrintJobRecord>();
        if (File.Exists(historyFile))
        {
            var existingJson = File.ReadAllText(historyFile);
            jobs = System.Text.Json.JsonSerializer.Deserialize<List<PrintJobRecord>>(existingJson) ?? [];
        }
        jobs.Insert(0, new PrintJobRecord
        {
            JobId = result.JobId ?? 0,
            DocumentName = effectiveJobName,
            PrinterName = printer,
            ClientName = device?.DeviceName ?? "Mobile Client",
            SizeBytes = length,
            Status = result.Success ? "Completed" : "Failed",
            Verified = result.Verified,
            ErrorMessage = result.Error
        });
        if (jobs.Count > 200) jobs = jobs.Take(200).ToList();
        File.WriteAllText(historyFile, System.Text.Json.JsonSerializer.Serialize(jobs, new System.Text.Json.JsonSerializerOptions { WriteIndented = true }));
    }
    catch (Exception ex)
    {
        app.Logger.LogDebug(ex, "Could not record print job to history.");
    }

    if (!result.Success)
    {
        return Results.BadRequest(result);
    }

    return Results.Ok(result);
});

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

admin.MapPost("/devices/revoke", (HttpContext ctx, string? deviceId, ITokenVault vault) =>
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
    return Results.Ok(new { success = removed, deviceId });
});

admin.MapGet("/jobs", (HttpContext ctx, ITokenVault vault, Microsoft.Extensions.Options.IOptions<UniversalPrint.Agent.Configuration.AgentOptions> options) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var historyFile = Path.Combine(options.Value.GetDataPath(), AgentConstants.PrintHistoryFileName);
    if (!File.Exists(historyFile))
    {
        return Results.Ok(new List<PrintJobRecord>());
    }

    try
    {
        var json = File.ReadAllText(historyFile);
        var jobs = System.Text.Json.JsonSerializer.Deserialize<List<PrintJobRecord>>(json) ?? [];
        return Results.Ok(jobs);
    }
    catch
    {
        return Results.Ok(new List<PrintJobRecord>());
    }
});

admin.MapPost("/jobs/clear", (HttpContext ctx, ITokenVault vault, Microsoft.Extensions.Options.IOptions<UniversalPrint.Agent.Configuration.AgentOptions> options) =>
{
    if (!AuthenticateAdminRequest(ctx, vault))
    {
        return Results.Json(new { error = "Unauthorized: Admin management access requires valid local loopback authorization." }, statusCode: StatusCodes.Status401Unauthorized);
    }

    var historyFile = Path.Combine(options.Value.GetDataPath(), AgentConstants.PrintHistoryFileName);
    try
    {
        if (File.Exists(historyFile))
        {
            File.Delete(historyFile);
        }
    }
    catch { }
    return Results.Ok(new { success = true });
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
