using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public class NetworkAdapterSummary
{
    public string Name { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string IpAddress { get; set; } = string.Empty;
    public string AdapterType { get; set; } = "Network";
    public bool HasGateway { get; set; }
    public bool IsVirtual { get; set; }
    public bool IsPreferred { get; set; }
    public int Priority { get; set; }
}

public interface INetworkInfoService
{
    HostConnectionInfo GetConnectionInfo(int httpsPort = 9123, int discoveryPort = 9124);
    string GetPreferredIp();
    List<NetworkAdapterSummary> GetAdapters();
}

public class NetworkInfoService : INetworkInfoService
{
    private static readonly string[] VirtualAdapterKeywords =
    [
        "virtual", "vethernet", "hyper-v", "wsl", "vmware",
        "virtualbox", "docker", "loopback", "tunnel", "teredo", "isatap"
    ];

    public HostConnectionInfo GetConnectionInfo(int httpsPort = 9123, int discoveryPort = 9124)
    {
        var ips = GetAllIPv4Addresses();
        return new HostConnectionInfo
        {
            MachineName = Environment.MachineName,
            OsVersion = Environment.OSVersion.VersionString,
            HttpsPort = httpsPort,
            DiscoveryPort = discoveryPort,
            IpAddresses = ips
        };
    }

    public string GetPreferredIp()
    {
        var ips = GetAllIPv4Addresses();
        var lanIp = ips.FirstOrDefault(ip =>
            ip.StartsWith("192.168.") || ip.StartsWith("10.") || IsRfc1918172(ip));
        return lanIp ?? ips.FirstOrDefault() ?? "127.0.0.1";
    }

    public List<NetworkAdapterSummary> GetAdapters()
    {
        var preferred = GetPreferredIp();
        var results = new List<NetworkAdapterSummary>();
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

                var ipProps = ni.GetIPProperties();
                var hasGateway = ipProps.GatewayAddresses.Any(g =>
                    g.Address.AddressFamily == AddressFamily.InterNetwork &&
                    !IPAddress.IsLoopback(g.Address) &&
                    !g.Address.Equals(IPAddress.Any));
                var isVirtual = IsVirtualAdapter(ni);
                var isWireless = ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211;
                var isEthernet = ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet;
                var isHotspot = ni.Description.Contains("Wi-Fi Direct", StringComparison.OrdinalIgnoreCase) ||
                                ni.Name.Contains("Local Area Connection*", StringComparison.OrdinalIgnoreCase);

                var typeLabel = isHotspot
                    ? "Mobile Hotspot"
                    : isWireless
                        ? "Wi-Fi"
                        : isEthernet
                            ? "Ethernet"
                            : "Network";

                foreach (var addr in ipProps.UnicastAddresses)
                {
                    if (addr.Address.AddressFamily != AddressFamily.InterNetwork ||
                        IPAddress.IsLoopback(addr.Address))
                    {
                        continue;
                    }

                    var ipStr = addr.Address.ToString();
                    if (ipStr.StartsWith("169.254.")) continue;

                    int priority = 10;
                    if (!isVirtual && (isWireless || isEthernet) && hasGateway) priority = 0;
                    else if (!isVirtual && hasGateway) priority = 1;
                    else if (!isVirtual && (isWireless || isEthernet)) priority = 2;
                    else if (!isVirtual) priority = 3;
                    else if (hasGateway) priority = 4;

                    if (!results.Any(r => r.IpAddress == ipStr))
                    {
                        results.Add(new NetworkAdapterSummary
                        {
                            Name = ni.Name,
                            Description = ni.Description,
                            IpAddress = ipStr,
                            AdapterType = typeLabel,
                            HasGateway = hasGateway,
                            IsVirtual = isVirtual,
                            IsPreferred = string.Equals(ipStr, preferred, StringComparison.OrdinalIgnoreCase),
                            Priority = priority
                        });
                    }
                }
            }
        }
        catch
        {
            // fallback
        }

        var ordered = results.OrderBy(r => r.Priority).ThenBy(r => r.Name).ToList();
        if (ordered.Count == 0)
        {
            ordered.Add(new NetworkAdapterSummary
            {
                Name = "Loopback",
                Description = "LocalHost Fallback",
                IpAddress = "127.0.0.1",
                AdapterType = "Loopback",
                HasGateway = false,
                IsVirtual = false,
                IsPreferred = true,
                Priority = 99
            });
        }
        return ordered;
    }

    private static bool IsRfc1918172(string ip)
    {
        if (!ip.StartsWith("172.")) return false;
        var parts = ip.Split('.');
        return parts.Length >= 2 && int.TryParse(parts[1], out var second) && second >= 16 && second <= 31;
    }

    private static bool IsVirtualAdapter(NetworkInterface ni)
    {
        var text = $"{ni.Name} {ni.Description}";
        return VirtualAdapterKeywords.Any(k => text.Contains(k, StringComparison.OrdinalIgnoreCase));
    }

    private static List<string> GetAllIPv4Addresses()
    {
        var candidates = new List<(string Ip, int Priority)>();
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

                var ipProps = ni.GetIPProperties();
                var hasGateway = ipProps.GatewayAddresses.Any(g =>
                    g.Address.AddressFamily == AddressFamily.InterNetwork &&
                    !IPAddress.IsLoopback(g.Address) &&
                    !g.Address.Equals(IPAddress.Any));
                var isVirtual = IsVirtualAdapter(ni);
                var isPhysicalLan = ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ||
                                    ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet;

                foreach (var addr in ipProps.UnicastAddresses)
                {
                    if (addr.Address.AddressFamily != AddressFamily.InterNetwork ||
                        IPAddress.IsLoopback(addr.Address))
                    {
                        continue;
                    }

                    var ipStr = addr.Address.ToString();
                    if (ipStr.StartsWith("169.254.")) continue; // skip APIPA link-local if real LAN exists

                    int priority = 10;
                    if (!isVirtual && isPhysicalLan && hasGateway) priority = 0;
                    else if (!isVirtual && hasGateway) priority = 1;
                    else if (!isVirtual && isPhysicalLan) priority = 2;
                    else if (!isVirtual) priority = 3;
                    else if (hasGateway) priority = 4;

                    if (!candidates.Any(c => c.Ip == ipStr))
                    {
                        candidates.Add((ipStr, priority));
                    }
                }
            }
        }
        catch
        {
            // fallback
        }

        var ordered = candidates
            .OrderBy(c => c.Priority)
            .Select(c => c.Ip)
            .ToList();

        if (ordered.Count == 0)
        {
            ordered.Add("127.0.0.1");
        }

        return ordered;
    }
}
