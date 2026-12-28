using System.Collections.Concurrent;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class PeerHostTests : IDisposable
{
    private readonly string _tempDir;

    public PeerHostTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"NitroQ_PeerHostTest_{Guid.NewGuid():N}");
        Directory.CreateDirectory(_tempDir);
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_tempDir)) Directory.Delete(_tempDir, true);
        }
        catch { }
    }

    [Fact]
    public void PeerHostLinkParser_ParsesUniversalPrintAndNitroQLinks()
    {
        var ok = PeerHostLinkParser.TryParsePairingLink(
            "universalprint://pair?code=48269031&host=192.168.15.12&port=9123&cert=AA%3ABB%3ACC%3ADD",
            out var host,
            out var port,
            out var code,
            out var cert);

        Assert.True(ok);
        Assert.Equal("192.168.15.12", host);
        Assert.Equal(9123, port);
        Assert.Equal("48269031", code);
        Assert.Equal("AABBCCDD", PeerHostLinkParser.NormalizeFingerprint(cert));
    }

    [Fact]
    public async Task PeerHostService_PairsSyncsAndPrintsViaPinnedHttps()
    {
        const string serverCert = "11223344556677889900AABBCCDDEEFF11223344556677889900AABBCCDDEEFF";
        string? capturedPrintPrinter = null;
        string? capturedAuthHeader = null;
        byte[]? capturedPdfBody = null;

        var handler = new StubHttpMessageHandler(async req =>
        {
            var path = req.RequestUri!.AbsolutePath;
            if (path == "/discover")
            {
                return JsonReply(HttpStatusCode.OK, new DiscoveryResponse
                {
                    MachineName = "OFFICE-SERVER",
                    CertificateSha256 = serverCert,
                    IpAddresses = ["192.168.15.12"]
                });
            }

            if (path == "/pair")
            {
                var pin = req.Headers.GetValues("X-Pairing-Code").FirstOrDefault();
                if (pin != "48269031")
                {
                    return JsonReply(HttpStatusCode.Unauthorized, new PairResponse
                    {
                        Success = false,
                        Error = "Invalid pairing PIN."
                    });
                }
                return JsonReply(HttpStatusCode.OK, new PairResponse
                {
                    Success = true,
                    Paired = true,
                    AuthToken = "secret-peer-token-123",
                    DeviceId = req.Headers.GetValues("X-Device-Id").FirstOrDefault()
                });
            }

            if (path == "/printers")
            {
                Assert.Equal("secret-peer-token-123", req.Headers.GetValues("X-Print-Auth").FirstOrDefault());
                return JsonReply(HttpStatusCode.OK, new PrintersResponse
                {
                    Printers =
                    [
                        new PrinterInfo
                        {
                            Name = "HP LaserJet Pro M12a",
                            DriverName = "HP LaserJet Pro M12a",
                            PortName = "USB001",
                            Status = "Normal",
                            IsOnline = true,
                            PrinterType = "USB"
                        }
                    ]
                });
            }

            if (path == "/print")
            {
                capturedAuthHeader = req.Headers.GetValues("X-Print-Auth").FirstOrDefault();
                var query = System.Web.HttpUtility.ParseQueryString(req.RequestUri.Query);
                capturedPrintPrinter = query["printer"] ?? string.Empty;
                capturedPdfBody = await req.Content!.ReadAsByteArrayAsync();
                return JsonReply(HttpStatusCode.OK, new PrintJobResponse
                {
                    Success = true,
                    JobId = 77,
                    Printer = capturedPrintPrinter,
                    Status = "SentToPrinter",
                    Message = "Printed via OFFICE-SERVER.",
                    Verified = true
                });
            }

            return new HttpResponseMessage(HttpStatusCode.NotFound);
        });

        var svc = new PeerHostService(
            storageDirectory: _tempDir,
            localCertGetter: () => "FFFFFFFF",
            httpClientFactory: expectedCert =>
            {
                Assert.Equal(serverCert, expectedCert);
                return new HttpClient(handler, disposeHandler: false);
            });

        var (ok, summary, err) = await svc.ConnectPeerHostAsync("192.168.15.12", "4826 9031", 9123, serverCert);
        Assert.True(ok, err);
        Assert.NotNull(summary);
        Assert.Equal("OFFICE-SERVER", summary!.MachineName);
        Assert.Equal(1, summary.PrinterCount);

        // Persisted securely (raw token is not stored in plaintext in peer_hosts.json)
        var rawFile = await File.ReadAllTextAsync(Path.Combine(_tempDir, "peer_hosts.json"));
        Assert.DoesNotContain("secret-peer-token-123", rawFile);

        var synced = await svc.GetSyncedPeerPrintersAsync(forceRefresh: true);
        var remotePrinter = Assert.Single(synced);
        Assert.True(remotePrinter.IsRemoteHostPrinter);
        Assert.Equal("OFFICE-SERVER", remotePrinter.RemoteHostName);
        Assert.Equal("HP LaserJet Pro M12a", remotePrinter.RemotePrinterName);

        // Print PDF remotely
        var pdfBytes = PeerHostService.BuildMinimalTestPdfBytes("HP LaserJet Pro M12a");
        var printRes = await svc.SubmitRemotePrintJobAsync(
            summary.HostId,
            "HP LaserJet Pro M12a",
            "Order_01.pdf",
            pdfBytes,
            copies: 2);

        Assert.True(printRes.Success);
        Assert.Equal(77, printRes.JobId);
        Assert.Equal("secret-peer-token-123", capturedAuthHeader);
        Assert.Equal("HP LaserJet Pro M12a", capturedPrintPrinter);
        Assert.Equal(pdfBytes, capturedPdfBody);
    }

    [Fact]
    public async Task PeerHostService_RoamsToAlternateIp_WhenPrimaryIpFails()
    {
        const string serverCert = "AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899";
        var primaryFailing = false;

        var handler = new StubHttpMessageHandler(req =>
        {
            var host = req.RequestUri!.Host;
            if (primaryFailing && host == "192.168.1.10")
            {
                throw new HttpRequestException("Old IP unreachable.");
            }

            if (req.RequestUri.AbsolutePath == "/discover")
            {
                return JsonReply(HttpStatusCode.OK, new DiscoveryResponse
                {
                    MachineName = "ROAM-PC",
                    CertificateSha256 = serverCert,
                    IpAddresses = ["192.168.1.10", "192.168.137.1"]
                });
            }
            if (req.RequestUri.AbsolutePath == "/pair")
            {
                return JsonReply(HttpStatusCode.OK, new PairResponse
                {
                    Success = true,
                    Paired = true,
                    AuthToken = "roam-token"
                });
            }
            if (req.RequestUri.AbsolutePath == "/printers")
            {
                return JsonReply(HttpStatusCode.OK, new PrintersResponse
                {
                    Printers =
                    [
                        new PrinterInfo { Name = "Canon G3010", IsOnline = true }
                    ]
                });
            }
            return new HttpResponseMessage(HttpStatusCode.NotFound);
        });

        var svc = new PeerHostService(
            storageDirectory: _tempDir,
            localCertGetter: () => "OTHER",
            httpClientFactory: _ => new HttpClient(handler, disposeHandler: false));

        var (ok, _, err) = await svc.ConnectPeerHostAsync("192.168.1.10", "11223344", 9123, serverCert);
        Assert.True(ok, err);

        // Simulate primary IP going offline while hotspot IP 192.168.137.1 stays reachable
        primaryFailing = true;
        var synced = await svc.GetSyncedPeerPrintersAsync(forceRefresh: true);
        var printer = Assert.Single(synced);
        Assert.True(printer.IsOnline);
        Assert.Equal("192.168.137.1", printer.RemoteHostIp);
    }

    [Fact]
    public void PeerHostService_ParseDiscoveryMessage_HandlesUpdV2AndJsonAndIgnoresSelf()
    {
        var map = new ConcurrentDictionary<string, DiscoveredNitroQHost>(StringComparer.OrdinalIgnoreCase);
        var ownIps = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "192.168.1.50" };
        const string ownCert = "0000000000000000";

        PeerHostService.ParseDiscoveryMessage(
            "UPD-V2|SELF-PC|Windows 11|9123|00:00:00:00:00:00:00:00",
            "192.168.1.99",
            map,
            ownIps,
            ownCert);
        Assert.Empty(map);

        PeerHostService.ParseDiscoveryMessage(
            "{\"machineName\":\"RECEPTION-PC\",\"os\":\"Windows 11\",\"port\":9123,\"certificateSha256\":\"AA:BB:CC:DD\",\"ipAddresses\":[\"192.168.1.77\"]}",
            "192.168.1.77",
            map,
            ownIps,
            ownCert);

        var discovered = Assert.Single(map.Values);
        Assert.Equal("RECEPTION-PC", discovered.MachineName);
        Assert.Equal("192.168.1.77", discovered.PrimaryIp);
        Assert.Equal("AABBCCDD", discovered.CertificateSha256);
    }

    private static HttpResponseMessage JsonReply<T>(HttpStatusCode code, T payload) => new(code)
    {
        Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json")
    };

    private sealed class StubHttpMessageHandler(
        Func<HttpRequestMessage, Task<HttpResponseMessage>> handler) : HttpMessageHandler
    {
        public StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> syncHandler)
            : this(req => Task.FromResult(syncHandler(req)))
        {
        }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            handler(request);
    }
}
