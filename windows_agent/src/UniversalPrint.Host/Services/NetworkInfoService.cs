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
        // Prefer standard private LAN IPs (192.168.*, 10.*, 172.16-31.*)
        var lanIp = ips.FirstOrDefault(ip => ip.StartsWith("192.168.") || ip.StartsWith("10."));
        return lanIp ?? ips.FirstOrDefault() ?? "127.0.0.1";
    }

    private static List<string> GetAllIPv4Addresses()
    {
        var list = new List<string>();
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up) continue;
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;

                var ipProps = ni.GetIPProperties();
                foreach (var addr in ipProps.UnicastAddresses)
                {
                    if (addr.Address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(addr.Address))
                    {
                        var ipStr = addr.Address.ToString();
                        if (!list.Contains(ipStr))
                        {
                            list.Add(ipStr);
                        }
                    }
                }
            }
        }
        catch
        {
            // fallback
        }

        if (list.Count == 0)
        {
            list.Add("127.0.0.1");
        }

        return list;
    }
}
