using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Security;

namespace UniversalPrint.Agent.Discovery;

public class UdpDiscoveryBroadcaster : BackgroundService
{
    private static readonly IPAddress MulticastGroup = IPAddress.Parse("239.255.91.23");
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

        _logger.LogInformation("Starting UDP Discovery listener & broadcaster on port {DiscoveryPort}...", _options.DiscoveryPort);

        UdpClient? listener = null;
        try
        {
            listener = new UdpClient(AddressFamily.InterNetwork);
            listener.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            listener.Client.Bind(new IPEndPoint(IPAddress.Any, _options.DiscoveryPort));
            listener.EnableBroadcast = true;
            TryJoinMulticastGroups(listener);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Could not bind UDP discovery listener on port {DiscoveryPort}; falling back to broadcast-only mode.", _options.DiscoveryPort);
            listener?.Dispose();
            listener = null;
        }

        try
        {
            var listenTask = listener != null
                ? ListenForDiscoveryQueriesAsync(listener, stoppingToken)
                : Task.CompletedTask;
            var broadcastTask = BroadcastBeaconsAsync(stoppingToken);

            await Task.WhenAll(listenTask, broadcastTask);
        }
        finally
        {
            listener?.Dispose();
            _logger.LogInformation("UDP Discovery Broadcaster stopped.");
        }
    }

    private async Task ListenForDiscoveryQueriesAsync(UdpClient listener, CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var result = await listener.ReceiveAsync(stoppingToken);
                var message = Encoding.UTF8.GetString(result.Buffer).Trim();
                if (!string.Equals(message, "UP_DISCOVER_V1", StringComparison.Ordinal))
                {
                    continue;
                }

                var jsonBytes = BuildJsonDiscoveryPayload();
                await listener.SendAsync(jsonBytes, result.RemoteEndPoint, stoppingToken);
                _logger.LogDebug("Responded to UP_DISCOVER_V1 query from {RemoteEndpoint}", result.RemoteEndPoint);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException ex)
            {
                _logger.LogDebug(ex, "UDP discovery listener socket exception.");
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Unexpected error in UDP discovery listener.");
            }
        }
    }

    private async Task BroadcastBeaconsAsync(CancellationToken stoppingToken)
    {
        var machineName = Environment.MachineName;
        var os = Environment.OSVersion.VersionString;
        var port = _options.Port;
        var globalBroadcast = new IPEndPoint(IPAddress.Broadcast, _options.DiscoveryPort);
        var multicastEndpoint = new IPEndPoint(MulticastGroup, _options.DiscoveryPort);

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var fingerprint = _certificateService.GetCertificateSha256();
                var payload = $"UPD-V2|{machineName}|{os}|{port}|{fingerprint}";
                var bytes = Encoding.UTF8.GetBytes(payload);

                var interfaces = GetActiveBroadcastInterfaces();
                if (interfaces.Count == 0)
                {
                    using var fallback = new UdpClient();
                    fallback.EnableBroadcast = true;
                    await fallback.SendAsync(bytes, bytes.Length, globalBroadcast);
                }
                else
                {
                    foreach (var (localIp, subnetBroadcast) in interfaces)
                    {
                        try
                        {
                            using var nicClient = new UdpClient(new IPEndPoint(localIp, 0));
                            nicClient.EnableBroadcast = true;
                            await nicClient.SendAsync(
                                bytes,
                                bytes.Length,
                                new IPEndPoint(subnetBroadcast, _options.DiscoveryPort));
                            await nicClient.SendAsync(bytes, bytes.Length, globalBroadcast);
                            try
                            {
                                await nicClient.SendAsync(bytes, bytes.Length, multicastEndpoint);
                            }
                            catch
                            {
                                // Multicast may fail on adapters without multicast routing (e.g. Hotspot)
                            }
                        }
                        catch
                        {
                            // Individual adapter may be transitioning
                        }
                    }
                }

                _logger.LogTrace("Broadcasted UDP beacon on {Count} interface(s): {Payload}", interfaces.Count, payload);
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
    }

    public static List<string> GetActiveLocalIPv4s()
    {
        var ips = new List<string>();
        foreach (var (localIp, _) in GetActiveBroadcastInterfaces())
        {
            var s = localIp.ToString();
            if (!ips.Contains(s, StringComparer.OrdinalIgnoreCase))
            {
                ips.Add(s);
            }
        }
        return ips;
    }

    private static List<(IPAddress LocalIp, IPAddress DirectedBroadcast)> GetActiveBroadcastInterfaces()
    {
        var results = new List<(IPAddress, IPAddress)>();
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up) continue;
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                    ni.NetworkInterfaceType == NetworkInterfaceType.Tunnel)
                {
                    continue;
                }

                foreach (var ua in ni.GetIPProperties().UnicastAddresses)
                {
                    if (ua.Address.AddressFamily != AddressFamily.InterNetwork ||
                        IPAddress.IsLoopback(ua.Address))
                    {
                        continue;
                    }

                    var ipBytes = ua.Address.GetAddressBytes();
                    if (ipBytes[0] == 169 && ipBytes[1] == 254) continue; // skip APIPA

                    var maskBytes = ua.IPv4Mask?.GetAddressBytes();
                    IPAddress directed;
                    if (maskBytes is { Length: 4 } && !maskBytes.All(b => b == 0))
                    {
                        var bcast = new byte[4];
                        for (int i = 0; i < 4; i++)
                        {
                            bcast[i] = (byte)(ipBytes[i] | ~maskBytes[i]);
                        }
                        directed = new IPAddress(bcast);
                    }
                    else
                    {
                        directed = IPAddress.Broadcast;
                    }

                    results.Add((ua.Address, directed));
                }
            }
        }
        catch
        {
            // ignore adapter enumeration failures
        }
        return results;
    }

    public byte[] BuildJsonDiscoveryPayload()
    {
        var payload = new
        {
            service = "UniversalPrintConnector",
            version = "2.0.0",
            hostname = Environment.MachineName,
            machineName = Environment.MachineName,
            os = Environment.OSVersion.VersionString,
            port = _options.Port,
            secure = true,
            requiresPairing = true,
            certificateSha256 = _certificateService.GetCertificateSha256(),
            ipAddresses = GetActiveLocalIPv4s()
        };
        return JsonSerializer.SerializeToUtf8Bytes(payload);
    }

    private void TryJoinMulticastGroups(UdpClient listener)
    {
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up || !ni.SupportsMulticast)
                {
                    continue;
                }

                var ipv4Props = ni.GetIPProperties().UnicastAddresses
                    .FirstOrDefault(u => u.Address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(u.Address));
                if (ipv4Props == null)
                {
                    continue;
                }

                try
                {
                    listener.JoinMulticastGroup(MulticastGroup, ipv4Props.Address);
                }
                catch
                {
                    // Ignore virtual or non-multicast adapters
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not enumerate interfaces for multicast discovery join.");
        }
    }
}
