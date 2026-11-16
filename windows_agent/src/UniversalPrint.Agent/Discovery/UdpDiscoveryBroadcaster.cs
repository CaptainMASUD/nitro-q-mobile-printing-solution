using System.Net;
using System.Net.Sockets;
using System.Text;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Security;

namespace UniversalPrint.Agent.Discovery;

public class UdpDiscoveryBroadcaster : BackgroundService
{
    private readonly AgentOptions _options;
    private readonly ICertificateService _certificateService;
    private readonly ILogger<UdpDiscoveryBroadcaster> _logger;

    public UdpDiscoveryBroadcaster(
        IOptions<AgentOptions> options,
        ICertificateService certificateService,
        ILogger<UdpDiscoveryBroadcaster> logger)
    {
        _options = options.Value;
        _certificateService = certificateService;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!_options.EnableDiscovery)
        {
            _logger.LogInformation("UDP Discovery beacon is disabled in configuration.");
            return;
        }

        var machineName = Environment.MachineName;
        var os = Environment.OSVersion.VersionString;
        var port = _options.Port;
        var targetEndpoint = new IPEndPoint(IPAddress.Broadcast, _options.DiscoveryPort);

        _logger.LogInformation("Starting UDP Discovery Broadcaster on port {DiscoveryPort} (Interval: 3s)...", _options.DiscoveryPort);

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var fingerprint = _certificateService.GetCertificateSha256();
                var payload = $"UPD-V2|{machineName}|{os}|{port}|{fingerprint}";
                var bytes = Encoding.UTF8.GetBytes(payload);

                using var client = new UdpClient();
                client.EnableBroadcast = true;
                await client.SendAsync(bytes, bytes.Length, targetEndpoint);

                _logger.LogTrace("Broadcasted UDP beacon: {Payload}", payload);
            }
            catch (SocketException ex)
            {
                _logger.LogDebug(ex, "UDP broadcast socket exception (network interface may be transitioning).");
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Failed to send UDP discovery beacon.");
            }

            try
            {
                await Task.Delay(TimeSpan.FromSeconds(3), stoppingToken);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }

        _logger.LogInformation("UDP Discovery Broadcaster stopped.");
    }
}
