using System.Collections.Concurrent;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public interface IPeerHostService
{
    Task<List<DiscoveredNitroQHost>> DiscoverPeerHostsAsync(CancellationToken ct = default);

    Task<(bool Success, PeerHostSummary? Host, string? Error)> ConnectPeerHostAsync(
        string hostOrLink,
        string? pairingPin = null,
        int? portOverride = null,
        string? expectedCertSha256 = null,
        CancellationToken ct = default);

    Task<bool> DisconnectPeerHostAsync(string hostId);

    List<PeerHostSummary> GetConnectedPeerHosts();

    Task<List<PrinterInfo>> GetSyncedPeerPrintersAsync(
        bool forceRefresh = false,
        CancellationToken ct = default);

    bool TryFindRemotePrinter(
        string printerName,
        string? remoteHostId,
        out StoredPeerHostRecord? peer,
        out string remotePrinterName);

    Task<PrintJobResponse> SubmitRemotePrintJobAsync(
        string remoteHostId,
        string remotePrinterName,
        string documentName,
        byte[] pdfBytes,
        int copies = 1,
        bool landscape = false,
        string? pageRange = null,
        string? paperSize = null,
        bool fitToPage = true,
        string priority = "Normal",
        DateTime? scheduledAtUtc = null,
        CancellationToken ct = default);

    Task<PrintJobResponse> PrintRemoteTestPageAsync(
        string remoteHostId,
        string remotePrinterName,
        CancellationToken ct = default);
}

public class PeerHostService : IPeerHostService
{
    private readonly string _storePath;
    private readonly Func<string>? _localCertGetter;
    private readonly Func<string?, HttpClient>? _httpClientFactory;
    private readonly object _storeLock = new();
    private readonly SemaphoreSlim _refreshLock = new(1, 1);

    private List<StoredPeerHostRecord> _records = [];
    private DateTime _lastSyncAttemptUtc = DateTime.MinValue;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true
    };

    public PeerHostService(
        string? storageDirectory = null,
        Func<string>? localCertGetter = null,
        Func<string?, HttpClient>? httpClientFactory = null)
    {
        var dir = string.IsNullOrWhiteSpace(storageDirectory)
            ? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "NitroQ")
            : storageDirectory;
        Directory.CreateDirectory(dir);
        _storePath = Path.Combine(dir, "peer_hosts.json");
        _localCertGetter = localCertGetter;
        _httpClientFactory = httpClientFactory;
        LoadStore();
    }

    public async Task<List<DiscoveredNitroQHost>> DiscoverPeerHostsAsync(CancellationToken ct = default)
    {
        var byKey = new ConcurrentDictionary<string, DiscoveredNitroQHost>(StringComparer.OrdinalIgnoreCase);
        var ownCert = PeerHostLinkParser.NormalizeFingerprint(_localCertGetter?.Invoke());
        var ownIps = new HashSet<string>(GetLocalIPv4Addresses(), StringComparer.OrdinalIgnoreCase);
        ownIps.Add("127.0.0.1");

        using var linked = CancellationTokenSource.CreateLinkedTokenSource(ct);
        linked.CancelAfter(TimeSpan.FromSeconds(4));
        var token = linked.Token;

        var udpTask = DiscoverViaUdpAsync(byKey, ownIps, ownCert, token);
        var tcpTask = DiscoverViaTcpSubnetAsync(byKey, ownIps, ownCert, token);

        try
        {
            await Task.WhenAll(udpTask, tcpTask);
        }
        catch (OperationCanceledException)
        {
            // Partial discovery results are valid
        }

        List<StoredPeerHostRecord> snapshot;
        lock (_storeLock)
        {
            snapshot = _records.ToList();
        }

        var connectedCerts = new HashSet<string>(
            snapshot.Select(r => PeerHostLinkParser.NormalizeFingerprint(r.CertificateSha256))
                .Where(c => !string.IsNullOrWhiteSpace(c)),
            StringComparer.OrdinalIgnoreCase);

        foreach (var item in byKey.Values)
        {
            var norm = PeerHostLinkParser.NormalizeFingerprint(item.CertificateSha256);
            if (!string.IsNullOrWhiteSpace(norm) && connectedCerts.Contains(norm))
            {
                item.AlreadyConnected = true;
            }
        }

        return byKey.Values
            .OrderBy(h => h.AlreadyConnected ? 1 : 0)
            .ThenBy(h => h.MachineName, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public async Task<(bool Success, PeerHostSummary? Host, string? Error)> ConnectPeerHostAsync(
        string hostOrLink,
        string? pairingPin = null,
        int? portOverride = null,
        string? expectedCertSha256 = null,
        CancellationToken ct = default)
    {
        var rawInput = hostOrLink?.Trim() ?? string.Empty;
        var host = rawInput;
        var port = portOverride is > 0 and <= 65535 ? portOverride.Value : 9123;
        var pin = PeerHostLinkParser.NormalizePin(pairingPin);
        var expectedCert = expectedCertSha256 ?? string.Empty;

        if (PeerHostLinkParser.TryParsePairingLink(
                rawInput,
                out var linkHost,
                out var linkPort,
                out var linkCode,
                out var linkCert))
        {
            host = linkHost;
            port = linkPort;
            if (string.IsNullOrWhiteSpace(pin)) pin = linkCode;
            if (string.IsNullOrWhiteSpace(expectedCert)) expectedCert = linkCert;
        }

        if (!PrinterValidation.IsValidHostOrIp(host))
        {
            return (false, null, "Select a discovered Server PC, paste a NitroQ Pairing Link, or enter a valid IP address.");
        }

        if (pin.Length != 8)
        {
            return (false, null, "Enter the 8-digit pairing PIN shown on the Server PC.");
        }

        // 1. Discover & verify server TLS certificate before sending any credentials
        var (discOk, discovery, observedCert, discErr) =
            await ProbeDiscoveryEndpointAsync(host, port, expectedCert, ct);
        if (!discOk || discovery == null)
        {
            return (false, null, discErr ?? $"Could not reach NitroQ on {host}:{port}. Ensure the Server PC is running and on the same network.");
        }

        var pinnedCert = !string.IsNullOrWhiteSpace(expectedCert)
            ? PeerHostLinkParser.NormalizeFingerprint(expectedCert)
            : PeerHostLinkParser.NormalizeFingerprint(
                string.IsNullOrWhiteSpace(observedCert) ? discovery.CertificateSha256 : observedCert);

        if (string.IsNullOrWhiteSpace(pinnedCert))
        {
            return (false, null, "Could not verify the Server PC security certificate.");
        }

        var ownCert = PeerHostLinkParser.NormalizeFingerprint(_localCertGetter?.Invoke());
        if (!string.IsNullOrWhiteSpace(ownCert) &&
            string.Equals(ownCert, pinnedCert, StringComparison.OrdinalIgnoreCase))
        {
            return (false, null, "This computer is already your local NitroQ PC. Pick the other computer sharing the printer.");
        }

        var localDeviceId = GetOrCreateLocalDeviceId();
        var clientDisplayName = $"{Environment.MachineName} (PC)";

        // 2. Pair over pinned TLS with X-Pairing-Code
        PairResponse? pairResp;
        try
        {
            using var http = CreatePinnedHttpClient(pinnedCert, timeoutMs: 6000);
            using var req = new HttpRequestMessage(HttpMethod.Post, $"https://{host}:{port}/pair");
            req.Headers.Add("X-Pairing-Code", pin);
            req.Headers.Add("X-Device-Id", localDeviceId);
            req.Headers.Add("X-Device-Name", clientDisplayName);

            using var resp = await http.SendAsync(req, ct);
            var body = await resp.Content.ReadAsStringAsync(ct);
            pairResp = JsonSerializer.Deserialize<PairResponse>(body, JsonOptions);

            if (!resp.IsSuccessStatusCode || pairResp is not { Success: true } || string.IsNullOrWhiteSpace(pairResp.AuthToken))
            {
                var errMsg = pairResp?.Error ?? $"Pairing failed ({(int)resp.StatusCode}).";
                return (false, null, errMsg);
            }
        }
        catch (Exception ex)
        {
            return (false, null, $"Could not pair with {host}:{port}: {ex.Message}");
        }

        // 3. Persist encrypted peer record (DPAPI CurrentUser)
        var ips = discovery.IpAddresses
            .Where(ip => !string.IsNullOrWhiteSpace(ip) && ip != "127.0.0.1")
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        if (!ips.Contains(host, StringComparer.OrdinalIgnoreCase))
        {
            ips.Insert(0, host);
        }

        var record = new StoredPeerHostRecord
        {
            HostId = pinnedCert.Length >= 16 ? pinnedCert[..16] : Guid.NewGuid().ToString("N")[..16],
            MachineName = string.IsNullOrWhiteSpace(discovery.MachineName) ? host : discovery.MachineName,
            HostIp = host,
            AllIps = ips,
            Port = port,
            CertificateSha256 = pinnedCert,
            EncryptedAuthToken = ProtectSecret(pairResp.AuthToken!),
            LocalDeviceId = localDeviceId,
            ConnectedAtUtc = DateTime.UtcNow,
            LastSyncedAtUtc = DateTime.UtcNow,
            IsOnline = true,
            LastError = null
        };

        // 4. Immediately pull printer list so printers are visible right away
        var syncPrinters = await FetchPrintersForRecordAsync(record, ct);
        if (syncPrinters.Success && syncPrinters.Printers != null)
        {
            record.CachedPrinters = syncPrinters.Printers;
            record.LastSyncedAtUtc = DateTime.UtcNow;
            record.IsOnline = true;
            record.LastError = null;
        }

        lock (_storeLock)
        {
            _records.RemoveAll(r =>
                string.Equals(PeerHostLinkParser.NormalizeFingerprint(r.CertificateSha256), pinnedCert, StringComparison.OrdinalIgnoreCase) ||
                string.Equals(r.HostId, record.HostId, StringComparison.OrdinalIgnoreCase));
            _records.Add(record);
            SaveStoreLocked();
        }

        return (true, ToSummary(record), null);
    }

    public Task<bool> DisconnectPeerHostAsync(string hostId)
    {
        if (string.IsNullOrWhiteSpace(hostId)) return Task.FromResult(false);
        bool removed;
        lock (_storeLock)
        {
            removed = _records.RemoveAll(r =>
                string.Equals(r.HostId, hostId.Trim(), StringComparison.OrdinalIgnoreCase)) > 0;
            if (removed)
            {
                SaveStoreLocked();
            }
        }
        return Task.FromResult(removed);
    }

    public List<PeerHostSummary> GetConnectedPeerHosts()
    {
        lock (_storeLock)
        {
            return _records.Select(ToSummary).ToList();
        }
    }

    public async Task<List<PrinterInfo>> GetSyncedPeerPrintersAsync(
        bool forceRefresh = false,
        CancellationToken ct = default)
    {
        List<StoredPeerHostRecord> snapshot;
        lock (_storeLock)
        {
            snapshot = _records.ToList();
        }

        if (snapshot.Count == 0)
        {
            return [];
        }

        var shouldSync = forceRefresh || (DateTime.UtcNow - _lastSyncAttemptUtc) > TimeSpan.FromSeconds(4);
        if (shouldSync && await _refreshLock.WaitAsync(0, ct))
        {
            try
            {
                _lastSyncAttemptUtc = DateTime.UtcNow;
                var syncTasks = snapshot.Select(async record =>
                {
                    var res = await FetchPrintersForRecordAsync(record, ct);
                    return (Record: record, Result: res);
                });
                var results = await Task.WhenAll(syncTasks);

                lock (_storeLock)
                {
                    var changed = false;
                    foreach (var (record, res) in results)
                    {
                        var existing = _records.FirstOrDefault(r =>
                            string.Equals(r.HostId, record.HostId, StringComparison.OrdinalIgnoreCase));
                        if (existing == null) continue;

                        if (res.Success && res.Printers != null)
                        {
                            existing.HostIp = res.ActiveIp ?? existing.HostIp;
                            existing.CachedPrinters = res.Printers;
                            existing.IsOnline = true;
                            existing.LastSyncedAtUtc = DateTime.UtcNow;
                            existing.LastError = null;
                        }
                        else
                        {
                            existing.IsOnline = false;
                            existing.LastError = res.Error ?? "Server PC is offline or unreachable.";
                        }
                        changed = true;
                    }
                    if (changed)
                    {
                        SaveStoreLocked();
                    }
                    snapshot = _records.ToList();
                }
            }
            finally
            {
                _refreshLock.Release();
            }
        }

        return snapshot.SelectMany(BuildPrinterInfosForRecord).ToList();
    }

    public bool TryFindRemotePrinter(
        string printerName,
        string? remoteHostId,
        out StoredPeerHostRecord? peer,
        out string remotePrinterName)
    {
        peer = null;
        remotePrinterName = printerName;

        List<StoredPeerHostRecord> snapshot;
        lock (_storeLock)
        {
            snapshot = _records.ToList();
        }
        if (snapshot.Count == 0) return false;

        var cleanTarget = printerName?.Trim() ?? string.Empty;

        if (!string.IsNullOrWhiteSpace(remoteHostId))
        {
            var matchedPeer = snapshot.FirstOrDefault(r =>
                string.Equals(r.HostId, remoteHostId.Trim(), StringComparison.OrdinalIgnoreCase));
            if (matchedPeer != null)
            {
                var exactRemote = matchedPeer.CachedPrinters.FirstOrDefault(p =>
                    string.Equals(p.Name, cleanTarget, StringComparison.OrdinalIgnoreCase));
                peer = matchedPeer;
                remotePrinterName = exactRemote?.Name ?? StripHostSuffix(cleanTarget, matchedPeer.MachineName);
                return true;
            }
        }

        foreach (var candidate in snapshot)
        {
            var suffix = $" ({candidate.MachineName})";
            if (cleanTarget.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
            {
                var raw = cleanTarget[..^suffix.Length].Trim();
                if (candidate.CachedPrinters.Any(p => string.Equals(p.Name, raw, StringComparison.OrdinalIgnoreCase)))
                {
                    peer = candidate;
                    remotePrinterName = raw;
                    return true;
                }
            }

            var match = candidate.CachedPrinters.FirstOrDefault(p =>
                string.Equals(p.Name, cleanTarget, StringComparison.OrdinalIgnoreCase));
            if (match != null)
            {
                peer = candidate;
                remotePrinterName = match.Name;
                return true;
            }
        }

        return false;
    }

    public async Task<PrintJobResponse> SubmitRemotePrintJobAsync(
        string remoteHostId,
        string remotePrinterName,
        string documentName,
        byte[] pdfBytes,
        int copies = 1,
        bool landscape = false,
        string? pageRange = null,
        string? paperSize = null,
        bool fitToPage = true,
        string priority = "Normal",
        DateTime? scheduledAtUtc = null,
        CancellationToken ct = default)
    {
        StoredPeerHostRecord? peer;
        lock (_storeLock)
        {
            peer = _records.FirstOrDefault(r =>
                string.Equals(r.HostId, remoteHostId, StringComparison.OrdinalIgnoreCase));
        }

        if (peer == null)
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = remotePrinterName,
                Error = "Connected NitroQ Server PC was not found. Reconnect it in Connect Printer."
            };
        }

        var token = UnprotectSecret(peer.EncryptedAuthToken);
        if (string.IsNullOrWhiteSpace(token))
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = remotePrinterName,
                Error = $"Saved pairing credentials for {peer.MachineName} could not be unlocked. Re-pair with PIN."
            };
        }

        var queryParts = new List<string>
        {
            $"printer={Uri.EscapeDataString(remotePrinterName)}",
            $"jobName={Uri.EscapeDataString(documentName)}",
            $"copies={Math.Clamp(copies, 1, 99)}",
            $"orientation={(landscape ? "landscape" : "portrait")}",
            $"paperSize={Uri.EscapeDataString(string.IsNullOrWhiteSpace(paperSize) ? "A4" : paperSize.Trim())}",
            $"fitToPage={(fitToPage ? "true" : "false")}",
            $"priority={Uri.EscapeDataString(string.IsNullOrWhiteSpace(priority) ? "Normal" : priority.Trim())}"
        };
        if (!string.IsNullOrWhiteSpace(pageRange))
        {
            queryParts.Add($"pageRange={Uri.EscapeDataString(pageRange.Trim())}");
        }
        if (scheduledAtUtc.HasValue)
        {
            queryParts.Add($"scheduledAt={Uri.EscapeDataString(scheduledAtUtc.Value.ToUniversalTime().ToString("o"))}");
        }
        var pathAndQuery = $"/print?{string.Join("&", queryParts)}";

        Exception? lastEx = null;
        foreach (var ip in GetOrderedIpsForPeer(peer))
        {
            try
            {
                using var http = CreatePinnedHttpClient(peer.CertificateSha256, timeoutMs: 25000);
                using var req = new HttpRequestMessage(HttpMethod.Post, $"https://{ip}:{peer.Port}{pathAndQuery}");
                req.Headers.Add("X-Print-Auth", token);
                req.Headers.Add("X-Device-Id", peer.LocalDeviceId);
                req.Content = new ByteArrayContent(pdfBytes);
                req.Content.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");

                using var resp = await http.SendAsync(req, ct);
                var body = await resp.Content.ReadAsStringAsync(ct);
                var parsed = JsonSerializer.Deserialize<PrintJobResponse>(body, JsonOptions);

                if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    return new PrintJobResponse
                    {
                        Success = false,
                        Printer = remotePrinterName,
                        Error = parsed?.Error ?? $"This computer's pairing with {peer.MachineName} was revoked or rejected. Pair again with PIN."
                    };
                }

                if (!string.Equals(peer.HostIp, ip, StringComparison.OrdinalIgnoreCase))
                {
                    lock (_storeLock)
                    {
                        var live = _records.FirstOrDefault(r => r.HostId == peer.HostId);
                        if (live != null)
                        {
                            live.HostIp = ip;
                            SaveStoreLocked();
                        }
                    }
                }

                if (parsed != null)
                {
                    return parsed;
                }

                return new PrintJobResponse
                {
                    Success = resp.IsSuccessStatusCode,
                    Printer = remotePrinterName,
                    Error = resp.IsSuccessStatusCode ? null : $"Server PC returned HTTP {(int)resp.StatusCode}."
                };
            }
            catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
            {
                lastEx = ex;
            }
        }

        return new PrintJobResponse
        {
            Success = false,
            Printer = remotePrinterName,
            Error = $"Could not reach {peer.MachineName} ({peer.HostIp}): {lastEx?.Message ?? "Connection timed out."}"
        };
    }

    public async Task<PrintJobResponse> PrintRemoteTestPageAsync(
        string remoteHostId,
        string remotePrinterName,
        CancellationToken ct = default)
    {
        var pdfBytes = BuildMinimalTestPdfBytes(remotePrinterName);
        return await SubmitRemotePrintJobAsync(
            remoteHostId,
            remotePrinterName,
            "NitroQ Host Test Page.pdf",
            pdfBytes,
            copies: 1,
            landscape: false,
            paperSize: "A4",
            fitToPage: true,
            priority: "Normal",
            ct: ct);
    }

    #region Discovery & Sync Internals

    private async Task DiscoverViaUdpAsync(
        ConcurrentDictionary<string, DiscoveredNitroQHost> byKey,
        HashSet<string> ownIps,
        string ownCert,
        CancellationToken ct)
    {
        try
        {
            using var udp = new UdpClient(AddressFamily.InterNetwork);
            udp.EnableBroadcast = true;
            var probe = Encoding.UTF8.GetBytes("UP_DISCOVER_V1");

            var targets = new List<IPEndPoint>
            {
                new(IPAddress.Broadcast, 9124),
                new(IPAddress.Parse("239.255.91.23"), 9124)
            };
            foreach (var bcast in GetLocalSubnetBroadcasts())
            {
                targets.Add(new IPEndPoint(bcast, 9124));
            }

            foreach (var ep in targets)
            {
                try { await udp.SendAsync(probe, probe.Length, ep); } catch { }
            }

            var deadline = DateTime.UtcNow.AddMilliseconds(1600);
            while (DateTime.UtcNow < deadline && !ct.IsCancellationRequested)
            {
                var remaining = deadline - DateTime.UtcNow;
                if (remaining <= TimeSpan.Zero) break;

                var recvTask = udp.ReceiveAsync(ct).AsTask();
                var delayTask = Task.Delay(remaining, ct);
                if (await Task.WhenAny(recvTask, delayTask) != recvTask) break;

                var res = await recvTask;
                var senderIp = res.RemoteEndPoint.Address.ToString();
                if (ownIps.Contains(senderIp)) continue;

                var text = Encoding.UTF8.GetString(res.Buffer).Trim();
                ParseDiscoveryMessage(text, senderIp, byKey, ownIps, ownCert);
            }
        }
        catch { }
    }

    public static void ParseDiscoveryMessage(
        string text,
        string senderIp,
        ConcurrentDictionary<string, DiscoveredNitroQHost> byKey,
        HashSet<string> ownIps,
        string ownCert)
    {
        if (string.IsNullOrWhiteSpace(text)) return;

        var machine = senderIp;
        var os = "Windows";
        var port = 9123;
        var cert = string.Empty;
        var ips = new List<string> { senderIp };

        if (text.StartsWith('{'))
        {
            try
            {
                using var doc = JsonDocument.Parse(text);
                var root = doc.RootElement;
                if (root.TryGetProperty("machineName", out var m) && m.ValueKind == JsonValueKind.String)
                    machine = m.GetString() ?? senderIp;
                if (root.TryGetProperty("os", out var o) && o.ValueKind == JsonValueKind.String)
                    os = o.GetString() ?? "Windows";
                if (root.TryGetProperty("port", out var p) && p.ValueKind == JsonValueKind.Number)
                    port = p.GetInt32();
                if (root.TryGetProperty("certificateSha256", out var c) && c.ValueKind == JsonValueKind.String)
                    cert = PeerHostLinkParser.NormalizeFingerprint(c.GetString());
                if (root.TryGetProperty("ipAddresses", out var arr) && arr.ValueKind == JsonValueKind.Array)
                {
                    foreach (var el in arr.EnumerateArray())
                    {
                        var val = el.GetString();
                        if (!string.IsNullOrWhiteSpace(val) && !ownIps.Contains(val) && !ips.Contains(val, StringComparer.OrdinalIgnoreCase))
                        {
                            ips.Add(val);
                        }
                    }
                }
            }
            catch
            {
                return;
            }
        }
        else if (text.StartsWith("UPD-V2|", StringComparison.OrdinalIgnoreCase))
        {
            var parts = text.Split('|');
            if (parts.Length >= 5)
            {
                machine = string.IsNullOrWhiteSpace(parts[1]) ? senderIp : parts[1].Trim();
                os = string.IsNullOrWhiteSpace(parts[2]) ? "Windows" : parts[2].Trim();
                if (int.TryParse(parts[3], out var p) && p is > 0 and <= 65535) port = p;
                cert = PeerHostLinkParser.NormalizeFingerprint(parts[4]);
            }
        }
        else
        {
            return;
        }

        if (!string.IsNullOrWhiteSpace(ownCert) &&
            !string.IsNullOrWhiteSpace(cert) &&
            string.Equals(ownCert, cert, StringComparison.OrdinalIgnoreCase))
        {
            return;
        }

        var key = !string.IsNullOrWhiteSpace(cert) ? cert : $"{senderIp}:{port}";
        byKey[key] = new DiscoveredNitroQHost
        {
            MachineName = machine,
            OsVersion = os,
            PrimaryIp = senderIp,
            IpAddresses = ips,
            Port = port,
            CertificateSha256 = cert
        };
    }

    private async Task DiscoverViaTcpSubnetAsync(
        ConcurrentDictionary<string, DiscoveredNitroQHost> byKey,
        HashSet<string> ownIps,
        string ownCert,
        CancellationToken ct)
    {
        var prefixes = ownIps
            .Where(ip => ip != "127.0.0.1")
            .Select(ip => ip.Split('.'))
            .Where(parts => parts.Length == 4)
            .Select(parts => $"{parts[0]}.{parts[1]}.{parts[2]}.")
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(2)
            .ToList();

        if (prefixes.Count == 0) return;

        using var sem = new SemaphoreSlim(64, 64);
        var tasks = new List<Task>();

        foreach (var prefix in prefixes)
        {
            for (var octet = 1; octet <= 254; octet++)
            {
                var ip = $"{prefix}{octet}";
                if (ownIps.Contains(ip)) continue;

                tasks.Add(Task.Run(async () =>
                {
                    await sem.WaitAsync(ct);
                    try
                    {
                        using var tcp = new TcpClient();
                        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                        cts.CancelAfter(260);
                        await tcp.ConnectAsync(ip, 9123, cts.Token);
                        if (!tcp.Connected) return;

                        var (ok, disc, cert, _) = await ProbeDiscoveryEndpointAsync(ip, 9123, null, ct);
                        if (!ok || disc == null) return;

                        var normCert = PeerHostLinkParser.NormalizeFingerprint(
                            string.IsNullOrWhiteSpace(cert) ? disc.CertificateSha256 : cert);
                        if (!string.IsNullOrWhiteSpace(ownCert) &&
                            string.Equals(ownCert, normCert, StringComparison.OrdinalIgnoreCase))
                        {
                            return;
                        }

                        var ips = disc.IpAddresses
                            .Where(x => !string.IsNullOrWhiteSpace(x) && x != "127.0.0.1" && !ownIps.Contains(x))
                            .Distinct(StringComparer.OrdinalIgnoreCase)
                            .ToList();
                        if (!ips.Contains(ip, StringComparer.OrdinalIgnoreCase))
                        {
                            ips.Insert(0, ip);
                        }

                        var key = !string.IsNullOrWhiteSpace(normCert) ? normCert : $"{ip}:9123";
                        byKey.TryAdd(key, new DiscoveredNitroQHost
                        {
                            MachineName = string.IsNullOrWhiteSpace(disc.MachineName) ? ip : disc.MachineName,
                            OsVersion = disc.Os,
                            PrimaryIp = ip,
                            IpAddresses = ips,
                            Port = 9123,
                            CertificateSha256 = normCert
                        });
                    }
                    catch
                    {
                        // host not listening on 9123
                    }
                    finally
                    {
                        sem.Release();
                    }
                }, ct));
            }
        }

        try { await Task.WhenAll(tasks); } catch { }
    }

    private async Task<(bool Success, DiscoveryResponse? Response, string ObservedCertSha256, string? Error)> ProbeDiscoveryEndpointAsync(
        string host,
        int port,
        string? expectedCertSha256,
        CancellationToken ct)
    {
        var expectedNorm = PeerHostLinkParser.NormalizeFingerprint(expectedCertSha256);
        var observedNorm = string.Empty;

        try
        {
            HttpClient http;
            if (_httpClientFactory != null)
            {
                http = _httpClientFactory(expectedNorm);
            }
            else
            {
                var handler = new HttpClientHandler
                {
                    ServerCertificateCustomValidationCallback = (_, cert, _, _) =>
                    {
                        if (cert == null) return false;
                        observedNorm = PeerHostLinkParser.NormalizeFingerprint(
                            cert.GetCertHashString(HashAlgorithmName.SHA256));
                        if (!string.IsNullOrWhiteSpace(expectedNorm))
                        {
                            return string.Equals(observedNorm, expectedNorm, StringComparison.OrdinalIgnoreCase);
                        }
                        return !string.IsNullOrWhiteSpace(observedNorm);
                    }
                };
                http = new HttpClient(handler) { Timeout = TimeSpan.FromMilliseconds(2600) };
            }

            using (http)
            {
                var json = await http.GetStringAsync($"https://{host}:{port}/discover", ct);
                var resp = JsonSerializer.Deserialize<DiscoveryResponse>(json, JsonOptions);
                if (resp == null)
                {
                    return (false, null, observedNorm, "Invalid discovery response from Server PC.");
                }

                var payloadNorm = PeerHostLinkParser.NormalizeFingerprint(resp.CertificateSha256);
                if (!string.IsNullOrWhiteSpace(observedNorm) &&
                    !string.IsNullOrWhiteSpace(payloadNorm) &&
                    !string.Equals(observedNorm, payloadNorm, StringComparison.OrdinalIgnoreCase))
                {
                    return (false, null, observedNorm, "Server PC TLS certificate mismatch.");
                }

                return (true, resp, string.IsNullOrWhiteSpace(observedNorm) ? payloadNorm : observedNorm, null);
            }
        }
        catch (HttpRequestException ex) when (ex.InnerException is System.Security.Authentication.AuthenticationException)
        {
            return (false, null, observedNorm, "Server PC security certificate fingerprint did not match. Refresh the Pairing Link or rescan.");
        }
        catch (Exception ex)
        {
            return (false, null, observedNorm, ex.Message);
        }
    }

    private async Task<(bool Success, List<PrinterInfo>? Printers, string? ActiveIp, string? Error)> FetchPrintersForRecordAsync(
        StoredPeerHostRecord record,
        CancellationToken ct)
    {
        var token = UnprotectSecret(record.EncryptedAuthToken);
        if (string.IsNullOrWhiteSpace(token))
        {
            return (false, null, null, "Saved pairing token could not be decrypted.");
        }

        string? lastErr = null;
        foreach (var ip in GetOrderedIpsForPeer(record))
        {
            try
            {
                using var http = CreatePinnedHttpClient(record.CertificateSha256, timeoutMs: 2400);
                using var req = new HttpRequestMessage(HttpMethod.Get, $"https://{ip}:{record.Port}/printers");
                req.Headers.Add("X-Print-Auth", token);
                req.Headers.Add("X-Device-Id", record.LocalDeviceId);

                using var resp = await http.SendAsync(req, ct);
                if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    return (false, null, ip, "Pairing revoked by Server PC. Pair again with PIN.");
                }
                if (!resp.IsSuccessStatusCode)
                {
                    lastErr = $"HTTP {(int)resp.StatusCode}";
                    continue;
                }

                var json = await resp.Content.ReadAsStringAsync(ct);
                var parsed = JsonSerializer.Deserialize<PrintersResponse>(json, JsonOptions);
                return (true, parsed?.Printers ?? [], ip, null);
            }
            catch (Exception ex)
            {
                lastErr = ex.Message;
            }
        }

        return (false, null, null, lastErr ?? "Server PC unreachable.");
    }

    private HttpClient CreatePinnedHttpClient(string expectedCertSha256, int timeoutMs)
    {
        var normalized = PeerHostLinkParser.NormalizeFingerprint(expectedCertSha256);
        if (_httpClientFactory != null)
        {
            return _httpClientFactory(normalized);
        }

        var handler = new HttpClientHandler
        {
            ServerCertificateCustomValidationCallback = (_, cert, _, _) =>
            {
                if (cert == null || string.IsNullOrWhiteSpace(normalized)) return false;
                var actual = PeerHostLinkParser.NormalizeFingerprint(
                    cert.GetCertHashString(HashAlgorithmName.SHA256));
                return string.Equals(actual, normalized, StringComparison.OrdinalIgnoreCase);
            }
        };
        return new HttpClient(handler) { Timeout = TimeSpan.FromMilliseconds(timeoutMs) };
    }

    private static IEnumerable<PrinterInfo> BuildPrinterInfosForRecord(StoredPeerHostRecord peer)
    {
        foreach (var raw in peer.CachedPrinters)
        {
            yield return new PrinterInfo
            {
                Name = raw.Name,
                ShareName = string.Empty,
                DriverName = raw.DriverName,
                PortName = $"{peer.MachineName} • {peer.HostIp}",
                IsDefault = false,
                IsShared = false,
                Status = peer.IsOnline ? raw.Status : "Host Offline",
                IsOnline = peer.IsOnline && raw.IsOnline,
                PrinterType = "NitroQ PC",
                ActiveJobs = raw.ActiveJobs,
                SupportsColor = raw.SupportsColor,
                SupportsDuplex = raw.SupportsDuplex,
                SupportedPaperSizes = raw.SupportedPaperSizes,
                HasPaperJam = raw.HasPaperJam,
                IsPaperOut = raw.IsPaperOut,
                IsDoorOpen = raw.IsDoorOpen,
                IsTonerLow = raw.IsTonerLow,
                IsNoToner = raw.IsNoToner,
                InkTonerStatus = raw.InkTonerStatus,
                FaultReasons = raw.FaultReasons,
                IsRemoteHostPrinter = true,
                RemoteHostId = peer.HostId,
                RemoteHostName = peer.MachineName,
                RemoteHostIp = peer.HostIp,
                RemotePrinterName = raw.Name
            };
        }
    }

    private static PeerHostSummary ToSummary(StoredPeerHostRecord r) => new()
    {
        HostId = r.HostId,
        MachineName = r.MachineName,
        HostIp = r.HostIp,
        AllIps = r.AllIps,
        Port = r.Port,
        CertificateSha256 = r.CertificateSha256,
        IsOnline = r.IsOnline,
        PrinterCount = r.CachedPrinters.Count,
        ConnectedAtUtc = r.ConnectedAtUtc,
        LastSyncedAtUtc = r.LastSyncedAtUtc,
        LastError = r.LastError,
        Printers = BuildPrinterInfosForRecord(r).ToList()
    };

    private static IEnumerable<string> GetOrderedIpsForPeer(StoredPeerHostRecord peer)
    {
        var list = new List<string>();
        if (!string.IsNullOrWhiteSpace(peer.HostIp)) list.Add(peer.HostIp);
        foreach (var ip in peer.AllIps)
        {
            if (!string.IsNullOrWhiteSpace(ip) && !list.Contains(ip, StringComparer.OrdinalIgnoreCase))
            {
                list.Add(ip);
            }
        }
        return list;
    }

    private static string StripHostSuffix(string value, string machineName)
    {
        var suffix = $" ({machineName})";
        return value.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)
            ? value[..^suffix.Length].Trim()
            : value;
    }

    private string GetOrCreateLocalDeviceId()
    {
        var idFile = Path.Combine(Path.GetDirectoryName(_storePath)!, "client_device.id");
        try
        {
            if (File.Exists(idFile))
            {
                var existing = File.ReadAllText(idFile).Trim();
                if (!string.IsNullOrWhiteSpace(existing)) return existing;
            }
            var created = $"desktop-{SanitizeIdPart(Environment.MachineName)}-{Guid.NewGuid().ToString("N")[..8]}";
            File.WriteAllText(idFile, created);
            return created;
        }
        catch
        {
            return $"desktop-{SanitizeIdPart(Environment.MachineName)}";
        }
    }

    private static string SanitizeIdPart(string raw)
    {
        var clean = new string(raw.Where(c => char.IsLetterOrDigit(c) || c == '-').ToArray());
        return string.IsNullOrWhiteSpace(clean) ? "pc" : clean.ToLowerInvariant();
    }

    private static string ProtectSecret(string plain)
    {
        if (string.IsNullOrEmpty(plain)) return string.Empty;
        var bytes = Encoding.UTF8.GetBytes(plain);
        if (OperatingSystem.IsWindows())
        {
            var protectedBytes = ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
            return "dpapi:" + Convert.ToBase64String(protectedBytes);
        }
        return Convert.ToBase64String(bytes);
    }

    private static string UnprotectSecret(string stored)
    {
        if (string.IsNullOrWhiteSpace(stored)) return string.Empty;
        try
        {
            if (stored.StartsWith("dpapi:", StringComparison.Ordinal))
            {
                var raw = Convert.FromBase64String(stored["dpapi:".Length..]);
                if (OperatingSystem.IsWindows())
                {
                    var bytes = ProtectedData.Unprotect(raw, null, DataProtectionScope.CurrentUser);
                    return Encoding.UTF8.GetString(bytes);
                }
                return string.Empty;
            }
            return Encoding.UTF8.GetString(Convert.FromBase64String(stored));
        }
        catch
        {
            return string.Empty;
        }
    }

    private void LoadStore()
    {
        lock (_storeLock)
        {
            try
            {
                if (!File.Exists(_storePath))
                {
                    _records = [];
                    return;
                }
                var json = File.ReadAllText(_storePath);
                _records = JsonSerializer.Deserialize<List<StoredPeerHostRecord>>(json, JsonOptions) ?? [];
            }
            catch
            {
                _records = [];
            }
        }
    }

    private void SaveStoreLocked()
    {
        try
        {
            var dir = Path.GetDirectoryName(_storePath);
            if (!string.IsNullOrWhiteSpace(dir)) Directory.CreateDirectory(dir);
            var json = JsonSerializer.Serialize(_records, JsonOptions);
            var tmp = _storePath + ".tmp";
            File.WriteAllText(tmp, json);
            File.Move(tmp, _storePath, overwrite: true);
        }
        catch
        {
            // ignore disk contention
        }
    }

    private static IEnumerable<string> GetLocalIPv4Addresses()
    {
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (nic.OperationalStatus != OperationalStatus.Up) continue;
            if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;
            foreach (var ua in nic.GetIPProperties().UnicastAddresses)
            {
                if (ua.Address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(ua.Address))
                {
                    yield return ua.Address.ToString();
                }
            }
        }
    }

    private static IEnumerable<IPAddress> GetLocalSubnetBroadcasts()
    {
        foreach (var ipStr in GetLocalIPv4Addresses())
        {
            if (IPAddress.TryParse(ipStr, out var addr))
            {
                var bytes = addr.GetAddressBytes();
                if (bytes.Length == 4)
                {
                    bytes[3] = 255;
                    yield return new IPAddress(bytes);
                }
            }
        }
    }

    public static byte[] BuildMinimalTestPdfBytes(string printerName)
    {
        static string EscPdf(string s) =>
            new string(s.Where(c => c is >= ' ' and <= '~').ToArray())
                .Replace(@"\", @"\\")
                .Replace("(", @"\(")
                .Replace(")", @"\)");

        var content =
            "BT /F1 18 Tf 54 740 Td (NitroQ Wireless Test Page) Tj ET\n" +
            $"BT /F1 12 Tf 54 708 Td (Printer: {EscPdf(printerName)}) Tj ET\n" +
            $"BT /F1 11 Tf 54 686 Td (Sent from: {EscPdf(Environment.MachineName)}) Tj ET\n" +
            $"BT /F1 11 Tf 54 666 Td (UTC Time: {DateTime.UtcNow:yyyy-MM-dd HH:mm:ss} UTC) Tj ET\n" +
            "BT /F1 11 Tf 54 636 Td (If you can read this page, PC-to-PC NitroQ printing is working.) Tj ET\n";

        var streamBytes = Encoding.ASCII.GetByteCount(content);
        var sb = new StringBuilder();
        var offsets = new List<int> { 0 };

        sb.Append("%PDF-1.4\n");

        offsets.Add(Encoding.ASCII.GetByteCount(sb.ToString()));
        sb.Append("1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");

        offsets.Add(Encoding.ASCII.GetByteCount(sb.ToString()));
        sb.Append("2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");

        offsets.Add(Encoding.ASCII.GetByteCount(sb.ToString()));
        sb.Append("3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>\nendobj\n");

        offsets.Add(Encoding.ASCII.GetByteCount(sb.ToString()));
        sb.Append("4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n");

        offsets.Add(Encoding.ASCII.GetByteCount(sb.ToString()));
        sb.Append($"5 0 obj\n<< /Length {streamBytes} >>\nstream\n{content}endstream\nendobj\n");

        var xrefOffset = Encoding.ASCII.GetByteCount(sb.ToString());
        sb.Append($"xref\n0 {offsets.Count}\n");
        sb.Append("0000000000 65535 f \n");
        for (var i = 1; i < offsets.Count; i++)
        {
            sb.Append($"{offsets[i]:0000000000} 00000 n \n");
        }
        sb.Append($"trailer\n<< /Size {offsets.Count} /Root 1 0 R >>\nstartxref\n{xrefOffset}\n%%EOF\n");

        return Encoding.ASCII.GetBytes(sb.ToString());
    }

    #endregion
}
