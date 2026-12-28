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
        var tempDir = Path.Combine(Path.GetTempPath(), "NitroQ_HistoryTest_" + Guid.NewGuid().ToString("N"));
        var service = new PrintHistoryService(new AgentClient(), tempDir);
        try
        {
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
            var history = await service.GetHistoryAsync(includeAgentIpc: false);

            Assert.Contains(history, j => j.JobId == 101 && j.DocumentName == "Invoice_2026.pdf");

            await service.ClearHistoryAsync();
            var cleared = await service.GetHistoryAsync(includeAgentIpc: false);
            Assert.DoesNotContain(cleared, j => j.JobId == 101);
        }
        finally
        {
            try { if (Directory.Exists(tempDir)) Directory.Delete(tempDir, true); } catch { }
        }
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

    [Fact]
    public void SmbShareSecurity_BlocksSensitiveSystemFolders()
    {
        // 1. Root of drive
        Assert.True(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(@"C:\", out var rootReason));
        Assert.NotNull(rootReason);
        Assert.Contains("root", rootReason, StringComparison.OrdinalIgnoreCase);

        // 2. Windows folder
        var winDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        Assert.True(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(winDir, out var winReason));
        Assert.NotNull(winReason);

        // 3. System32 subfolder
        var sys32 = Path.Combine(winDir, "System32");
        Assert.True(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(sys32, out var sysReason));
        Assert.NotNull(sysReason);

        // 4. Program Files
        var progFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        Assert.True(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(progFiles, out var pfReason));
        Assert.NotNull(pfReason);

        // 5. AppData Local
        var appData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        Assert.True(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(appData, out var adReason));
        Assert.NotNull(adReason);

        // 6. Safe user folder in Documents must be permitted
        var docsDir = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        var safeDir = Path.Combine(docsDir, "UniversalPrintSharedDocs");
        Assert.False(WindowsSmbShareManager.IsSystemOrSensitiveDirectory(safeDir, out var safeReason));
        Assert.Null(safeReason);
    }

    [Fact]
    public void IpcMessages_SerializeAndDeserializeCorrectly()
    {
        var req = new IpcRequest
        {
            Action = IpcActions.RevokeDevice,
            Parameter = "android-device-99"
        };

        var json = System.Text.Json.JsonSerializer.Serialize(req);
        var deserialized = System.Text.Json.JsonSerializer.Deserialize<IpcRequest>(json);

        Assert.NotNull(deserialized);
        Assert.Equal(IpcActions.RevokeDevice, deserialized.Action);
        Assert.Equal("android-device-99", deserialized.Parameter);

        var resp = IpcResponse.Ok(req.Id, "{\"newCode\":\"87654321\"}", "Success");
        var respJson = System.Text.Json.JsonSerializer.Serialize(resp);
        var respDeserialized = System.Text.Json.JsonSerializer.Deserialize<IpcResponse>(respJson);

        Assert.NotNull(respDeserialized);
        Assert.True(respDeserialized.Success);
        Assert.Equal(req.Id, respDeserialized.Id);
        Assert.Contains("87654321", respDeserialized.DataJson);
    }

    [Fact]
    public void NetworkInfoService_ReturnsAdaptersWithAtLeastOneEntry()
    {
        var service = new NetworkInfoService();
        var adapters = service.GetAdapters();

        Assert.NotNull(adapters);
        Assert.NotEmpty(adapters);
        Assert.All(adapters, a =>
        {
            Assert.False(string.IsNullOrWhiteSpace(a.IpAddress));
            Assert.False(string.IsNullOrWhiteSpace(a.AdapterType));
        });
    }

    [Fact]
    public async Task HostWebBridge_HandlesSettingsAndSnapshotRequests()
    {
        var settingsService = new SettingsService();
        var bridge = new HostWebBridge(
            new WindowsServiceManager(),
            new AgentClient(),
            new WindowsPrinterManager(),
            new WindowsSmbShareManager(),
            new NetworkInfoService(),
            new PairingManager(new AgentClient(), new NetworkInfoService()),
            new PrintHistoryService(new AgentClient()),
            settingsService,
            new TrayIconService(new WindowsServiceManager()));

        var resJson = await bridge.HandleMessageAsync("{\"id\":\"t1\",\"action\":\"get_settings\"}");
        Assert.Contains("\"success\":true", resJson);
        Assert.Contains("9123", resJson);

        var unknownJson = await bridge.HandleMessageAsync("{\"id\":\"t2\",\"action\":\"non_existent_action\"}");
        Assert.Contains("\"success\":false", unknownJson);
        Assert.Contains("Unknown action", unknownJson);

        var logsJson = await bridge.HandleMessageAsync("{\"id\":\"t3\",\"action\":\"get_logs\"}");
        Assert.Contains("\"success\":true", logsJson);
        Assert.Contains("\"lines\"", logsJson);

        var badUnc = await bridge.HandleMessageAsync("{\"id\":\"t4\",\"action\":\"connect_shared_printer\",\"params\":{\"uncPath\":\"C:\\\\not-unc\"}}");
        Assert.Contains("\"success\":false", badUnc);

        var badHost = await bridge.HandleMessageAsync("{\"id\":\"t5\",\"action\":\"connect_network_printer\",\"params\":{\"host\":\"192.168.1.1;whoami\",\"port\":631,\"protocol\":\"ipp\",\"printerName\":\"Test\"}}");
        Assert.Contains("\"success\":false", badHost);
    }

    [Fact]
    public void PrinterValidation_RejectsShellInjectionAndAcceptsValidPaths()
    {
        Assert.True(PrinterValidation.IsValidHostOrIp("192.168.1.120"));
        Assert.True(PrinterValidation.IsValidHostOrIp("printer-office.local"));
        Assert.False(PrinterValidation.IsValidHostOrIp("192.168.1.1; calc.exe"));
        Assert.False(PrinterValidation.IsValidHostOrIp(""));

        Assert.True(PrinterValidation.IsValidUncPrinterPath(@"\\192.168.15.12\HPLaserJetM12a"));
        Assert.True(PrinterValidation.IsValidUncPrinterPath(@"\\OFFICE-PC\Canon Printer"));
        Assert.False(PrinterValidation.IsValidUncPrinterPath(@"\\host\share;whoami"));
        Assert.False(PrinterValidation.IsValidUncPrinterPath(@"C:\Users\Test"));

        Assert.Equal("HP LaserJet", PrinterValidation.SanitizeDisplayName("HP 'LaserJet;"));
    }

    [Fact]
    public void WindowsSmbShareManager_BlocksSensitiveAndBroadProfilePaths()
    {
        Assert.True(WindowsSmbShareManager.IsSensitiveOrBroadDirectory(@"C:\", out _));
        Assert.True(WindowsSmbShareManager.IsSensitiveOrBroadDirectory(
            Environment.GetFolderPath(Environment.SpecialFolder.Windows), out _));
        Assert.True(WindowsSmbShareManager.IsSensitiveOrBroadDirectory(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), out _));

        var systemDrive = Path.GetPathRoot(Environment.SystemDirectory);
        if (!string.IsNullOrWhiteSpace(systemDrive))
        {
            Assert.True(WindowsSmbShareManager.IsSensitiveOrBroadDirectory(
                Path.Combine(systemDrive, "Users"), out _));
        }

        var safeFolder = Path.Combine(AppContext.BaseDirectory, "NitroQSharePolicyUnit_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(safeFolder);
        try
        {
            Assert.False(WindowsSmbShareManager.IsSensitiveOrBroadDirectory(safeFolder, out _));
        }
        finally
        {
            try { Directory.Delete(safeFolder, true); } catch { }
        }
    }
}
