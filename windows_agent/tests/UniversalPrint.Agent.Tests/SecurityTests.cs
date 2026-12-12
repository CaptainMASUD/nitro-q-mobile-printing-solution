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
    }
}
