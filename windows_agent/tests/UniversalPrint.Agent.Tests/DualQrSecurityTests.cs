using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Files;
using UniversalPrint.Agent.Ipc;
using UniversalPrint.Agent.Security;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Host.Models;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Common;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class DualQrSecurityTests : IDisposable
{
    private readonly string _testDir;
    private readonly IOptions<AgentOptions> _options;

    public DualQrSecurityTests()
    {
        _testDir = Path.Combine(Path.GetTempPath(), "NitroQ_SecTests_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_testDir);
        _options = Options.Create(new AgentOptions
        {
            DataDirectory = _testDir,
            MaxPairingAttempts = 5,
            PairingLockoutMinutes = 5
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
    public void MasterSwitch_DefaultsOff_AndBlocksQrAndFileAccessUntilEnabled()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);

        Assert.False(policy.IsFileSharingEnabled);
        Assert.Empty(policy.GetControlState().AuthorizedFolders);

        // Standard printer pairing grants PrintOnly
        var (pairOk, token, _) = vault.PairDevice(vault.PairingCode, "phone-1", "Pixel 8", "192.168.1.20");
        Assert.True(pairOk);
        Assert.True(vault.ValidateToken(token, out var dev));
        Assert.NotNull(dev);
        Assert.Equal(DevicePermissionLevel.PrintOnly, dev.PermissionLevel);

        // Cannot generate Secure File QR without specifying a paired target device (mandatory device binding)
        Assert.False(policy.IssueSecureFileQr(null, DevicePermissionLevel.FilesRead).Success);
        Assert.False(policy.IssueSecureFileQr("   ", DevicePermissionLevel.FilesRead).Success);

        // Cannot generate Secure File QR while master switch is OFF
        var qrFail = policy.IssueSecureFileQr(dev.DeviceId, DevicePermissionLevel.FilesRead);
        Assert.False(qrFail.Success);

        // PrintOnly device cannot unlock or access files
        var unlockDenied = policy.UnlockFileSession(dev, dev.DeviceId, "192.168.1.20");
        Assert.False(unlockDenied.Success);

        var eval = policy.EvaluateFileRequest(dev, dev.DeviceId, "fake-sess", "192.168.1.20", "List", "/");
        Assert.False(eval.Allowed);
        Assert.Equal(403, eval.StatusCode);

        // Enable master switch -> issue QR -> redeem -> then turn OFF master switch -> session invalidated immediately
        Assert.True(policy.SetFileSharingEnabled(true).Success);
        var qrOk = policy.IssueSecureFileQr(dev.DeviceId, DevicePermissionLevel.FilesRead);
        Assert.True(qrOk.Success);
        var redeem = policy.RedeemSecureFileQr(qrOk.Secret, dev.DeviceId, "Pixel 8", "192.168.1.20");
        Assert.True(redeem.Success);
        Assert.NotNull(redeem.FileSessionToken);

        var okEval = policy.EvaluateFileRequest(
            vault.GetDeviceById(dev.DeviceId)!,
            dev.DeviceId,
            redeem.FileSessionToken,
            "192.168.1.20",
            "List",
            "/");
        Assert.True(okEval.Allowed);

        // Turn OFF master switch -> immediate session invalidation
        policy.SetFileSharingEnabled(false);
        var afterOff = policy.EvaluateFileRequest(
            vault.GetDeviceById(dev.DeviceId)!,
            dev.DeviceId,
            redeem.FileSessionToken,
            "192.168.1.20",
            "List",
            "/");
        Assert.False(afterOff.Allowed);
        Assert.Equal("FILE_SHARING_DISABLED", afterOff.ErrorCode);
    }

    [Fact]
    public async Task SecureQr_IsAtomicSingleUse_BlocksReplayAndDeviceSpoofing()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
        policy.SetFileSharingEnabled(true);

        var (_, printerToken, _) = vault.PairDevice(vault.PairingCode, "phone-printer", "Samsung S24", "192.168.1.30");
        var qr = policy.IssueSecureFileQr("phone-printer", DevicePermissionLevel.FilesReadWrite);
        Assert.True(qr.Success);

        // Spoofed device ID must be rejected BEFORE consuming the QR
        var spoofAttempt = policy.RedeemSecureFileQr(qr.Secret, "attacker-phone", "Attacker", "192.168.1.99");
        Assert.False(spoofAttempt.Success);
        Assert.Equal("DEVICE_MISMATCH", spoofAttempt.Code);

        // Simultaneous redemption race: 12 concurrent tasks try to redeem the exact same valid target token
        var tasks = Enumerable.Range(0, 12).Select(_ =>
            Task.Run(() => policy.RedeemSecureFileQr(qr.Secret, "phone-printer", "Samsung S24", "192.168.1.30")));
        var results = await Task.WhenAll(tasks);

        Assert.Single(results, r => r.Success);
        Assert.Equal(11, results.Count(r => !r.Success && r.Code == "QR_ALREADY_USED"));

        // Existing printer AuthToken must remain intact without requiring re-pairing
        var updatedDev = vault.GetDeviceById("phone-printer")!;
        Assert.Equal(printerToken, updatedDev.AuthToken);
        Assert.Equal(DevicePermissionLevel.FilesReadWrite, updatedDev.PermissionLevel);

        // Device identity header spoofing check on authorized file calls
        var goodSess = results.First(r => r.Success).FileSessionToken;
        var spoofEval = policy.EvaluateFileRequest(updatedDev, "wrong-device-id", goodSess, "192.168.1.30", "List", "/");
        Assert.False(spoofEval.Allowed);
        Assert.Equal("DEVICE_MISMATCH", spoofEval.ErrorCode);
    }

    [Fact]
    public void DeviceLimit_CountsUniqueDevicesAcrossNetworkChanges_AndBlocksBypass()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
        policy.SetFileSharingEnabled(true);
        Assert.True(policy.SetMaxFileDevices(1).Success);

        var (_, tokenA, _) = vault.PairDevice(vault.PairingCode, "phone-A", "Phone A", "192.168.1.10");
        var (_, tokenB, _) = vault.PairDevice(vault.PairingCode, "phone-B", "Phone B", "192.168.1.11");

        // Unbound QR must be refused
        Assert.False(policy.IssueSecureFileQr(null, DevicePermissionLevel.FilesRead).Success);

        var qr1 = policy.IssueSecureFileQr("phone-A", DevicePermissionLevel.FilesRead);
        Assert.True(qr1.Success);
        var r1 = policy.RedeemSecureFileQr(qr1.Secret, "phone-A", "Phone A", "192.168.1.10", tokenA);
        Assert.True(r1.Success);

        // Limit = 1, 1/1 slots used -> issuing or redeeming for phone-B fails
        var qrBlocked = policy.IssueSecureFileQr("phone-B", DevicePermissionLevel.FilesRead);
        Assert.False(qrBlocked.Success);

        // Same device roaming to a different IP (mobile hotspot / subnet) updates without consuming another slot
        var qrRoam = policy.IssueSecureFileQr("phone-A", DevicePermissionLevel.FilesReadWrite);
        Assert.True(qrRoam.Success);
        var r1Roam = policy.RedeemSecureFileQr(qrRoam.Secret, "phone-A", "Phone A", "192.168.137.45", tokenA);
        Assert.True(r1Roam.Success);
        Assert.Equal(1, policy.GetControlState().DeviceLimit.UsedSlots);

        // Raise limit to 2, authorize phone-B, then verify lowering limit to 1 is rejected until revoked
        Assert.True(policy.SetMaxFileDevices(2).Success);
        var qr2 = policy.IssueSecureFileQr("phone-B", DevicePermissionLevel.FilesRead);
        Assert.True(qr2.Success);
        Assert.True(policy.RedeemSecureFileQr(qr2.Secret, "phone-B", "Phone B", "192.168.1.11", tokenB).Success);

        var shrinkFail = policy.SetMaxFileDevices(1);
        Assert.False(shrinkFail.Success);

        // Revoke file access on phone-B -> keeps printer pairing, frees slot, allows shrinking back to 1
        Assert.True(policy.RevokeFileAccess("phone-B").Success);
        var devB = vault.GetDeviceById("phone-B");
        Assert.NotNull(devB); // Printer pairing still exists!
        Assert.Equal(DevicePermissionLevel.PrintOnly, devB.PermissionLevel);
        Assert.False(policy.HasActiveFileSession("phone-B"));

        Assert.True(policy.SetMaxFileDevices(1).Success);
    }

    [Fact]
    public async Task FolderPermissions_EnforceDeviceIsolationAndReadOnlyRestrictions()
    {
        var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        var folderA = Path.Combine(docs, "NitroQ_FolderA_" + Guid.NewGuid().ToString("N"));
        var folderB = Path.Combine(docs, "NitroQ_FolderB_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folderA);
        Directory.CreateDirectory(folderB);
        await File.WriteAllTextAsync(Path.Combine(folderA, "a.txt"), "alpha");
        await File.WriteAllTextAsync(Path.Combine(folderB, "b.txt"), "beta");

        try
        {
            var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
            var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
            policy.SetFileSharingEnabled(true);

            var (_, devRead, _, _) = vault.EnsureDevicePairedForSecureFileAccess(
                "dev-read", "Reader", "192.168.1.40", DevicePermissionLevel.FilesRead, null);
            Assert.NotNull(devRead);

            var (okA, ruleA, _) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "TeamA",
                Path = folderA,
                AccessMode = FolderAccessMode.ReadWrite,
                AllowedDeviceIds = ["dev-read"]
            });
            Assert.True(okA);

            var (okB, _, _) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "PrivateB",
                Path = folderB,
                AccessMode = FolderAccessMode.ReadOnly,
                AllowedDeviceIds = ["other-admin"]
            });
            Assert.True(okB);

            // Broad C:\Users root must be rejected
            var usersParent = Directory.GetParent(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile))?.FullName ?? @"C:\Users";
            Assert.False(policy.SaveAuthorizedFolder(new AuthorizedFolderRule { Name = "Users", Path = usersParent }).Success);

            var fileService = new AgentFileService(policy);

            // Reader only sees TeamA, never PrivateB
            var shares = fileService.GetAuthorizedShares(devRead.DeviceId);
            Assert.Single(shares);
            Assert.Equal("TeamA", shares[0].Name);

            Assert.Throws<UnauthorizedAccessException>(() => fileService.ListEntries(devRead.DeviceId, "PrivateB", null));

            // Reader with FilesRead cannot upload or create folder even in ReadWrite TeamA
            await using var ms = new MemoryStream("data"u8.ToArray());
            await Assert.ThrowsAsync<UnauthorizedAccessException>(() =>
                fileService.SaveUploadedFileAsync(devRead.DeviceId, "TeamA", null, "x.txt", ms, 1024, CancellationToken.None));
            Assert.Throws<UnauthorizedAccessException>(() =>
                fileService.CreateDirectory(devRead.DeviceId, "TeamA", null, "Sub"));
        }
        finally
        {
            try { if (Directory.Exists(folderA)) Directory.Delete(folderA, true); } catch { }
            try { if (Directory.Exists(folderB)) Directory.Delete(folderB, true); } catch { }
        }
    }

    [Fact]
    public void LegacyVaultMigration_ForcesPrintOnlyWhilePreservingPrinterToken()
    {
        // Write a simulated legacy vault entry (SecuritySchemaVersion = 0) directly encrypted via DPAPI
        var legacyDevices = new List<PairedDevice>
        {
            new()
            {
                DeviceId = "legacy-phone",
                DeviceName = "Old Paired Phone",
                AuthToken = "UPD-legacytoken0123456789abcdef0123456789ab",
                RemoteIp = "192.168.1.88",
                SecuritySchemaVersion = 0,
                PermissionLevel = DevicePermissionLevel.FilesReadWrite // simulate pre-upgrade unrestricted device
            }
        };

        var json = JsonSerializer.Serialize(legacyDevices);
        var clear = Encoding.UTF8.GetBytes(json);
        var protectedBytes = OperatingSystem.IsWindows()
            ? ProtectedData.Protect(clear, null, DataProtectionScope.LocalMachine)
            : clear;
        File.WriteAllBytes(Path.Combine(_testDir, AgentConstants.DevicesVaultFileName), protectedBytes);

        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);

        Assert.Equal(1, vault.MigratedLegacyDeviceCount);
        Assert.True(vault.ValidateToken("UPD-legacytoken0123456789abcdef0123456789ab", out var migrated));
        Assert.NotNull(migrated);
        Assert.Equal(DevicePermissionLevel.PrintOnly, migrated.PermissionLevel);
        Assert.Equal(2, migrated.SecuritySchemaVersion);
        Assert.Contains(policy.GetAuditLogs(), a => a.EventType == "LegacyDeviceMigration");
    }

    [Fact]
    public async Task HostWebBridge_EnforcesAdminAuthentication_OnSecurityControls()
    {
        var denyAuth = new FakeAdminAuthService(false, null, "User cancelled Windows Admin prompt.");
        var bridgeDenied = new HostWebBridge(
            new FakeServiceManager(),
            new FakeAgentClient(),
            new FakePrinterManager(),
            new FakeSmbShareManager(),
            new NetworkInfoService(),
            new FakePairingManager(),
            new FakeHistoryService(),
            new SettingsService(),
            new FakeTrayIconService(),
            adminAuth: denyAuth);

        var deniedRespJson = await bridgeDenied.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
        {
            Id = "sec-1",
            Action = "generate_secure_file_qr",
            Params = JsonSerializer.SerializeToElement(new { permissionLevel = "FilesRead" })
        }));
        var deniedResp = JsonSerializer.Deserialize<BridgeResponse>(deniedRespJson);
        Assert.NotNull(deniedResp);
        Assert.False(deniedResp.Success);
        Assert.Contains("cancelled", deniedResp.Error, StringComparison.OrdinalIgnoreCase);

        var allowAuth = new FakeAdminAuthService(true, "SERVER\\Admin", null);
        var bridgeAllowed = new HostWebBridge(
            new FakeServiceManager(),
            new FakeAgentClient(),
            new FakePrinterManager(),
            new FakeSmbShareManager(),
            new NetworkInfoService(),
            new FakePairingManager(),
            new FakeHistoryService(),
            new SettingsService(),
            new FakeTrayIconService(),
            adminAuth: allowAuth);

        var okRespJson = await bridgeAllowed.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
        {
            Id = "sec-2",
            Action = "generate_secure_file_qr",
            Params = JsonSerializer.SerializeToElement(new { permissionLevel = "FilesRead" })
        }));
        var okResp = JsonSerializer.Deserialize<BridgeResponse>(okRespJson);
        Assert.NotNull(okResp);
        Assert.True(okResp.Success);
        Assert.Contains("universalprint://file-pair?", okRespJson);

        // Verify EVERY administrator-protected action rejects execution when Windows Admin Auth denies/cancels
        var protectedRequests = new (string Action, object Params)[]
        {
            ("set_file_sharing_enabled", new { enabled = true }),
            ("set_file_device_limit", new { maxFileDevices = 3 }),
            ("set_session_timeout", new { minutes = 30 }),
            ("generate_secure_file_qr", new { targetDeviceId = "dev-1", permissionLevel = "FilesRead" }),
            ("set_device_permission", new { deviceId = "dev-1", permissionLevel = "FilesReadWrite" }),
            ("revoke_file_access", new { deviceId = "dev-1" }),
            ("set_device_blocked", new { deviceId = "dev-1", blocked = true }),
            ("save_authorized_folder", new { name = "Docs", path = @"C:\Users\Public\Documents", accessMode = "ReadOnly" }),
            ("remove_authorized_folder", new { folderId = "f1" }),
            ("clear_security_audit", new { })
        };

        foreach (var (action, payload) in protectedRequests)
        {
            var respJson = await bridgeDenied.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
            {
                Id = $"deny-{action}",
                Action = action,
                Params = JsonSerializer.SerializeToElement(payload)
            }));
            var resp = JsonSerializer.Deserialize<BridgeResponse>(respJson);
            Assert.NotNull(resp);
            Assert.False(resp.Success);
            Assert.Contains("cancelled", resp.Error, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void WindowsAdminAuth_WinRtHelloInterop_AndDomainUserParsing_WorkCleanly()
    {
        if (OperatingSystem.IsWindows())
        {
            // Confirms CsWinRT / RoGetActivationFactory resolves IUserConsentVerifierInterop on Windows 10/11
            Assert.True(WindowsAdminAuthService.CanActivateUserConsentVerifierInterop());
        }

        Assert.Equal(("Admin", Environment.MachineName), WindowsAdminAuthService.SplitDomainAndUser(@".\Admin", ""));
        Assert.Equal(("Admin", "CORP"), WindowsAdminAuthService.SplitDomainAndUser(@"CORP\Admin", ""));
        Assert.Equal(("admin@contoso.com", ""), WindowsAdminAuthService.SplitDomainAndUser("admin@contoso.com", ""));
        Assert.Equal(("Masud", Environment.MachineName), WindowsAdminAuthService.SplitDomainAndUser("Masud", ""));
        Assert.Equal(("Admin", "SERVER"), WindowsAdminAuthService.SplitDomainAndUser(@"IGNORED\Admin", "SERVER"));
    }

    [Fact]
    public async Task HostWebBridge_ListsLocalFolderEntries_AndBlocksTraversal()
    {
        var tempRoot = Path.Combine(
            AppContext.BaseDirectory,
            "WinSharePreview_" + Guid.NewGuid().ToString("N"));
        var subDir = Path.Combine(tempRoot, "Reports");
        Directory.CreateDirectory(subDir);
        await File.WriteAllTextAsync(Path.Combine(tempRoot, "Readme.txt"), "hello");
        await File.WriteAllTextAsync(Path.Combine(subDir, "Summary.pdf"), "pdfdata");

        try
        {
            var smbShares = new FakeSmbShareManager(
            [
                new SharedFolderInfo
                {
                    Name = "WinSharePreview",
                    Path = tempRoot,
                    IsSpecial = false,
                    Exists = true,
                    IsSensitiveBlocked = false
                }
            ]);

            var bridge = new HostWebBridge(
                new FakeServiceManager(),
                new FakeAgentClient(),
                new FakePrinterManager(),
                smbShares,
                new NetworkInfoService(),
                new FakePairingManager(),
                new FakeHistoryService(),
                new SettingsService(),
                new FakeTrayIconService());

            var rootJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
            {
                Id = "list-1",
                Action = "list_local_folder_entries",
                Params = JsonSerializer.SerializeToElement(new { rootPath = tempRoot, subPath = "" })
            }));
            var rootResp = JsonSerializer.Deserialize<BridgeResponse>(rootJson);
            Assert.NotNull(rootResp);
            Assert.True(rootResp.Success);
            Assert.Contains("Reports", rootJson);
            Assert.Contains("Readme.txt", rootJson);

            var subJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
            {
                Id = "list-2",
                Action = "list_local_folder_entries",
                Params = JsonSerializer.SerializeToElement(new { rootPath = tempRoot, subPath = "Reports" })
            }));
            Assert.Contains("Summary.pdf", subJson);

            // Traversal outside rootPath must fail cleanly
            var travJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
            {
                Id = "list-3",
                Action = "list_local_folder_entries",
                Params = JsonSerializer.SerializeToElement(new { rootPath = tempRoot, subPath = ".." })
            }));
            var travResp = JsonSerializer.Deserialize<BridgeResponse>(travJson);
            Assert.NotNull(travResp);
            Assert.False(travResp.Success);

            // Sensitive system/profile paths and unshared roots must fail cleanly
            var winJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
            {
                Id = "list-4",
                Action = "list_local_folder_entries",
                Params = JsonSerializer.SerializeToElement(new
                {
                    rootPath = Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                    subPath = ""
                })
            }));
            var winResp = JsonSerializer.Deserialize<BridgeResponse>(winJson);
            Assert.NotNull(winResp);
            Assert.False(winResp.Success);
        }
        finally
        {
            try
            {
                if (Directory.Exists(tempRoot)) Directory.Delete(tempRoot, true);
            }
            catch { }
        }
    }

    [Fact]
    public void ProfileRootCheck_BlocksImmediateUserProfileDirectory_AllowsSubfolders()
    {
        // Even when running under LocalSystem where SpecialFolder.UserProfile != C:\Users\<user>,
        // direct child profile folders under C:\Users\<username> must be blocked while subfolders work.
        Assert.True(AgentFileService.IsBroadUserProfileRoot(@"C:\Users"));
        Assert.True(AgentFileService.IsBroadUserProfileRoot(@"C:\Users\SomeUser"));
        Assert.False(AgentFileService.IsBroadUserProfileRoot(@"C:\Users\SomeUser\Documents"));
        Assert.False(AgentFileService.IsBroadUserProfileRoot(@"C:\Users\Public\Documents"));
    }

    [Fact]
    public void RenameAndDeleteEntry_EnforceWritePermissions_AndBlockTraversalOrRootDelete()
    {
        var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        var rwDir = Path.Combine(docs, "NitroQ_RW_" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(rwDir);

        try
        {
            var sampleFile = Path.Combine(rwDir, "draft.txt");
            File.WriteAllText(sampleFile, "hello");
            var subDir = Path.Combine(rwDir, "Sub");
            Directory.CreateDirectory(subDir);
            File.WriteAllText(Path.Combine(subDir, "inside.txt"), "nested");

            var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
            var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
            policy.SetFileSharingEnabled(true);

            var (_, devRo, _, _) = vault.EnsureDevicePairedForSecureFileAccess(
                "dev-ro", "Reader", "192.168.1.40", DevicePermissionLevel.FilesRead, null);
            var (_, devRw, _, _) = vault.EnsureDevicePairedForSecureFileAccess(
                "dev-rw", "Editor", "192.168.1.41", DevicePermissionLevel.FilesReadWrite, null);
            Assert.NotNull(devRo);
            Assert.NotNull(devRw);

            var (ok, _, _) = policy.SaveAuthorizedFolder(new AuthorizedFolderRule
            {
                Name = "WorkRW",
                Path = rwDir,
                AccessMode = FolderAccessMode.ReadWrite
            });
            Assert.True(ok);

            var files = new AgentFileService(policy);

            // ReadOnly device must be refused rename/delete
            Assert.Throws<UnauthorizedAccessException>(() =>
                files.RenameEntry(devRo.DeviceId, "WorkRW", "draft.txt", "final.txt"));
            Assert.Throws<UnauthorizedAccessException>(() =>
                files.DeleteEntry(devRo.DeviceId, "WorkRW", "draft.txt"));

            // Traversal and root deletion must be refused even for FilesReadWrite
            Assert.Throws<UnauthorizedAccessException>(() =>
                files.DeleteEntry(devRw.DeviceId, "WorkRW", ""));
            Assert.Throws<UnauthorizedAccessException>(() =>
                files.DeleteEntry(devRw.DeviceId, "WorkRW", "../secret.txt"));

            // Legitimate rename & delete work cleanly for FilesReadWrite
            var renamed = files.RenameEntry(devRw.DeviceId, "WorkRW", "draft.txt", "final.txt");
            Assert.Equal("final.txt", renamed.Name);
            Assert.True(File.Exists(Path.Combine(rwDir, "final.txt")));
            Assert.False(File.Exists(sampleFile));

            files.DeleteEntry(devRw.DeviceId, "WorkRW", "final.txt");
            Assert.False(File.Exists(Path.Combine(rwDir, "final.txt")));

            files.DeleteEntry(devRw.DeviceId, "WorkRW", "Sub");
            Assert.False(Directory.Exists(subDir));
        }
        finally
        {
            try { if (Directory.Exists(rwDir)) Directory.Delete(rwDir, true); } catch { }
        }
    }

    [Fact]
    public async Task HostWebBridge_UpdateSemVer_AndHttpsValidation_WorkCleanly()
    {
        Assert.True(HostWebBridge.CompareSemVer("2.1.0", "2.0.0") > 0);
        Assert.True(HostWebBridge.CompareSemVer("v2.0.1", "2.0.0") > 0);
        Assert.Equal(0, HostWebBridge.CompareSemVer("2.0.0", "2.0.0"));
        Assert.True(HostWebBridge.CompareSemVer("1.9.9", "2.0.0") < 0);

        var bridge = new HostWebBridge(
            new FakeServiceManager(),
            new FakeAgentClient(),
            new FakePrinterManager(),
            new FakeSmbShareManager(),
            new NetworkInfoService(),
            new FakePairingManager(),
            new FakeHistoryService(),
            new SettingsService(),
            new FakeTrayIconService());

        var badUrlRespJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
        {
            Id = "upd-1",
            Action = "check_for_updates",
            Params = JsonSerializer.SerializeToElement(new { manifestUrl = "http://insecure.example/version.json" })
        }));
        var badUrlResp = JsonSerializer.Deserialize<BridgeResponse>(badUrlRespJson);
        Assert.NotNull(badUrlResp);
        Assert.False(badUrlResp.Success);

        var badShaRespJson = await bridge.HandleMessageAsync(JsonSerializer.Serialize(new BridgeRequest
        {
            Id = "upd-2",
            Action = "download_and_launch_update",
            Params = JsonSerializer.SerializeToElement(new { installerUrl = "https://example.com/setup.exe", sha256 = "short" })
        }));
        var badShaResp = JsonSerializer.Deserialize<BridgeResponse>(badShaRespJson);
        Assert.NotNull(badShaResp);
        Assert.False(badShaResp.Success);
    }

    [Fact]
    public void QrExpiry_AndSessionInactivityTimeout_AreEnforcedStrictly()
    {
        var clock = new TestTimeProvider(new DateTimeOffset(2026, 12, 16, 12, 0, 0, TimeSpan.Zero));
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance, clock);
        policy.SetFileSharingEnabled(true);

        var (_, timeToken, _) = vault.PairDevice(vault.PairingCode, "phone-time", "Time Phone", "192.168.1.50");

        // Issue QR at t=0 -> advance 61s -> must be rejected as expired
        var qr1 = policy.IssueSecureFileQr("phone-time", DevicePermissionLevel.FilesRead);
        Assert.True(qr1.Success);
        clock.Advance(TimeSpan.FromSeconds(61));
        var expiredRes = policy.RedeemSecureFileQr(qr1.Secret, "phone-time", "Time Phone", "192.168.1.50", timeToken);
        Assert.False(expiredRes.Success);
        Assert.Equal("QR_EXPIRED", expiredRes.Code);

        // Issue fresh QR and redeem within 60s -> advance 16m idle -> session expired
        var qr2 = policy.IssueSecureFileQr("phone-time", DevicePermissionLevel.FilesRead);
        var okRes = policy.RedeemSecureFileQr(qr2.Secret, "phone-time", "Time Phone", "192.168.1.50", timeToken);
        Assert.True(okRes.Success);
        var dev = vault.GetDeviceById("phone-time")!;

        Assert.True(policy.EvaluateFileRequest(dev, dev.DeviceId, okRes.FileSessionToken, "192.168.1.50", "List", "/").Allowed);

        clock.Advance(TimeSpan.FromMinutes(16));
        var idleExpired = policy.EvaluateFileRequest(dev, dev.DeviceId, okRes.FileSessionToken, "192.168.1.50", "List", "/");
        Assert.False(idleExpired.Allowed);
        Assert.Equal("FILE_SESSION_EXPIRED", idleExpired.ErrorCode);
    }

    [Fact]
    public void ServerEnforcedFilePin_AndBiometrics_PreventDirectApiBypass_AndLockOutBruteForce()
    {
        var clock = new TestTimeProvider(new DateTimeOffset(2026, 12, 16, 12, 0, 0, TimeSpan.Zero));
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance, clock);
        policy.SetFileSharingEnabled(true);

        var (_, token, _) = vault.PairDevice(vault.PairingCode, "phone-pin", "Pixel 9", "192.168.1.60");
        var qr = policy.IssueSecureFileQr("phone-pin", DevicePermissionLevel.FilesReadWrite);
        Assert.True(qr.Success);
        var redeem = policy.RedeemSecureFileQr(qr.Secret, "phone-pin", "Pixel 9", "192.168.1.60", token);
        Assert.True(redeem.Success);

        var dev = vault.GetDeviceById("phone-pin")!;

        // Attempting to configure PIN without unlocked session fails
        var noSessSetup = policy.ConfigureFilePinAndBiometrics(dev, dev.DeviceId, "invalid-sess", null, "482910", null, "192.168.1.60");
        Assert.False(noSessSetup.Success);
        Assert.Equal("FILE_SESSION_LOCKED", noSessSetup.Code);

        // Unlock without configured PIN is refused
        var needSetupUnlock = policy.UnlockFileSession(dev, dev.DeviceId, "192.168.1.60", "482910", null);
        Assert.False(needSetupUnlock.Success);
        Assert.Equal("FILE_PIN_SETUP_REQUIRED", needSetupUnlock.Code);

        // Configure server-enforced PIN + biometric unlock key using initial QR session
        const string bioKey = "a1b2c3d4e5f60718293a4b5c6d7e8f90";
        var setupOk = policy.ConfigureFilePinAndBiometrics(dev, dev.DeviceId, redeem.FileSessionToken, null, "482910", bioKey, "192.168.1.60");
        Assert.True(setupOk.Success);
        dev = vault.GetDeviceById("phone-pin")!;

        // Lock session and test direct API bypass without PIN / bio key
        policy.LockFileSession(dev, "192.168.1.60");
        var bypassAttempt = policy.UnlockFileSession(dev, dev.DeviceId, "192.168.1.60");
        Assert.False(bypassAttempt.Success);
        Assert.Equal("FILE_PIN_REQUIRED", bypassAttempt.Code);

        // 5 wrong PIN attempts trigger 5-minute server-side lockout
        for (var i = 0; i < 4; i++)
        {
            var badPin = policy.UnlockFileSession(vault.GetDeviceById("phone-pin")!, dev.DeviceId, "192.168.1.60", "000000", null);
            Assert.False(badPin.Success);
            Assert.Equal("INVALID_FILE_PIN", badPin.Code);
        }
        var lockTrigger = policy.UnlockFileSession(vault.GetDeviceById("phone-pin")!, dev.DeviceId, "192.168.1.60", "000000", null);
        Assert.False(lockTrigger.Success);
        Assert.Equal("FILE_PIN_LOCKED", lockTrigger.Code);

        // Even right PIN fails while locked out
        var whileLocked = policy.UnlockFileSession(vault.GetDeviceById("phone-pin")!, dev.DeviceId, "192.168.1.60", "482910", null);
        Assert.False(whileLocked.Success);
        Assert.Equal("FILE_PIN_LOCKED", whileLocked.Code);

        // Advance clock past lockout window -> valid PIN and valid biometric key both succeed
        clock.Advance(TimeSpan.FromMinutes(6));
        var pinUnlock = policy.UnlockFileSession(vault.GetDeviceById("phone-pin")!, dev.DeviceId, "192.168.1.60", "482910", null);
        Assert.True(pinUnlock.Success);
        Assert.NotNull(pinUnlock.FileSessionToken);

        policy.LockFileSession(vault.GetDeviceById("phone-pin")!, "192.168.1.60");
        var bioUnlock = policy.UnlockFileSession(vault.GetDeviceById("phone-pin")!, dev.DeviceId, "192.168.1.60", null, bioKey);
        Assert.True(bioUnlock.Success);
        Assert.NotNull(bioUnlock.FileSessionToken);
    }

    [Fact]
    public void DeviceBinding_TokenVerification_AndImmediateSessionInvalidation_AreEnforced()
    {
        var vault = new DpapiTokenVault(_options, NullLogger<DpapiTokenVault>.Instance);
        var policy = new SecurityPolicyService(_options, vault, NullLogger<SecurityPolicyService>.Instance);
        policy.SetFileSharingEnabled(true);

        var (_, token, _) = vault.PairDevice(vault.PairingCode, "phone-bound", "Pixel Bound", "192.168.1.70");
        var qr = policy.IssueSecureFileQr("phone-bound", DevicePermissionLevel.FilesRead);
        Assert.True(qr.Success);

        // Wrong presented printer auth token must fail WITHOUT consuming the QR
        var wrongTokenRedeem = policy.RedeemSecureFileQr(qr.Secret, "phone-bound", "Pixel Bound", "192.168.1.70", "UPD-wrongtoken");
        Assert.False(wrongTokenRedeem.Success);
        Assert.Equal("UNAUTHORIZED", wrongTokenRedeem.Code);

        // Legitimate paired device redeems successfully
        var okRedeem = policy.RedeemSecureFileQr(qr.Secret, "phone-bound", "Pixel Bound", "192.168.1.70", token);
        Assert.True(okRedeem.Success);
        Assert.True(policy.HasActiveFileSession("phone-bound"));

        // Immediate revocation via InvalidateDeviceSessions removes active session at once
        policy.InvalidateDeviceSessions("phone-bound");
        Assert.False(policy.HasActiveFileSession("phone-bound"));
    }

    private sealed class TestTimeProvider(DateTimeOffset startUtc) : TimeProvider
    {
        private DateTimeOffset _now = startUtc;
        public void Advance(TimeSpan delta) => _now = _now.Add(delta);
        public override DateTimeOffset GetUtcNow() => _now;
    }

    private sealed class FakeAdminAuthService(bool ok, string? account, string? error) : IWindowsAdminAuthService
    {
        public Task<(bool Authorized, string? AccountName, string? Error)> AuthorizeAdminAsync(string reason, CancellationToken ct = default) =>
            Task.FromResult((ok, account, error));
    }

    private sealed class FakeServiceManager : IServiceManager
    {
        public string ServiceName => "UniversalPrintAgent";
        public string GetStatus() => "Running";
        public bool IsInstalled() => true;
        public Task<bool> StartAsync() => Task.FromResult(true);
        public Task<bool> StopAsync() => Task.FromResult(true);
        public Task<bool> RestartAsync() => Task.FromResult(true);
    }

    private sealed class FakeAgentClient : IAgentClient
    {
        public Task<bool> IsAgentRespondingAsync(int port = 9123) => Task.FromResult(true);
        public Task<DiscoveryResponse?> GetDiscoveryAsync(int port = 9123) => Task.FromResult<DiscoveryResponse?>(new DiscoveryResponse());
        public string GetActivePairingCode() => "12345678";
        public string GetCertificateFingerprint() => "AA:BB:CC:DD";
        public Task<List<PairedDevice>> GetPairedDevicesAsync(int port = 9123) => Task.FromResult<List<PairedDevice>>([]);
        public Task<List<PrinterInfo>> GetAgentPrintersAsync(int port = 9123) => Task.FromResult<List<PrinterInfo>>([]);
        public Task<bool> RevokeDeviceAsync(string deviceId, int port = 9123) => Task.FromResult(true);
        public Task<string> RotatePairingCodeAsync(int port = 9123) => Task.FromResult("87654321");
        public Task<List<PrintJobRecord>> GetPrintJobsAsync(int port = 9123) => Task.FromResult<List<PrintJobRecord>>([]);
        public Task ClearPrintJobsAsync(int port = 9123) => Task.CompletedTask;
        public Task<JobControlResponse> ControlPrintJobAsync(string jobId, string action, int port = 9123) => Task.FromResult(new JobControlResponse { Success = true });
        public Task<PrintJobResponse> PrintTestPageAsync(string printerName, int port = 9123) => Task.FromResult(new PrintJobResponse { Success = true });
        public Task<PrintJobResponse> PrintLocalPdfAsync(string printerName, string filePath, int copies = 1, bool landscape = false, int port = 9123) => Task.FromResult(new PrintJobResponse { Success = true });
        public Task<PrintJobResponse> SubmitPrintJobAsync(IpcPrintSubmission submission, int port = 9123) => Task.FromResult(new PrintJobResponse { Success = true, JobId = 1, Printer = submission.PrinterName });
        public Task<SecurityControlStateDto?> GetSecurityControlStateAsync(int port = 9123) => Task.FromResult<SecurityControlStateDto?>(new SecurityControlStateDto());
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SetFileSharingEnabledAsync(bool enabled, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto { FileSharingEnabled = enabled }, null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SetFileDeviceLimitAsync(int? maxFileDevices, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SetSessionTimeoutAsync(int minutes, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<SecureQrIssueResult> GenerateSecureFileQrAsync(string? targetDeviceId, DevicePermissionLevel permissionLevel, int? accessDurationHours = null, int port = 9123) =>
            Task.FromResult(new SecureQrIssueResult
            {
                Success = true,
                TokenId = "tok1",
                Secret = "SFQR-testsecret",
                TargetDeviceId = targetDeviceId,
                PermissionLevel = permissionLevel,
                CreatedAtUtc = DateTime.UtcNow,
                ExpiresAtUtc = DateTime.UtcNow.AddSeconds(60)
            });
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SetDevicePermissionAsync(string deviceId, DevicePermissionLevel permissionLevel, List<string>? allowedFolderIds = null, DateTime? expiresAtUtc = null, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> RevokeFileAccessAsync(string deviceId, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SetDeviceBlockedAsync(string deviceId, bool blocked, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> SaveAuthorizedFolderAsync(AuthorizedFolderRule rule, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<(bool Success, SecurityControlStateDto? State, string? Error)> RemoveAuthorizedFolderAsync(string folderId, int port = 9123) => Task.FromResult<(bool, SecurityControlStateDto?, string?)>((true, new SecurityControlStateDto(), null));
        public Task<bool> ClearSecurityAuditLogsAsync(int port = 9123) => Task.FromResult(true);
    }

    private sealed class FakePrinterManager : IPrinterManager
    {
        public Task<List<PrinterInfo>> GetInstalledPrintersAsync() => Task.FromResult<List<PrinterInfo>>([]);
        public Task<bool> SetDefaultPrinterAsync(string printerName) => Task.FromResult(true);
        public Task<(bool Success, string? Error)> SetPrinterSharedAsync(string printerName, bool shared, string? shareName = null) => Task.FromResult<(bool, string?)>((true, null));
        public Task<List<DiscoveredPrinterCandidate>> ScanAvailablePrintersAsync(CancellationToken ct = default) => Task.FromResult<List<DiscoveredPrinterCandidate>>([]);
        public Task<List<string>> GetInstalledDriversAsync() => Task.FromResult<List<string>>(["Microsoft IPP Class Driver"]);
        public Task<(bool Success, string Message)> TestPrinterConnectionAsync(string hostOrUnc, int port = 631, string protocol = "ipp") => Task.FromResult((true, "OK"));
        public Task<(bool Success, string? Error)> ConnectNetworkPrinterAsync(string host, int port, string protocol, string printerName, string? driverName = null) => Task.FromResult<(bool, string?)>((true, null));
        public Task<(bool Success, string? Error)> ConnectSharedPrinterAsync(string uncPath) => Task.FromResult<(bool, string?)>((true, null));
        public Task<(bool Success, string? Error)> RemovePrinterAsync(string printerName) => Task.FromResult<(bool, string?)>((true, null));
        public Task<PrintJobResponse> PrintPdfDirectAsync(string printerName, string documentName, byte[] pdfBytes, int copies = 1, bool landscape = false, string? pageRange = null, string? paperSize = null, bool fitToPage = true) => Task.FromResult(new PrintJobResponse { Success = true, Printer = printerName });
        public void OpenWindowsPrinterSettings() { }
        public void OpenPrintQueue(string printerName) { }
        public void PrintTestPage(string printerName) { }
    }

    private sealed class FakeSmbShareManager : ISmbShareManager
    {
        private readonly List<SharedFolderInfo> _shares;
        public FakeSmbShareManager(List<SharedFolderInfo>? shares = null)
        {
            _shares = shares ?? [];
        }
        public Task<List<SharedFolderInfo>> GetSharedFoldersAsync() => Task.FromResult(_shares);
        public Task<(bool Success, string? Error)> CreateShareAsync(string name, string path, string description, ShareAccessLevel accessLevel = ShareAccessLevel.ReadOnly, string grantee = "Authenticated Users") => Task.FromResult<(bool, string?)>((true, null));
        public Task<(bool Success, string? Error)> RemoveShareAsync(string name) => Task.FromResult<(bool, string?)>((true, null));
        public void OpenFolder(string localPath) { }
    }

    private sealed class FakePairingManager : IPairingManager
    {
        public string ActivePairingCode => "12345678";
        public string PairingPayload => "universalprint://pair?code=12345678";
        public string SelectedIp => "192.168.1.50";
        public string QrPngBase64 => "";
        public System.Windows.Media.DrawingImage? QrCodeImage => null;
        public List<PairedDevice> PairedDevices => [];
        public Task RefreshAsync(string? ipOverride = null, bool probeAgent = true) => Task.CompletedTask;
        public Task RotateCodeAsync(string? ipOverride = null) => Task.CompletedTask;
        public Task<bool> RevokeDeviceAsync(string deviceId) => Task.FromResult(true);
    }

    private sealed class FakeHistoryService : IPrintHistoryService
    {
        public Task<List<PrintJobRecord>> GetHistoryAsync(bool includeAgentIpc = true) => Task.FromResult<List<PrintJobRecord>>([]);
        public Task RecordJobAsync(PrintJobRecord job) => Task.CompletedTask;
        public Task<JobControlResponse> ControlJobAsync(string jobId, string action) => Task.FromResult(new JobControlResponse { Success = true });
        public Task ClearHistoryAsync() => Task.CompletedTask;
    }

    private sealed class FakeTrayIconService : ITrayIconService
    {
        public void Initialize(System.Windows.Window mainWindow) { }
        public void ShowNotification(string title, string message, System.Windows.Forms.ToolTipIcon icon = System.Windows.Forms.ToolTipIcon.Info) { }
        public void UpdateServiceStatus(string status) { }
        public void Dispose() { }
    }

    private sealed class FakePrintJobQueueService : IPrintJobQueueService
    {
        public PrintEnqueueRequest? LastRequest { get; private set; }

        public Task<PrintJobResponse> EnqueueOrPrintAsync(PrintEnqueueRequest request, CancellationToken ct = default)
        {
            LastRequest = request;
            return Task.FromResult(new PrintJobResponse
            {
                Success = true,
                JobId = 42,
                JobUuid = "job-uuid-42",
                Printer = request.PrinterName,
                Status = request.ScheduledAtUtc.HasValue ? "Scheduled" : "SentToPrinter"
            });
        }

        public Task<List<PrintJobRecord>> GetJobsAsync(CancellationToken ct = default) => Task.FromResult<List<PrintJobRecord>>([]);
        public Task<JobStatusResponse?> GetJobStatusAsync(string jobIdentifier, string? printerName = null, CancellationToken ct = default) => Task.FromResult<JobStatusResponse?>(null);
        public Task<JobControlResponse> PauseJobAsync(string jobIdentifier, CancellationToken ct = default) => Task.FromResult(new JobControlResponse { Success = true });
        public Task<JobControlResponse> ResumeJobAsync(string jobIdentifier, CancellationToken ct = default) => Task.FromResult(new JobControlResponse { Success = true });
        public Task<JobControlResponse> CancelJobAsync(string jobIdentifier, CancellationToken ct = default) => Task.FromResult(new JobControlResponse { Success = true });
        public Task<JobControlResponse> UpdatePriorityAsync(string jobIdentifier, PrintJobPriority priority, CancellationToken ct = default) => Task.FromResult(new JobControlResponse { Success = true });
        public Task<bool> DeleteJobAsync(string jobIdentifier, CancellationToken ct = default) => Task.FromResult(true);
        public Task ClearHistoryAsync(CancellationToken ct = default) => Task.CompletedTask;
        public Task ProcessTickAsync(CancellationToken ct = default) => Task.CompletedTask;
    }

    [Fact]
    public async Task NamedPipeSubmitPrintJob_ValidatesPdfAndDispatchesWithFullOptions()
    {
        var fakeQueue = new FakePrintJobQueueService();
        const int maxBytes = 1024 * 1024;

        // Non-PDF bytes must be rejected clearly
        var badSub = JsonSerializer.Serialize(new IpcPrintSubmission
        {
            PrinterName = "HP LaserJet Pro M12a",
            DocumentName = "notes.txt",
            PdfBase64 = Convert.ToBase64String(Encoding.UTF8.GetBytes("Not a PDF"))
        });
        var badRes = await NamedPipeIpcServer.HandleSubmitPrintJobAsync("r1", badSub, fakeQueue, maxBytes, CancellationToken.None);
        Assert.False(badRes.Success);
        Assert.Equal("InvalidPdf", badRes.Error);
        Assert.Null(fakeQueue.LastRequest);

        // Valid PDF payload succeeds and forwards copies, orientation, paperSize, pageRange, priority
        var samplePdf = Encoding.ASCII.GetBytes("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF");
        var sched = DateTime.UtcNow.AddMinutes(30);
        var okSub = JsonSerializer.Serialize(new IpcPrintSubmission
        {
            PrinterName = "HP LaserJet Pro M12a",
            DocumentName = "Invoice.pdf",
            ClientName = "Windows Desktop (StandardUser)",
            PdfBase64 = Convert.ToBase64String(samplePdf),
            Copies = 3,
            Orientation = "landscape",
            PaperSize = "Letter",
            PageRange = "1-2",
            FitToPage = false,
            Priority = "High",
            ScheduledAtUtc = sched,
            WaitForDispatch = false
        });
        var okRes = await NamedPipeIpcServer.HandleSubmitPrintJobAsync("r2", okSub, fakeQueue, maxBytes, CancellationToken.None);
        Assert.True(okRes.Success);
        Assert.NotNull(okRes.DataJson);
        Assert.NotNull(fakeQueue.LastRequest);
        Assert.Equal("HP LaserJet Pro M12a", fakeQueue.LastRequest!.PrinterName);
        Assert.Equal("Invoice.pdf", fakeQueue.LastRequest.DocumentName);
        Assert.Equal(3, fakeQueue.LastRequest.Options.Copies);
        Assert.Equal("landscape", fakeQueue.LastRequest.Options.Orientation);
        Assert.Equal("Letter", fakeQueue.LastRequest.Options.PaperSize);
        Assert.Equal("1-2", fakeQueue.LastRequest.Options.PageRange);
        Assert.False(fakeQueue.LastRequest.Options.FitToPage);
        Assert.Equal(PrintJobPriority.High, fakeQueue.LastRequest.Options.Priority);
        Assert.NotNull(fakeQueue.LastRequest.ScheduledAtUtc);
    }
}
