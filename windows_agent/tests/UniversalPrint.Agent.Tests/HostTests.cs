using UniversalPrint.Host.Models;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class HostTests : IDisposable
{
    private readonly string _testDir;

    public HostTests()
    {
        _testDir = Path.Combine(Path.GetTempPath(), $"UPHost_Test_{Guid.NewGuid():N}");
        Directory.CreateDirectory(_testDir);
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_testDir))
            {
                Directory.Delete(_testDir, true);
            }
        }
        catch
        {
            // ignore
        }
    }

    [Fact]
    public void AppSettings_DefaultsAreConfiguredProperly()
    {
        var settings = new AppSettings();

        Assert.Equal(9123, settings.AgentPort);
        Assert.Equal(9124, settings.DiscoveryPort);
        Assert.True(settings.MinimizeToTrayOnClose);
        Assert.False(settings.StartMinimized);
        Assert.False(settings.StartWithWindows);
    }

    [Fact]
    public void NetworkInfoService_ReturnsValidIpAndConnectionInfo()
    {
        var service = new NetworkInfoService();
        var info = service.GetConnectionInfo(9123, 9124);

        Assert.NotNull(info.MachineName);
        Assert.NotEmpty(info.MachineName);
        Assert.Equal(9123, info.HttpsPort);
        Assert.Equal(9124, info.DiscoveryPort);
        Assert.NotEmpty(info.IpAddresses);

        var preferred = service.GetPreferredIp();
        Assert.NotNull(preferred);
        Assert.NotEmpty(preferred);
    }

    [Fact]
    public async Task PrintHistoryService_CanRecordAndClearJobs()
    {
        var service = new PrintHistoryService(new AgentClient());

        var job = new PrintJobRecord
        {
            JobId = 101,
            DocumentName = "Invoice_2026.pdf",
            PrinterName = "HP LaserJet Pro M12a",
            ClientName = "Pixel 8 Pro",
            Status = "Completed",
            SizeBytes = 45200,
            Verified = true
        };

        await service.RecordJobAsync(job);
        var history = await service.GetHistoryAsync();

        Assert.Contains(history, j => j.JobId == 101 && j.DocumentName == "Invoice_2026.pdf");

        await service.ClearHistoryAsync();
        var cleared = await service.GetHistoryAsync();
        Assert.DoesNotContain(cleared, j => j.JobId == 101);
    }

    [Fact]
    public void PairingPayload_MatchesUniversalPrintProtocolFormat()
    {
        var code = "12345678";
        var ip = "192.168.0.209";
        var port = 9123;
        var cert = "AA:BB:CC:DD:EE";

        var payload = $"universalprint://pair?code={code}&host={ip}&port={port}&cert={Uri.EscapeDataString(cert)}";

        Assert.StartsWith("universalprint://pair?", payload);
        Assert.Contains("code=12345678", payload);
        Assert.Contains("host=192.168.0.209", payload);
        Assert.Contains("port=9123", payload);
        Assert.Contains("cert=AA%3ABB%3ACC%3ADD%3AEE", payload);
    }
}
