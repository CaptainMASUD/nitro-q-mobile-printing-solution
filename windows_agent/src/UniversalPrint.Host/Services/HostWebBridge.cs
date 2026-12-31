using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using UniversalPrint.Host.Models;
using UniversalPrint.Shared.Models;
using Forms = System.Windows.Forms;

namespace UniversalPrint.Host.Services;

public class BridgeRequest
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = string.Empty;

    [JsonPropertyName("action")]
    public string Action { get; set; } = string.Empty;

    [JsonPropertyName("params")]
    public JsonElement? Params { get; set; }
}

public class BridgeResponse
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = string.Empty;

    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("data")]
    public object? Data { get; set; }

    [JsonPropertyName("error")]
    public string? Error { get; set; }

    public static BridgeResponse Ok(string id, object? data = null) =>
        new() { Id = id, Success = true, Data = data };

    public static BridgeResponse Fail(string id, string error) =>
        new() { Id = id, Success = false, Error = error };
}

public class HostWebBridge
{
    private readonly IServiceManager _serviceManager;
    private readonly IAgentClient _agentClient;
    private readonly IPrinterManager _printerManager;
    private readonly ISmbShareManager _shareManager;
    private readonly INetworkInfoService _networkInfo;
    private readonly IPairingManager _pairingManager;
    private readonly IPrintHistoryService _historyService;
    private readonly ISettingsService _settingsService;
    private readonly ITrayIconService _trayIconService;
    private readonly IWindowsAdminAuthService _adminAuth;
    private readonly IPeerHostService _peerHostService;
    private readonly Func<Task<string?>>? _folderPicker;
    private readonly Action<string>? _clipboardSetter;
    private readonly Func<Task<string?>>? _pdfFilePicker;

    private string? _selectedPairingIp;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true
    };

    public HostWebBridge(
        IServiceManager serviceManager,
        IAgentClient agentClient,
        IPrinterManager printerManager,
        ISmbShareManager shareManager,
        INetworkInfoService networkInfo,
        IPairingManager pairingManager,
        IPrintHistoryService historyService,
        ISettingsService settingsService,
        ITrayIconService trayIconService,
        Func<Task<string?>>? folderPicker = null,
        Action<string>? clipboardSetter = null,
        Func<Task<string?>>? pdfFilePicker = null,
        IWindowsAdminAuthService? adminAuth = null,
        IPeerHostService? peerHostService = null)
    {
        _serviceManager = serviceManager;
        _agentClient = agentClient;
        _printerManager = printerManager;
        _shareManager = shareManager;
        _networkInfo = networkInfo;
        _pairingManager = pairingManager;
        _historyService = historyService;
        _settingsService = settingsService;
        _trayIconService = trayIconService;
        _adminAuth = adminAuth ?? new WindowsAdminAuthService();
        _peerHostService = peerHostService ?? new PeerHostService(
            localCertGetter: () => _agentClient.GetCertificateFingerprint());
        _folderPicker = folderPicker;
        _clipboardSetter = clipboardSetter;
        _pdfFilePicker = pdfFilePicker;
    }

    public async Task<string> HandleMessageAsync(string rawJson)
    {
        BridgeRequest? req;
        try
        {
            req = JsonSerializer.Deserialize<BridgeRequest>(rawJson, JsonOptions);
        }
        catch
        {
            return JsonSerializer.Serialize(BridgeResponse.Fail("unknown", "Invalid bridge request payload."), JsonOptions);
        }

        if (req == null || string.IsNullOrWhiteSpace(req.Action))
        {
            return JsonSerializer.Serialize(BridgeResponse.Fail(req?.Id ?? "unknown", "Missing bridge action."), JsonOptions);
        }

        var response = await DispatchAsync(req);
        return JsonSerializer.Serialize(response, JsonOptions);
    }

    public async Task<BridgeResponse> DispatchAsync(BridgeRequest req)
    {
        try
        {
            var action = req.Action.Trim().ToLowerInvariant();
            switch (action)
            {
                case "get_dashboard_snapshot":
                {
                    var snapshot = await BuildSnapshotAsync(GetStringParam(req.Params, "ip"));
                    return BridgeResponse.Ok(req.Id, snapshot);
                }

                case "start_service":
                {
                    var ok = await _serviceManager.StartAsync();
                    var status = _serviceManager.GetStatus();
                    _trayIconService.UpdateServiceStatus(status);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { status, started = true })
                        : BridgeResponse.Fail(req.Id, $"Could not start service (current status: {status}).");
                }

                case "stop_service":
                {
                    var ok = await _serviceManager.StopAsync();
                    var status = _serviceManager.GetStatus();
                    _trayIconService.UpdateServiceStatus(status);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { status, stopped = true })
                        : BridgeResponse.Fail(req.Id, $"Could not stop service (current status: {status}).");
                }

                case "restart_service":
                {
                    var ok = await _serviceManager.RestartAsync();
                    var status = _serviceManager.GetStatus();
                    _trayIconService.UpdateServiceStatus(status);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { status, restarted = true })
                        : BridgeResponse.Fail(req.Id, $"Could not restart service (current status: {status}).");
                }

                case "get_printers":
                {
                    var isRunning = _serviceManager.GetStatus().Equals("Running", StringComparison.OrdinalIgnoreCase);
                    var printers = await GetMergedPrintersAsync(isRunning);
                    return BridgeResponse.Ok(req.Id, printers);
                }

                case "set_default_printer":
                {
                    var name = GetStringParam(req.Params, "printerName");
                    if (string.IsNullOrWhiteSpace(name))
                        return BridgeResponse.Fail(req.Id, "Missing printerName.");
                    var ok = await _printerManager.SetDefaultPrinterAsync(name);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { printerName = name })
                        : BridgeResponse.Fail(req.Id, $"Failed to set '{name}' as default printer.");
                }

                case "print_test_page":
                {
                    var name = GetStringParam(req.Params, "printerName");
                    var remoteHostId = GetStringParam(req.Params, "remoteHostId");
                    if (string.IsNullOrWhiteSpace(name))
                        return BridgeResponse.Fail(req.Id, "Missing printerName.");

                    if (_peerHostService.TryFindRemotePrinter(name, remoteHostId, out var remotePeer, out var remotePrinterName) &&
                        remotePeer != null)
                    {
                        var remoteResp = await _peerHostService.PrintRemoteTestPageAsync(remotePeer.HostId, remotePrinterName);
                        if (!remoteResp.Success)
                            return BridgeResponse.Fail(req.Id, remoteResp.Error ?? $"Failed to send test print to {remotePeer.MachineName}.");

                        await _historyService.RecordJobAsync(new PrintJobRecord
                        {
                            JobId = remoteResp.JobId ?? 0,
                            DocumentName = "NitroQ Host Test Page.pdf",
                            PrinterName = $"{remotePrinterName} ({remotePeer.MachineName})",
                            ClientName = $"Windows Desktop ({Environment.UserName})",
                            Status = remoteResp.Status ?? "SentToPrinter",
                            Verified = remoteResp.Verified
                        });
                        var jobTag = remoteResp.JobId is > 0 ? $" (Job #{remoteResp.JobId})" : string.Empty;
                        return BridgeResponse.Ok(req.Id, new
                        {
                            success = true,
                            jobId = remoteResp.JobId,
                            message = $"Test page sent via {remotePeer.MachineName} to {remotePrinterName}{jobTag}."
                        });
                    }

                    var resp = await _agentClient.PrintTestPageAsync(name, _settingsService.Settings.AgentPort);
                    if (resp.Success)
                    {
                        await _historyService.RecordJobAsync(new PrintJobRecord
                        {
                            JobId = resp.JobId ?? 0,
                            DocumentName = "NitroQ Host Test Page.pdf",
                            PrinterName = name,
                            ClientName = "Desktop Host",
                            Status = "Completed",
                            Verified = resp.Verified
                        });
                        return BridgeResponse.Ok(req.Id, new
                        {
                            success = true,
                            jobId = resp.JobId,
                            message = $"Test page queued to {name} (Spooler Job #{resp.JobId})."
                        });
                    }

                    _printerManager.PrintTestPage(name);
                    return BridgeResponse.Ok(req.Id, new
                    {
                        success = true,
                        fallback = true,
                        message = $"Triggered native Windows test print for {name}."
                    });
                }

                case "open_print_queue":
                {
                    var name = GetStringParam(req.Params, "printerName");
                    if (string.IsNullOrWhiteSpace(name))
                        return BridgeResponse.Fail(req.Id, "Missing printerName.");
                    _printerManager.OpenPrintQueue(name);
                    return BridgeResponse.Ok(req.Id, new { opened = true });
                }

                case "pick_print_file":
                {
                    var filePath = _pdfFilePicker != null ? await _pdfFilePicker() : null;
                    long sizeBytes = 0;
                    var ext = string.Empty;
                    if (!string.IsNullOrWhiteSpace(filePath) && File.Exists(filePath))
                    {
                        try
                        {
                            sizeBytes = new FileInfo(filePath).Length;
                            ext = Path.GetExtension(filePath).TrimStart('.').ToLowerInvariant();
                        }
                        catch { }
                    }
                    return BridgeResponse.Ok(req.Id, new
                    {
                        cancelled = string.IsNullOrWhiteSpace(filePath),
                        path = filePath ?? string.Empty,
                        fileName = string.IsNullOrWhiteSpace(filePath) ? string.Empty : Path.GetFileName(filePath),
                        extension = ext,
                        sizeBytes
                    });
                }

                case "read_local_file_bytes":
                {
                    var filePath = GetStringParam(req.Params, "filePath")?.Trim() ?? string.Empty;
                    if (string.IsNullOrWhiteSpace(filePath))
                        return BridgeResponse.Fail(req.Id, "File path is required.");
                    if (!File.Exists(filePath))
                        return BridgeResponse.Fail(req.Id, "Selected file could not be found.");

                    var info = new FileInfo(filePath);
                    if (info.Attributes.HasFlag(FileAttributes.ReparsePoint))
                        return BridgeResponse.Fail(req.Id, "Shortcuts and symbolic links are not allowed.");
                    const long maxLocalBytes = 50L * 1024L * 1024L;
                    if (info.Length <= 0)
                        return BridgeResponse.Fail(req.Id, "Selected file is empty.");
                    if (info.Length > maxLocalBytes)
                        return BridgeResponse.Fail(req.Id, "Selected file is larger than 50 MB.");

                    var bytes = await File.ReadAllBytesAsync(info.FullName);
                    return BridgeResponse.Ok(req.Id, new
                    {
                        fileName = info.Name,
                        path = info.FullName,
                        extension = info.Extension.TrimStart('.').ToLowerInvariant(),
                        sizeBytes = bytes.LongLength,
                        base64 = Convert.ToBase64String(bytes)
                    });
                }

                case "print_local_file":
                {
                    var printerName = GetStringParam(req.Params, "printerName");
                    var filePath = GetStringParam(req.Params, "filePath");
                    var pdfBase64 = GetStringParam(req.Params, "pdfBase64");
                    var docName = GetStringParam(req.Params, "documentName");

                    if (string.IsNullOrWhiteSpace(printerName))
                        return BridgeResponse.Fail(req.Id, "Please choose a printer.");

                    if (string.IsNullOrWhiteSpace(pdfBase64))
                    {
                        if (string.IsNullOrWhiteSpace(filePath) || !File.Exists(filePath))
                            return BridgeResponse.Fail(req.Id, "Please select a printable document first.");
                        var rawBytes = await File.ReadAllBytesAsync(filePath);
                        pdfBase64 = Convert.ToBase64String(rawBytes);
                        if (string.IsNullOrWhiteSpace(docName))
                            docName = Path.GetFileName(filePath);
                    }
                    else if (string.IsNullOrWhiteSpace(docName))
                    {
                        docName = string.IsNullOrWhiteSpace(filePath)
                            ? "Desktop Document.pdf"
                            : Path.GetFileName(filePath);
                    }

                    DateTime? scheduledAtUtc = null;
                    var scheduledStr = GetStringParam(req.Params, "scheduledAtUtc");
                    if (!string.IsNullOrWhiteSpace(scheduledStr) && DateTime.TryParse(scheduledStr, out var parsedSched))
                    {
                        scheduledAtUtc = parsedSched.ToUniversalTime();
                    }

                    var copies = GetIntParam(req.Params, "copies") ?? 1;
                    var landscape = GetBoolParam(req.Params, "landscape") ?? false;
                    var orientation = GetStringParam(req.Params, "orientation") ?? (landscape ? "landscape" : "portrait");
                    var paperSize = GetStringParam(req.Params, "paperSize") ?? "A4";
                    var pageRange = GetStringParam(req.Params, "pageRange");
                    var fitToPage = GetBoolParam(req.Params, "fitToPage") ?? true;
                    var priority = GetStringParam(req.Params, "priority") ?? "Normal";
                    var remoteHostId = GetStringParam(req.Params, "remoteHostId");

                    PrintJobResponse? res = null;
                    if (_peerHostService.TryFindRemotePrinter(printerName.Trim(), remoteHostId, out var remotePeer, out var remotePrinterName) &&
                        remotePeer != null)
                    {
                        var pdfBytes = Convert.FromBase64String(pdfBase64!);
                        res = await _peerHostService.SubmitRemotePrintJobAsync(
                            remotePeer.HostId,
                            remotePrinterName,
                            docName!.Trim(),
                            pdfBytes,
                            copies,
                            string.Equals(orientation, "landscape", StringComparison.OrdinalIgnoreCase),
                            pageRange,
                            paperSize,
                            fitToPage,
                            priority,
                            scheduledAtUtc);

                        if (res.Success)
                        {
                            await _historyService.RecordJobAsync(new PrintJobRecord
                            {
                                JobId = res.JobId ?? 0,
                                DocumentName = docName.Trim(),
                                PrinterName = $"{remotePrinterName} ({remotePeer.MachineName})",
                                ClientName = $"Windows Desktop ({Environment.UserName})",
                                Status = res.Status ?? (res.Queued ? "Queued" : "SentToPrinter"),
                                Copies = copies,
                                SizeBytes = pdfBytes.LongLength,
                                Verified = res.Verified
                            });
                        }
                    }
                    else
                    {
                        var isPerUserUncPrinter = printerName.Trim().StartsWith(@"\\", StringComparison.Ordinal);
                        if (!isPerUserUncPrinter)
                        {
                            res = await _agentClient.SubmitPrintJobAsync(
                                new IpcPrintSubmission
                                {
                                    PrinterName = printerName.Trim(),
                                    DocumentName = docName!.Trim(),
                                    ClientName = $"Windows Desktop ({Environment.UserName})",
                                    PdfBase64 = pdfBase64,
                                    Copies = copies,
                                    Orientation = orientation,
                                    PaperSize = paperSize,
                                    PageRange = pageRange,
                                    FitToPage = fitToPage,
                                    Priority = priority,
                                    ScheduledAtUtc = scheduledAtUtc,
                                    WaitForDispatch = scheduledAtUtc == null
                                },
                                _settingsService.Settings.AgentPort);
                        }

                        // For per-user SMB printer connections (\\PC\Share) or when LocalSystem service cannot see a user queue,
                        // print directly in the logged-in user's desktop session so connected network/SMB shares always work.
                        if ((res == null || (!res.Success && scheduledAtUtc == null &&
                            ((res.Error?.Contains("not found", StringComparison.OrdinalIgnoreCase) ?? false) ||
                             (res.Error?.Contains("not running", StringComparison.OrdinalIgnoreCase) ?? false)))))
                        {
                            var installed = await _printerManager.GetInstalledPrintersAsync();
                            if (isPerUserUncPrinter || installed.Any(p => string.Equals(p.Name, printerName.Trim(), StringComparison.OrdinalIgnoreCase)))
                            {
                                var pdfBytes = Convert.FromBase64String(pdfBase64);
                                res = await _printerManager.PrintPdfDirectAsync(
                                    printerName.Trim(),
                                    docName!.Trim(),
                                    pdfBytes,
                                    copies,
                                    string.Equals(orientation, "landscape", StringComparison.OrdinalIgnoreCase),
                                    pageRange,
                                    paperSize,
                                    fitToPage);

                                if (res.Success)
                                {
                                    await _historyService.RecordJobAsync(new PrintJobRecord
                                    {
                                        JobId = res.JobId ?? 0,
                                        DocumentName = docName.Trim(),
                                        PrinterName = printerName.Trim(),
                                        ClientName = $"Windows Desktop ({Environment.UserName})",
                                        Status = res.Status ?? "SentToPrinter",
                                        Copies = copies,
                                        SizeBytes = pdfBytes.LongLength,
                                        Verified = res.Verified
                                    });
                                }
                            }
                        }
                    }

                    if (res == null || !res.Success)
                        return BridgeResponse.Fail(req.Id, res?.Error ?? res?.Message ?? "Failed to print document.");

                    var jobLabel = res.JobId is > 0 ? $" (Job #{res.JobId})" : string.Empty;
                    var statusText = res.Queued
                        ? $"Added \"{docName}\" to queue for {printerName}{jobLabel}."
                        : $"Sent \"{docName}\" to {printerName}{jobLabel}.";

                    return BridgeResponse.Ok(req.Id, new
                    {
                        success = true,
                        queued = res.Queued,
                        jobUuid = res.JobUuid,
                        jobId = res.JobId,
                        status = res.Status ?? (res.Queued ? "Queued" : "SentToPrinter"),
                        message = res.Message ?? statusText
                    });
                }

                case "toggle_printer_share":
                {
                    var printerName = GetStringParam(req.Params, "printerName");
                    var shared = GetBoolParam(req.Params, "shared") ?? true;
                    var shareName = GetStringParam(req.Params, "shareName");
                    if (string.IsNullOrWhiteSpace(printerName))
                        return BridgeResponse.Fail(req.Id, "Missing printerName.");

                    var (ok, err) = await _printerManager.SetPrinterSharedAsync(printerName, shared, shareName);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { printerName, shared })
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to update printer sharing setting.");
                }

                case "scan_network_printers":
                {
                    var found = await _printerManager.ScanAvailablePrintersAsync();
                    return BridgeResponse.Ok(req.Id, new { printers = found });
                }

                case "discover_peer_hosts":
                {
                    var hosts = await _peerHostService.DiscoverPeerHostsAsync();
                    return BridgeResponse.Ok(req.Id, new { hosts });
                }

                case "connect_peer_host":
                {
                    var hostOrLink = GetStringParam(req.Params, "hostOrLink")
                        ?? GetStringParam(req.Params, "host")
                        ?? string.Empty;
                    var pairingPin = GetStringParam(req.Params, "pairingPin")
                        ?? GetStringParam(req.Params, "pin");
                    var port = GetIntParam(req.Params, "port");
                    var cert = GetStringParam(req.Params, "certificateSha256");

                    var (ok, peerHost, err) = await _peerHostService.ConnectPeerHostAsync(
                        hostOrLink,
                        pairingPin,
                        port,
                        cert);

                    if (!ok || peerHost == null)
                        return BridgeResponse.Fail(req.Id, err ?? "Could not connect to NitroQ Server PC.");

                    return BridgeResponse.Ok(req.Id, new
                    {
                        connected = true,
                        host = peerHost,
                        message = $"Connected {peerHost.MachineName} ({peerHost.PrinterCount} printer(s) synced)."
                    });
                }

                case "disconnect_peer_host":
                {
                    var hostId = GetStringParam(req.Params, "hostId") ?? string.Empty;
                    var ok = await _peerHostService.DisconnectPeerHostAsync(hostId);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { disconnected = true, hostId })
                        : BridgeResponse.Fail(req.Id, "Connected Server PC was not found.");
                }

                case "sync_peer_hosts":
                {
                    await _peerHostService.GetSyncedPeerPrintersAsync(forceRefresh: true);
                    return BridgeResponse.Ok(req.Id, new { peerHosts = _peerHostService.GetConnectedPeerHosts() });
                }

                case "get_printer_drivers":
                {
                    var drivers = await _printerManager.GetInstalledDriversAsync();
                    return BridgeResponse.Ok(req.Id, new { drivers });
                }

                case "test_printer_connection":
                {
                    var hostOrUnc = GetStringParam(req.Params, "hostOrUnc") ?? string.Empty;
                    var port = GetIntParam(req.Params, "port") ?? 631;
                    var protocol = GetStringParam(req.Params, "protocol") ?? "ipp";
                    var (ok, message) = await _printerManager.TestPrinterConnectionAsync(hostOrUnc, port, protocol);
                    return BridgeResponse.Ok(req.Id, new { success = ok, message });
                }

                case "connect_network_printer":
                {
                    var host = GetStringParam(req.Params, "host") ?? string.Empty;
                    var port = GetIntParam(req.Params, "port") ?? 631;
                    var protocol = GetStringParam(req.Params, "protocol") ?? "ipp";
                    var printerName = GetStringParam(req.Params, "printerName") ?? string.Empty;
                    var driverName = GetStringParam(req.Params, "driverName");
                    var (ok, err) = await _printerManager.ConnectNetworkPrinterAsync(host, port, protocol, printerName, driverName);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { connected = true, message = $"Connected \"{printerName}\" on this PC." })
                        : BridgeResponse.Fail(req.Id, err ?? "Could not connect network printer.");
                }

                case "connect_shared_printer":
                {
                    var uncPath = GetStringParam(req.Params, "uncPath") ?? string.Empty;
                    var (ok, err) = await _printerManager.ConnectSharedPrinterAsync(uncPath);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { connected = true, message = $"Connected shared printer \"{uncPath}\"." })
                        : BridgeResponse.Fail(req.Id, err ?? "Could not connect shared printer.");
                }

                case "remove_printer":
                {
                    var printerName = GetStringParam(req.Params, "printerName") ?? string.Empty;
                    var (ok, err) = await _printerManager.RemovePrinterAsync(printerName);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { removed = true, printerName })
                        : BridgeResponse.Fail(req.Id, err ?? "Could not remove printer.");
                }

                case "open_windows_printers":
                {
                    _printerManager.OpenWindowsPrinterSettings();
                    return BridgeResponse.Ok(req.Id, new { opened = true });
                }

                case "get_logs":
                {
                    var lines = ReadRecentHostLogs();
                    return BridgeResponse.Ok(req.Id, new { lines });
                }

                case "list_local_folder_entries":
                {
                    var rootPath = GetStringParam(req.Params, "rootPath");
                    var subPath = GetStringParam(req.Params, "subPath") ?? string.Empty;
                    if (string.IsNullOrWhiteSpace(rootPath))
                        return BridgeResponse.Fail(req.Id, "Folder path is required.");

                    try
                    {
                        var rootFull = Path.GetFullPath(rootPath.Trim())
                            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                        if (!Directory.Exists(rootFull))
                            return BridgeResponse.Fail(req.Id, $"Folder '{rootFull}' was not found.");

                        if (WindowsSmbShareManager.IsSensitiveOrBroadDirectory(rootFull, out var blockReason))
                            return BridgeResponse.Fail(req.Id, blockReason ?? "Access to sensitive system or profile directories is blocked.");

                        // Allow-list enforcement: only permit browsing folders that are either
                        // explicitly authorized in NitroQ Security Policy or active non-special Windows SMB shares.
                        var secState = _serviceManager.GetStatus().Equals("Running", StringComparison.OrdinalIgnoreCase)
                            ? await _agentClient.GetSecurityControlStateAsync(_settingsService.Settings.AgentPort)
                            : null;
                        var smbShares = await _shareManager.GetSharedFoldersAsync();

                        static string NormDir(string p)
                        {
                            try
                            {
                                return Path.GetFullPath(p.Trim()).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                            }
                            catch
                            {
                                return string.Empty;
                            }
                        }

                        var inAuthorized = secState?.AuthorizedFolders.Any(f =>
                            string.Equals(NormDir(f.Path), rootFull, StringComparison.OrdinalIgnoreCase)) == true;
                        var inActiveShares = smbShares.Any(s =>
                            !s.IsSpecial && s.Exists && !s.IsSensitiveBlocked &&
                            string.Equals(NormDir(s.Path), rootFull, StringComparison.OrdinalIgnoreCase));

                        if (!inAuthorized && !inActiveShares)
                            return BridgeResponse.Fail(req.Id, "Folder is not an active NitroQ or Windows shared folder.");

                        var targetFull = string.IsNullOrWhiteSpace(subPath)
                            ? rootFull
                            : Path.GetFullPath(Path.Combine(rootFull, subPath.Trim()))
                                .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

                        if (!string.Equals(targetFull, rootFull, StringComparison.OrdinalIgnoreCase) &&
                            !targetFull.StartsWith(rootFull + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                        {
                            return BridgeResponse.Fail(req.Id, "Folder path cannot leave the selected shared root.");
                        }

                        if (!Directory.Exists(targetFull))
                            return BridgeResponse.Fail(req.Id, "Subfolder was not found.");

                        if ((File.GetAttributes(targetFull) & FileAttributes.ReparsePoint) != 0)
                            return BridgeResponse.Fail(req.Id, "Symbolic links and junction folders are blocked for security.");

                        var items = new List<object>();
                        var dirInfo = new DirectoryInfo(targetFull);

                        foreach (var dir in dirInfo.EnumerateDirectories()
                            .OrderBy(d => d.Name, StringComparer.OrdinalIgnoreCase))
                        {
                            try
                            {
                                if ((dir.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                                var rel = Path.GetRelativePath(rootFull, dir.FullName).Replace('\\', '/');
                                items.Add(new
                                {
                                    name = dir.Name,
                                    relativePath = rel,
                                    isDirectory = true,
                                    sizeBytes = 0L,
                                    lastModifiedUtc = dir.LastWriteTimeUtc,
                                    extension = string.Empty
                                });
                                if (items.Count >= 250) break;
                            }
                            catch { }
                        }

                        if (items.Count < 250)
                        {
                            foreach (var file in dirInfo.EnumerateFiles()
                                .OrderBy(f => f.Name, StringComparer.OrdinalIgnoreCase))
                            {
                                try
                                {
                                    if ((file.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                                    var rel = Path.GetRelativePath(rootFull, file.FullName).Replace('\\', '/');
                                    items.Add(new
                                    {
                                        name = file.Name,
                                        relativePath = rel,
                                        isDirectory = false,
                                        sizeBytes = file.Length,
                                        lastModifiedUtc = file.LastWriteTimeUtc,
                                        extension = file.Extension.TrimStart('.').ToLowerInvariant()
                                    });
                                    if (items.Count >= 250) break;
                                }
                                catch { }
                            }
                        }

                        return BridgeResponse.Ok(req.Id, new { currentPath = targetFull, entries = items });
                    }
                    catch (UnauthorizedAccessException)
                    {
                        return BridgeResponse.Fail(req.Id, "Windows denied permission to read this folder.");
                    }
                    catch (Exception ex)
                    {
                        return BridgeResponse.Fail(req.Id, $"Unable to read folder: {ex.Message}");
                    }
                }

                case "get_security_state":
                {
                    var state = await _agentClient.GetSecurityControlStateAsync(_settingsService.Settings.AgentPort);
                    return state != null
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, "Windows Agent security service is unavailable. Ensure service is running.");
                }

                case "set_file_sharing_enabled":
                {
                    var enabled = GetBoolParam(req.Params, "enabled") ?? false;
                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        enabled ? "Enable NitroQ Secure File Sharing" : "Disable NitroQ Secure File Sharing");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.SetFileSharingEnabledAsync(enabled, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to update file sharing switch.");
                }

                case "set_file_device_limit":
                {
                    var maxDevices = GetIntParam(req.Params, "maxFileDevices");
                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        $"Change maximum file-sharing device limit to {(maxDevices.HasValue ? maxDevices.Value.ToString() : "Unlimited")}");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.SetFileDeviceLimitAsync(maxDevices, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to update device limit.");
                }

                case "set_session_timeout":
                {
                    var mins = GetIntParam(req.Params, "minutes") ?? 15;
                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync($"Set mobile file access timeout to {mins} minutes");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.SetSessionTimeoutAsync(mins, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to update session timeout.");
                }

                case "generate_secure_file_qr":
                {
                    var targetDeviceId = GetStringParam(req.Params, "targetDeviceId");
                    var permStr = GetStringParam(req.Params, "permissionLevel") ?? "FilesRead";
                    var durationHours = GetIntParam(req.Params, "accessDurationHours");
                    var ipOverride = GetStringParam(req.Params, "ip");

                    if (!Enum.TryParse<DevicePermissionLevel>(permStr, true, out var perm) || perm == DevicePermissionLevel.PrintOnly)
                    {
                        perm = DevicePermissionLevel.FilesRead;
                    }

                    var (authOk, adminAccount, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        "Generate a single-use 60-second Secure File Access QR code");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var port = _settingsService.Settings.AgentPort;
                    var issued = await _agentClient.GenerateSecureFileQrAsync(targetDeviceId, perm, durationHours, port);
                    if (!issued.Success)
                        return BridgeResponse.Fail(req.Id, issued.Error ?? "Could not issue Secure File Access QR.");

                    await _pairingManager.RefreshAsync(ipOverride ?? _selectedPairingIp, probeAgent: true);
                    var hostIp = !string.IsNullOrWhiteSpace(ipOverride) ? ipOverride.Trim() : _pairingManager.SelectedIp;
                    var fingerprint = _agentClient.GetCertificateFingerprint();

                    var qrPayload =
                        $"universalprint://file-pair?token={Uri.EscapeDataString(issued.Secret)}" +
                        $"&host={Uri.EscapeDataString(hostIp)}" +
                        $"&port={port}" +
                        $"&cert={Uri.EscapeDataString(fingerprint)}" +
                        $"&perm={perm}" +
                        (!string.IsNullOrWhiteSpace(issued.TargetDeviceId)
                            ? $"&deviceId={Uri.EscapeDataString(issued.TargetDeviceId)}"
                            : string.Empty);

                    var qrPngBase64 = PairingManager.RenderQrPngBase64(qrPayload);

                    return BridgeResponse.Ok(req.Id, new
                    {
                        issued.TokenId,
                        issued.TargetDeviceId,
                        permissionLevel = issued.PermissionLevel.ToString(),
                        issued.CreatedAtUtc,
                        issued.ExpiresAtUtc,
                        qrPayload,
                        qrPngBase64,
                        verifiedAdmin = adminAccount ?? "Windows Administrator"
                    });
                }

                case "set_device_permission":
                {
                    var deviceId = GetStringParam(req.Params, "deviceId")?.Trim() ?? "";
                    var permStr = GetStringParam(req.Params, "permissionLevel") ?? "PrintOnly";
                    if (string.IsNullOrWhiteSpace(deviceId))
                        return BridgeResponse.Fail(req.Id, "Missing deviceId.");
                    if (!Enum.TryParse<DevicePermissionLevel>(permStr, true, out var perm))
                        return BridgeResponse.Fail(req.Id, "Invalid permissionLevel.");

                    List<string>? folders = null;
                    if (req.Params.HasValue && req.Params.Value.TryGetProperty("allowedFolderIds", out var fArr) && fArr.ValueKind == JsonValueKind.Array)
                    {
                        folders = fArr.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String)
                            .Select(x => x.GetString() ?? "").Where(s => !string.IsNullOrWhiteSpace(s)).ToList();
                    }

                    DateTime? expiresAt = null;
                    var expStr = GetStringParam(req.Params, "fileAccessExpiresAtUtc");
                    if (!string.IsNullOrWhiteSpace(expStr) && DateTime.TryParse(expStr, out var parsedExp))
                    {
                        expiresAt = parsedExp.ToUniversalTime();
                    }

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        $"Change device '{deviceId}' permission to {perm}");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.SetDevicePermissionAsync(deviceId, perm, folders, expiresAt, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Could not update device permission.");
                }

                case "revoke_file_access":
                {
                    var deviceId = GetStringParam(req.Params, "deviceId")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(deviceId))
                        return BridgeResponse.Fail(req.Id, "Missing deviceId.");

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        "Revoke file sharing access for mobile device");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.RevokeFileAccessAsync(deviceId, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to revoke file access.");
                }

                case "set_device_blocked":
                {
                    var deviceId = GetStringParam(req.Params, "deviceId")?.Trim() ?? "";
                    var blocked = GetBoolParam(req.Params, "blocked") ?? true;
                    if (string.IsNullOrWhiteSpace(deviceId))
                        return BridgeResponse.Fail(req.Id, "Missing deviceId.");

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync(
                        blocked ? "Block mobile device" : "Unblock mobile device");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.SetDeviceBlockedAsync(deviceId, blocked, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to update device block status.");
                }

                case "save_authorized_folder":
                {
                    var id = GetStringParam(req.Params, "id")?.Trim();
                    var name = GetStringParam(req.Params, "name")?.Trim() ?? "";
                    var path = GetStringParam(req.Params, "path")?.Trim() ?? "";
                    var modeStr = GetStringParam(req.Params, "accessMode")?.Trim() ?? "ReadOnly";
                    var mode = string.Equals(modeStr, "ReadWrite", StringComparison.OrdinalIgnoreCase)
                        ? FolderAccessMode.ReadWrite
                        : FolderAccessMode.ReadOnly;

                    var allowedIds = new List<string>();
                    if (req.Params.HasValue && req.Params.Value.TryGetProperty("allowedDeviceIds", out var arr) && arr.ValueKind == JsonValueKind.Array)
                    {
                        allowedIds = arr.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String)
                            .Select(x => x.GetString() ?? "").Where(s => !string.IsNullOrWhiteSpace(s)).ToList();
                    }

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync($"Authorize folder '{name}' for mobile file access");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var rule = new AuthorizedFolderRule
                    {
                        Id = string.IsNullOrWhiteSpace(id) ? Guid.NewGuid().ToString("N")[..12] : id,
                        Name = name,
                        Path = path,
                        AccessMode = mode,
                        AllowedDeviceIds = allowedIds
                    };

                    var (ok, state, err) = await _agentClient.SaveAuthorizedFolderAsync(rule, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to save authorized folder.");
                }

                case "remove_authorized_folder":
                {
                    var folderId = GetStringParam(req.Params, "folderId")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(folderId))
                        return BridgeResponse.Fail(req.Id, "Missing folderId.");

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync("Remove authorized shared folder");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, state, err) = await _agentClient.RemoveAuthorizedFolderAsync(folderId, _settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, state)
                        : BridgeResponse.Fail(req.Id, err ?? "Failed to remove authorized folder.");
                }

                case "clear_security_audit":
                {
                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync("Clear security audit logs");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var ok = await _agentClient.ClearSecurityAuditLogsAsync(_settingsService.Settings.AgentPort);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { cleared = true })
                        : BridgeResponse.Fail(req.Id, "Failed to clear security audit logs.");
                }

                case "get_shares":
                {
                    var shares = await _shareManager.GetSharedFoldersAsync();
                    return BridgeResponse.Ok(req.Id, shares);
                }

                case "pick_folder":
                {
                    var path = _folderPicker != null ? await _folderPicker() : null;
                    return BridgeResponse.Ok(req.Id, new
                    {
                        cancelled = string.IsNullOrWhiteSpace(path),
                        path = path ?? string.Empty
                    });
                }

                case "create_share":
                {
                    var name = GetStringParam(req.Params, "name")?.Trim() ?? "";
                    var path = GetStringParam(req.Params, "path")?.Trim() ?? "";
                    var desc = GetStringParam(req.Params, "description")?.Trim() ?? "NitroQ Shared Folder";
                    var accessStr = GetStringParam(req.Params, "accessLevel")?.Trim() ?? "ReadOnly";
                    var grantee = GetStringParam(req.Params, "grantee")?.Trim() ?? "Authenticated Users";

                    if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(path))
                        return BridgeResponse.Fail(req.Id, "Share name and folder path are required.");

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync($"Share Windows folder '{name}' on network");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var accessLevel = accessStr.ToLowerInvariant() switch
                    {
                        "readwrite" or "change" => ShareAccessLevel.ReadWrite,
                        "fullcontrol" or "full" => ShareAccessLevel.FullControl,
                        _ => ShareAccessLevel.ReadOnly
                    };

                    var (ok, error) = await _shareManager.CreateShareAsync(name, path, desc, accessLevel, grantee);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { created = true, name, path })
                        : BridgeResponse.Fail(req.Id, error ?? "Failed to create SMB share.");
                }

                case "remove_share":
                {
                    var name = GetStringParam(req.Params, "name")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(name))
                        return BridgeResponse.Fail(req.Id, "Share name is required.");

                    var (authOk, _, authErr) = await _adminAuth.AuthorizeAdminAsync($"Stop sharing Windows folder '{name}'");
                    if (!authOk)
                        return BridgeResponse.Fail(req.Id, authErr ?? "Administrator authentication failed.");

                    var (ok, error) = await _shareManager.RemoveShareAsync(name);
                    return ok
                        ? BridgeResponse.Ok(req.Id, new { removed = true, name })
                        : BridgeResponse.Fail(req.Id, error ?? "Failed to remove SMB share.");
                }

                case "open_folder":
                {
                    var path = GetStringParam(req.Params, "path")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(path))
                        return BridgeResponse.Fail(req.Id, "Folder path is required.");
                    _shareManager.OpenFolder(path);
                    return BridgeResponse.Ok(req.Id, new { opened = true });
                }

                case "get_pairing":
                {
                    var ip = GetStringParam(req.Params, "ip");
                    if (!string.IsNullOrWhiteSpace(ip)) _selectedPairingIp = ip.Trim();
                    var isRunning = _serviceManager.GetStatus().Equals("Running", StringComparison.OrdinalIgnoreCase);
                    await _pairingManager.RefreshAsync(_selectedPairingIp, probeAgent: isRunning);
                    return BridgeResponse.Ok(req.Id, BuildPairingDto());
                }

                case "rotate_pairing_code":
                {
                    var ip = GetStringParam(req.Params, "ip");
                    if (!string.IsNullOrWhiteSpace(ip)) _selectedPairingIp = ip.Trim();
                    await _pairingManager.RotateCodeAsync(_selectedPairingIp);
                    return BridgeResponse.Ok(req.Id, BuildPairingDto());
                }

                case "revoke_device":
                {
                    var deviceId = GetStringParam(req.Params, "deviceId")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(deviceId))
                        return BridgeResponse.Fail(req.Id, "Missing deviceId.");
                    var ok = await _pairingManager.RevokeDeviceAsync(deviceId);
                    return ok
                        ? BridgeResponse.Ok(req.Id, BuildPairingDto())
                        : BridgeResponse.Fail(req.Id, "Device not found or revocation failed.");
                }

                case "get_jobs":
                {
                    var isRunning = _serviceManager.GetStatus().Equals("Running", StringComparison.OrdinalIgnoreCase);
                    var jobs = await _historyService.GetHistoryAsync(includeAgentIpc: isRunning);
                    return BridgeResponse.Ok(req.Id, jobs);
                }

                case "pause_job":
                case "resume_job":
                case "cancel_job":
                {
                    var jobId = GetStringParam(req.Params, "jobId")?.Trim() ?? "";
                    if (string.IsNullOrWhiteSpace(jobId))
                        return BridgeResponse.Fail(req.Id, "Missing jobId.");
                    var verb = action.Replace("_job", "");
                    var res = await _agentClient.ControlPrintJobAsync(jobId, verb, _settingsService.Settings.AgentPort);
                    return res.Success
                        ? BridgeResponse.Ok(req.Id, res)
                        : BridgeResponse.Fail(req.Id, res.Error ?? res.Message ?? $"Could not {verb} job.");
                }

                case "clear_jobs":
                {
                    await _historyService.ClearHistoryAsync();
                    return BridgeResponse.Ok(req.Id, new { cleared = true });
                }

                case "get_settings":
                {
                    return BridgeResponse.Ok(req.Id, _settingsService.Settings);
                }

                case "save_settings":
                {
                    if (req.Params.HasValue)
                    {
                        var p = req.Params.Value;
                        if (p.TryGetProperty("startWithWindows", out var sw))
                            _settingsService.Settings.StartWithWindows = sw.GetBoolean();
                        if (p.TryGetProperty("minimizeToTrayOnClose", out var mt))
                            _settingsService.Settings.MinimizeToTrayOnClose = mt.GetBoolean();
                        if (p.TryGetProperty("startMinimized", out var sm))
                            _settingsService.Settings.StartMinimized = sm.GetBoolean();
                        if (p.TryGetProperty("darkMode", out var dm))
                            _settingsService.Settings.DarkMode = dm.GetBoolean();
                        if (p.TryGetProperty("updateManifestUrl", out var um) && um.ValueKind == JsonValueKind.String)
                            _settingsService.Settings.UpdateManifestUrl = (um.GetString() ?? string.Empty).Trim();
                    }
                    _settingsService.Save();
                    return BridgeResponse.Ok(req.Id, _settingsService.Settings);
                }

                case "check_for_updates":
                {
                    const string defaultReleaseFeedUrl =
                        "https://github.com/CaptainMASUD/nitro-q-mobile-printing-solution/releases/latest/download/latest.json";

                    var rawParamUrl = GetStringParam(req.Params, "manifestUrl")?.Trim();
                    var savedUrl = _settingsService.Settings.UpdateManifestUrl?.Trim();
                    var url = !string.IsNullOrWhiteSpace(rawParamUrl)
                        ? rawParamUrl
                        : (!string.IsNullOrWhiteSpace(savedUrl) ? savedUrl : defaultReleaseFeedUrl);
                    if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps)
                    {
                        return BridgeResponse.Fail(req.Id, "Enter a valid HTTPS update manifest URL (e.g. https://example.com/nitroq/version.json).");
                    }

                    using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };
                    var rawJson = await http.GetStringAsync(uri);
                    using var doc = JsonDocument.Parse(rawJson);
                    var root = doc.RootElement;

                    var currentVersion = GetCurrentHostVersion();
                    var latestVersion = root.TryGetProperty("version", out var vEl) && vEl.ValueKind == JsonValueKind.String
                        ? vEl.GetString()?.Trim().TrimStart('v', 'V') ?? string.Empty
                        : string.Empty;

                    var installerUrl = root.TryGetProperty("installerUrl", out var uEl) && uEl.ValueKind == JsonValueKind.String
                        ? uEl.GetString()?.Trim() ?? string.Empty
                        : string.Empty;
                    var sha256 = root.TryGetProperty("sha256", out var hEl) && hEl.ValueKind == JsonValueKind.String
                        ? hEl.GetString()?.Trim().ToLowerInvariant() ?? string.Empty
                        : string.Empty;

                    if (root.TryGetProperty("windows", out var winObj) && winObj.ValueKind == JsonValueKind.Object)
                    {
                        if (string.IsNullOrWhiteSpace(installerUrl) &&
                            winObj.TryGetProperty("url", out var wUrl) &&
                            wUrl.ValueKind == JsonValueKind.String)
                        {
                            installerUrl = wUrl.GetString()?.Trim() ?? string.Empty;
                        }
                        if (string.IsNullOrWhiteSpace(sha256) &&
                            winObj.TryGetProperty("sha256", out var wSha) &&
                            wSha.ValueKind == JsonValueKind.String)
                        {
                            sha256 = wSha.GetString()?.Trim().ToLowerInvariant() ?? string.Empty;
                        }
                    }

                    var notes = root.TryGetProperty("releaseNotes", out var nEl) && nEl.ValueKind == JsonValueKind.String
                        ? nEl.GetString()?.Trim() ?? string.Empty
                        : (root.TryGetProperty("summary", out var sEl) && sEl.ValueKind == JsonValueKind.String
                            ? sEl.GetString()?.Trim() ?? string.Empty
                            : string.Empty);

                    if (string.IsNullOrWhiteSpace(latestVersion))
                        return BridgeResponse.Fail(req.Id, "Update manifest is missing a version field.");

                    var updateAvailable = CompareSemVer(latestVersion, currentVersion) > 0;
                    var validInstaller = Uri.TryCreate(installerUrl, UriKind.Absolute, out var instUri) &&
                                         instUri.Scheme == Uri.UriSchemeHttps;
                    var validHash = sha256.Length == 64 && sha256.All(Uri.IsHexDigit);

                    return BridgeResponse.Ok(req.Id, new
                    {
                        currentVersion,
                        latestVersion,
                        updateAvailable,
                        installerUrl = validInstaller ? installerUrl : string.Empty,
                        sha256 = validHash ? sha256 : string.Empty,
                        hasVerifiedChecksum = validInstaller && validHash,
                        releaseNotes = notes
                    });
                }

                case "download_and_launch_update":
                {
                    var installerUrl = GetStringParam(req.Params, "installerUrl")?.Trim() ?? string.Empty;
                    var expectedSha = GetStringParam(req.Params, "sha256")?.Trim().ToLowerInvariant() ?? string.Empty;

                    if (!Uri.TryCreate(installerUrl, UriKind.Absolute, out var instUri) || instUri.Scheme != Uri.UriSchemeHttps)
                        return BridgeResponse.Fail(req.Id, "Installer URL must use HTTPS.");
                    if (expectedSha.Length != 64 || !expectedSha.All(Uri.IsHexDigit))
                        return BridgeResponse.Fail(req.Id, "A 64-character SHA-256 checksum is required before running an installer update.");

                    var tempExe = Path.Combine(Path.GetTempPath(), $"NitroQSetup-update-{Guid.NewGuid():N}.exe");
                    try
                    {
                        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(3) };
                        await using (var remoteStream = await http.GetStreamAsync(instUri))
                        await using (var fileStream = new FileStream(tempExe, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                        {
                            await remoteStream.CopyToAsync(fileStream);
                        }

                        byte[] actualBytes;
                        await using (var verifyStream = File.OpenRead(tempExe))
                        {
                            actualBytes = await SHA256.HashDataAsync(verifyStream);
                        }
                        var actualSha = Convert.ToHexString(actualBytes).ToLowerInvariant();
                        if (!CryptographicOperations.FixedTimeEquals(
                                System.Text.Encoding.ASCII.GetBytes(actualSha),
                                System.Text.Encoding.ASCII.GetBytes(expectedSha)))
                        {
                            File.Delete(tempExe);
                            return BridgeResponse.Fail(req.Id, "Downloaded update failed SHA-256 integrity verification and was deleted.");
                        }

                        Process.Start(new ProcessStartInfo
                        {
                            FileName = tempExe,
                            UseShellExecute = true
                        });
                        return BridgeResponse.Ok(req.Id, new { launched = true, path = tempExe });
                    }
                    catch (Exception ex)
                    {
                        try { if (File.Exists(tempExe)) File.Delete(tempExe); } catch { }
                        return BridgeResponse.Fail(req.Id, $"Update download failed: {ex.Message}");
                    }
                }

                case "copy_text":
                {
                    var text = GetStringParam(req.Params, "text") ?? string.Empty;
                    _clipboardSetter?.Invoke(text);
                    return BridgeResponse.Ok(req.Id, new { copied = true });
                }

                case "open_external_url":
                {
                    var url = GetStringParam(req.Params, "url")?.Trim() ?? "";
                    if (Uri.TryCreate(url, UriKind.Absolute, out var uri) &&
                        (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps))
                    {
                        Process.Start(new ProcessStartInfo { FileName = uri.ToString(), UseShellExecute = true });
                        return BridgeResponse.Ok(req.Id, new { opened = true });
                    }
                    return BridgeResponse.Fail(req.Id, "Invalid URL.");
                }

                default:
                    return BridgeResponse.Fail(req.Id, $"Unknown action: {req.Action}");
            }
        }
        catch (UnauthorizedAccessException ex)
        {
            return BridgeResponse.Fail(req.Id, ex.Message);
        }
        catch (Exception ex)
        {
            return BridgeResponse.Fail(req.Id, ex.Message);
        }
    }

    private async Task<object> BuildSnapshotAsync(string? ipOverride)
    {
        if (!string.IsNullOrWhiteSpace(ipOverride))
        {
            _selectedPairingIp = ipOverride.Trim();
        }

        var port = _settingsService.Settings.AgentPort;
        var discPort = _settingsService.Settings.DiscoveryPort;

        var serviceStatus = _serviceManager.GetStatus();
        _trayIconService.UpdateServiceStatus(serviceStatus);
        var isInstalled = _serviceManager.IsInstalled();
        var isRunning = string.Equals(serviceStatus, "Running", StringComparison.OrdinalIgnoreCase);

        var respondingTask = isRunning
            ? _agentClient.IsAgentRespondingAsync(port)
            : Task.FromResult(false);
        var pairingTask = _pairingManager.RefreshAsync(_selectedPairingIp, probeAgent: isRunning);
        var printersTask = GetMergedPrintersAsync(isRunning);
        var sharesTask = _shareManager.GetSharedFoldersAsync();
        var jobsTask = _historyService.GetHistoryAsync(includeAgentIpc: isRunning);
        var adaptersTask = Task.Run(() => _networkInfo.GetAdapters());
        var securityTask = isRunning
            ? _agentClient.GetSecurityControlStateAsync(port)
            : Task.FromResult<SecurityControlStateDto?>(null);

        await Task.WhenAll(respondingTask, pairingTask, printersTask, sharesTask, jobsTask, adaptersTask, securityTask);

        var isResponding = await respondingTask;
        var printers = await printersTask;
        var shares = await sharesTask;
        var jobs = await jobsTask;
        var adapters = await adaptersTask;
        var security = await securityTask;

        var conn = _networkInfo.GetConnectionInfo(port, discPort);
        conn.ServiceStatus = serviceStatus;
        conn.IsAgentResponding = isResponding;
        conn.CertificateSha256 = _agentClient.GetCertificateFingerprint();
        conn.ActivePairingCode = _pairingManager.ActivePairingCode;
        conn.PairedDevicesCount = _pairingManager.PairedDevices.Count;
        conn.PrintersCount = printers.Count;

        return new
        {
            serviceStatus,
            isInstalled,
            isAgentResponding = isResponding,
            preferredIp = _networkInfo.GetPreferredIp(),
            connectionInfo = conn,
            adapters,
            pairing = BuildPairingDto(),
            security,
            printers,
            peerHosts = _peerHostService.GetConnectedPeerHosts(),
            sharedFolders = shares,
            jobs,
            settings = _settingsService.Settings
        };
    }

    private async Task<List<PrinterInfo>> GetMergedPrintersAsync(bool queryAgent)
    {
        var localPrintersTask = _printerManager.GetInstalledPrintersAsync();
        var peerPrintersTask = _peerHostService.GetSyncedPeerPrintersAsync(forceRefresh: false);

        List<PrinterInfo> localPrinters;
        if (!queryAgent)
        {
            await Task.WhenAll(localPrintersTask, peerPrintersTask);
            localPrinters = await localPrintersTask;
        }
        else
        {
            var agentPrintersTask = _agentClient.GetAgentPrintersAsync(_settingsService.Settings.AgentPort);
            await Task.WhenAll(localPrintersTask, agentPrintersTask, peerPrintersTask);
            localPrinters = await localPrintersTask;
            var agentPrinters = await agentPrintersTask;

            if (agentPrinters.Count > 0)
            {
                var mergedLocal = new Dictionary<string, PrinterInfo>(StringComparer.OrdinalIgnoreCase);
                foreach (var ap in agentPrinters)
                {
                    mergedLocal[ap.Name] = ap;
                }
                foreach (var lp in localPrinters)
                {
                    // Keep per-user SMB/network printer connections (which LocalSystem cannot enumerate) visible to the user.
                    if (!mergedLocal.ContainsKey(lp.Name))
                    {
                        mergedLocal[lp.Name] = lp;
                    }
                }
                localPrinters = mergedLocal.Values.ToList();
            }
        }

        var peerPrinters = await peerPrintersTask;
        if (peerPrinters.Count == 0) return localPrinters;

        var usedNames = new HashSet<string>(localPrinters.Select(p => p.Name), StringComparer.OrdinalIgnoreCase);
        var result = new List<PrinterInfo>(localPrinters);

        foreach (var rp in peerPrinters)
        {
            if (usedNames.Contains(rp.Name))
            {
                rp.Name = $"{rp.Name} ({rp.RemoteHostName ?? "NitroQ PC"})";
            }
            usedNames.Add(rp.Name);
            result.Add(rp);
        }
        return result;
    }

    private object BuildPairingDto() => new
    {
        activePairingCode = _pairingManager.ActivePairingCode,
        selectedIp = _pairingManager.SelectedIp,
        pairingPayload = _pairingManager.PairingPayload,
        qrPngBase64 = _pairingManager.QrPngBase64,
        pairedDevices = _pairingManager.PairedDevices
    };

    private static string GetCurrentHostVersion()
    {
        var ver = Assembly.GetExecutingAssembly().GetName().Version;
        return ver != null ? $"{ver.Major}.{ver.Minor}.{Math.Max(0, ver.Build)}" : "2.0.0";
    }

    public static int CompareSemVer(string candidate, string current)
    {
        static int[] ParseParts(string v)
        {
            var clean = v.Trim().TrimStart('v', 'V').Split('-', '+')[0];
            return clean.Split('.')
                .Take(3)
                .Select(s => int.TryParse(s, out var n) ? n : 0)
                .ToArray();
        }

        var a = ParseParts(candidate);
        var b = ParseParts(current);
        for (var i = 0; i < 3; i++)
        {
            var av = i < a.Length ? a[i] : 0;
            var bv = i < b.Length ? b[i] : 0;
            if (av != bv) return av.CompareTo(bv);
        }
        return 0;
    }

    private static string? GetStringParam(JsonElement? el, string propName)
    {
        if (!el.HasValue || el.Value.ValueKind != JsonValueKind.Object) return null;
        return el.Value.TryGetProperty(propName, out var prop) && prop.ValueKind == JsonValueKind.String
            ? prop.GetString()
            : null;
    }

    private static int? GetIntParam(JsonElement? el, string propName)
    {
        if (!el.HasValue || el.Value.ValueKind != JsonValueKind.Object) return null;
        return el.Value.TryGetProperty(propName, out var prop) && prop.ValueKind == JsonValueKind.Number
            ? prop.GetInt32()
            : null;
    }

    private static bool? GetBoolParam(JsonElement? el, string propName)
    {
        if (!el.HasValue || el.Value.ValueKind != JsonValueKind.Object) return null;
        if (!el.Value.TryGetProperty(propName, out var prop)) return null;
        return prop.ValueKind == JsonValueKind.True ? true : prop.ValueKind == JsonValueKind.False ? false : null;
    }

    private static List<string> ReadRecentHostLogs()
    {
        var items = new List<string>();
        try
        {
            var hostLog = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "NitroQ",
                "host_bridge.log");
            if (File.Exists(hostLog))
            {
                items.AddRange(File.ReadLines(hostLog).TakeLast(30));
            }
        }
        catch { }

        if (OperatingSystem.IsWindows())
        {
            try
            {
                using var log = new EventLog("Application");
                var agentEvents = log.Entries
                    .Cast<EventLogEntry>()
                    .Where(e =>
                        (e.Source?.Contains("UniversalPrint", StringComparison.OrdinalIgnoreCase) ?? false) ||
                        (e.Message?.Contains("UniversalPrint", StringComparison.OrdinalIgnoreCase) ?? false))
                    .TakeLast(15)
                    .Select(e => $"[EventLog {e.TimeGenerated:HH:mm:ss} {e.EntryType}] {e.Message.Split('\n')[0].Trim()}");
                items.AddRange(agentEvents);
            }
            catch { }
        }

        if (items.Count == 0)
        {
            items.Add("No diagnostic log entries recorded yet.");
        }
        return items.TakeLast(40).ToList();
    }
}
