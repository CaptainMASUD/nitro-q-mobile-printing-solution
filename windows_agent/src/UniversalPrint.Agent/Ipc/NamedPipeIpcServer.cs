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
    private readonly IPrintService _printService;
    private readonly ICertificateService _certs;
    private readonly AgentOptions _options;
    private readonly ILogger<NamedPipeIpcServer> _logger;

    public NamedPipeIpcServer(
        ITokenVault vault,
        IPrintService printService,
        ICertificateService certs,
        IOptions<AgentOptions> options,
        ILogger<NamedPipeIpcServer> logger)
    {
        _vault = vault;
        _printService = printService;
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
                var devices = _vault.GetPairedDevices();
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(devices));

            case IpcActions.GetJobs:
                var historyFile = Path.Combine(_options.GetDataPath(), AgentConstants.PrintHistoryFileName);
                var jobs = new List<PrintJobRecord>();
                if (File.Exists(historyFile))
                {
                    try
                    {
                        var json = await File.ReadAllTextAsync(historyFile, ct);
                        jobs = JsonSerializer.Deserialize<List<PrintJobRecord>>(json) ?? [];
                    }
                    catch { }
                }
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(jobs));

            // ==========================================
            // PRIVILEGED ACTIONS (Require Administrator)
            // ==========================================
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
                var revoked = _vault.RevokeDevice(req.Parameter);
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = revoked, deviceId = req.Parameter }));

            case IpcActions.ClearJobs:
                if (!IsClientAdministrator(pipeServer))
                {
                    return IpcResponse.Fail(req.Id, "AccessDenied", "This administrative action requires Windows administrator privileges.");
                }
                var file = Path.Combine(_options.GetDataPath(), AgentConstants.PrintHistoryFileName);
                if (File.Exists(file))
                {
                    try { File.Delete(file); } catch { }
                }
                return IpcResponse.Ok(req.Id, JsonSerializer.Serialize(new { success = true }));

            default:
                return IpcResponse.Fail(req.Id, "UnknownAction", $"Action '{req.Action}' is not supported.");
        }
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
