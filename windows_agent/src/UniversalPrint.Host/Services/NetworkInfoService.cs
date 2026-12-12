using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public interface INetworkInfoService
{
    HostConnectionInfo GetConnectionInfo(int httpsPort = 9123, int discoveryPort = 9124);
    string GetPreferredIp();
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
