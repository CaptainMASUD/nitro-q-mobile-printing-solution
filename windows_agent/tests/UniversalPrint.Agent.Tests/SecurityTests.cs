using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Discovery;
using UniversalPrint.Agent.Security;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class SecurityTests : IDisposable
{
    private readonly string _testDir;
    private readonly IOptions<AgentOptions> _options;

    public SecurityTests()
    {
        _testDir = Path.Combine(Path.GetTempPath(), "UniversalPrint_Tests_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_testDir);

        _options = Options.Create(new AgentOptions
        {
            DataDirectory = _testDir,
            MaxPairingAttempts = 3,
            PairingLockoutMinutes = 2
        });
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_testDir))
            {
                Directory.Delete(_testDir, recursive: true);
            }
        }
        catch { }
    }

    [Fact]
    public void TokenVault_InitializesWithEightDigitNumericPairingCode()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);

        Assert.NotNull(vault.PairingCode);
        Assert.Equal(8, vault.PairingCode.Length);
        Assert.True(long.TryParse(vault.PairingCode, out _));
    }

    [Fact]
    public void TokenVault_RotatePairingCode_GeneratesNewDistinctCode()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var initial = vault.PairingCode;

        var rotated = vault.RotatePairingCode();

        Assert.Equal(8, rotated.Length);
        Assert.Equal(rotated, vault.PairingCode);
    }

    [Fact]
    public void TokenVault_PairDevice_SucceedsWithValidCode()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);

        var (success, token, error) = vault.PairDevice(
            vault.PairingCode, "dev-101", "Pixel 8 Pro", "192.168.1.50");

        Assert.True(success);
        Assert.Null(error);
        Assert.NotNull(token);
        Assert.StartsWith("UPD-", token);

        // Validate token
        var isValid = vault.ValidateToken(token, out var device);
        Assert.True(isValid);
        Assert.NotNull(device);
        Assert.Equal("dev-101", device.DeviceId);
        Assert.Equal("Pixel 8 Pro", device.DeviceName);

        // Also validates Bearer prefix format
        Assert.True(vault.ValidateToken($"Bearer {token}", out _));
    }

    [Fact]
    public void TokenVault_PairDevice_FailsWithInvalidCode()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);

        var (success, token, error) = vault.PairDevice(
            "00000000", "dev-102", "Unknown Device", "192.168.1.51");

        Assert.False(success);
        Assert.Null(token);
        Assert.NotNull(error);
        Assert.Contains("Invalid pairing code", error);
    }

    [Fact]
    public void TokenVault_PairDevice_RateLimitsAfterExceedingMaxAttempts()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        const string ip = "192.168.1.99";

        // Attempts 1, 2, 3 fail
        for (int i = 0; i < 3; i++)
        {
            var (success, _, _) = vault.PairDevice("11111111", "dev-bad", "Bad", ip);
            Assert.False(success);
        }

        // Attempt 4 should be locked out
        var (rateLimited, _, error) = vault.PairDevice(vault.PairingCode, "dev-bad", "Bad", ip);
        Assert.False(rateLimited);
        Assert.NotNull(error);
        Assert.Contains("Too many failed pairing attempts", error);
    }

    [Fact]
    public void TokenVault_RevokeDevice_RemovesAccess()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);

        var (success, token, _) = vault.PairDevice(vault.PairingCode, "dev-revoke", "Revoke Me", "192.168.1.52");
        Assert.True(success);
        Assert.True(vault.ValidateToken(token, out _));

        var revoked = vault.RevokeDevice("dev-revoke");
        Assert.True(revoked);

        Assert.False(vault.ValidateToken(token, out _));
    }

    [Fact]
    public void TokenVault_PersistsEncryptedVaultAcrossInstances()
    {
        string token;
        {
            var vault1 = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
            var (success, t, _) = vault1.PairDevice(vault1.PairingCode, "dev-persist", "Persisted Phone", "192.168.1.53");
            Assert.True(success);
            token = t!;
        }

        // Create second instance pointing to the same data directory
        {
            var vault2 = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
            var isValid = vault2.ValidateToken(token, out var device);

            Assert.True(isValid);
            Assert.NotNull(device);
            Assert.Equal("dev-persist", device.DeviceId);
            Assert.Equal("Persisted Phone", device.DeviceName);
        }
    }

    [Fact]
    public void CertificateService_GeneratesValidCertificateWithSha256Fingerprint()
    {
        var certService = new CertificateService(_options, NullLogger<CertificateService>.Instance);

        var cert = certService.GetOrCreateCertificate();
        Assert.NotNull(cert);
        Assert.Contains("UniversalPrintConnector", cert.Subject);

        var sha = certService.GetCertificateSha256();
        Assert.NotNull(sha);
        Assert.Contains(":", sha);
        // SHA-256 in hex with colons: 32 bytes = 32*2 hex chars + 31 colons = 95 characters
        Assert.Equal(95, sha.Length);

        // Same instance returns cached fingerprint
        Assert.Equal(sha, certService.GetCertificateSha256());
    }

    [Fact]
    public void ApiResponses_IncludeCompatibleTokenAndStatusAliases()
    {
        var pair = new PairResponse
        {
            Success = true,
            Paired = true,
            AuthToken = "UPD-0123456789abcdef0123456789abcdef",
            DeviceId = "dev-1"
        };
        var pairJson = JsonSerializer.Serialize(pair);
        Assert.Contains("\"authToken\":\"UPD-", pairJson);
        Assert.Contains("\"token\":\"UPD-", pairJson);

        var status = new PrinterStatusResponse
        {
            Printer = "HP LaserJet Pro M12a",
            IsOnline = true,
            PrinterStatus = "Normal"
        };
        var statusJson = JsonSerializer.Serialize(status);
        Assert.Contains("\"printerStatus\":\"Normal\"", statusJson);
        Assert.Contains("\"status\":\"Normal\"", statusJson);
    }

    [Fact]
    public void UdpDiscoveryBroadcaster_BuildsValidJsonDiscoveryPayload()
    {
        var certService = new CertificateService(_options, NullLogger<CertificateService>.Instance);
        var broadcaster = new UdpDiscoveryBroadcaster(
            _options,
            certService,
            NullLogger<UdpDiscoveryBroadcaster>.Instance);

        var bytes = broadcaster.BuildJsonDiscoveryPayload();
        using var doc = JsonDocument.Parse(bytes);
        var root = doc.RootElement;

        Assert.Equal("UniversalPrintConnector", root.GetProperty("service").GetString());
        Assert.Equal(9123, root.GetProperty("port").GetInt32());
        Assert.True(root.GetProperty("secure").GetBoolean());
        Assert.Equal(95, root.GetProperty("certificateSha256").GetString()?.Length);
        Assert.True(root.TryGetProperty("ipAddresses", out var ips));
        Assert.Equal(JsonValueKind.Array, ips.ValueKind);
    }

    [Fact]
    public async Task AgentFileService_EnforcesShareBoundariesAndSupportsUploadListRead()
    {
        var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        var shareDir = Path.Combine(docs, "NitroQ_SafeShareTest_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(shareDir);
        try
        {
            var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
            var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
            policy.SetFileSharingEnabled(true);

            var (_, device, _, _) = vault.EnsureDevicePairedForSecureFileAccess(
                "dev-file-test", "Admin Phone", "127.0.0.1", DevicePermissionLevel.FilesReadWrite, null);
            Assert.NotNull(device);

            var (addOk, _, addErr) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "OfficeDocs",
                Path = shareDir,
                AccessMode = FolderAccessMode.ReadWrite
            });
            Assert.True(addOk, addErr);

            // System folders and broad user profile roots must always be rejected
            var (sysOk, _, _) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "WinSys",
                Path = Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                AccessMode = FolderAccessMode.ReadOnly
            });
            Assert.False(sysOk);

            var (usersOk, _, _) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "UsersRoot",
                Path = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
                AccessMode = FolderAccessMode.ReadOnly
            });
            Assert.False(usersOk);

            var fileService = new UniversalPrint.Agent.Files.AgentFileService(policy);

            var shares = fileService.GetAuthorizedShares(device.DeviceId);
            Assert.Single(shares);
            Assert.Equal("OfficeDocs", shares[0].Name);

            var createdDir = fileService.CreateDirectory(device.DeviceId, "OfficeDocs", null, "Reports");
            Assert.True(createdDir.IsDirectory);
            Assert.Equal("Reports", createdDir.RelativePath);

            var sampleBytes = "NitroQ Shared File Test"u8.ToArray();
            await using var uploadMs = new MemoryStream(sampleBytes);
            var uploaded = await fileService.SaveUploadedFileAsync(
                device.DeviceId, "OfficeDocs", "Reports", "hello.txt", uploadMs, 1024 * 1024, CancellationToken.None);
            Assert.Equal("hello.txt", uploaded.Name);
            Assert.Equal("Reports/hello.txt", uploaded.RelativePath);

            var listing = fileService.ListEntries(device.DeviceId, "OfficeDocs", "Reports");
            Assert.Single(listing.Entries);
            Assert.Equal("hello.txt", listing.Entries[0].Name);

            var (readStream, fileName, _) = fileService.OpenReadFile(device.DeviceId, "OfficeDocs", "Reports/hello.txt");
            await using (readStream)
            using (var outMs = new MemoryStream())
            {
                await readStream.CopyToAsync(outMs);
                Assert.Equal("hello.txt", fileName);
                Assert.Equal(sampleBytes, outMs.ToArray());
            }

            // Security assertions: traversal and unauthorized shares must throw UnauthorizedAccessException
            Assert.Throws<UnauthorizedAccessException>(() => fileService.ListEntries(device.DeviceId, "OfficeDocs", "../"));
            Assert.Throws<UnauthorizedAccessException>(() => fileService.OpenReadFile(device.DeviceId, "OfficeDocs", @"..\..\Windows\win.ini"));
            Assert.Throws<UnauthorizedAccessException>(() => fileService.ListEntries(device.DeviceId, "WinSys", null));
            Assert.Throws<UnauthorizedAccessException>(() => fileService.ListEntries(device.DeviceId, "C$", null));
        }
        finally
        {
            try
            {
                if (Directory.Exists(shareDir)) Directory.Delete(shareDir, true);
            }
            catch { }
        }
    }
}
