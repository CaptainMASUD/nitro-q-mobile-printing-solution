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
    if (!AuthenticateRequest(ctx, vault, out _))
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
    if (!AuthenticateRequest(ctx, vault, out _))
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
    if (!AuthenticateRequest(ctx, vault, out _))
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

// POST /print
app.MapPost("/print", async (HttpContext ctx, string? printer, string? jobName, ITokenVault vault, IPrintService printService) =>
{
    if (!AuthenticateRequest(ctx, vault, out _))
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

    var effectiveJobName = string.IsNullOrWhiteSpace(jobName) ? "Mobile Document" : jobName.Trim();
    var length = ctx.Request.ContentLength ?? 0;

    var result = await printService.PrintPdfAsync(printer, effectiveJobName, ctx.Request.Body, length, ctx.RequestAborted);

    if (!result.Success)
    {
        return Results.BadRequest(result);
    }

    return Results.Ok(result);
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
