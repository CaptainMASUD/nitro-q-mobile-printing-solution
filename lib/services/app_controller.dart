import 'package:flutter/foundation.dart';
import '../models/print_host.dart';
import '../models/printer_device.dart';
import '../models/print_record.dart';
import 'app_storage.dart';
import 'ipp_service.dart';
import 'smb_service.dart';
import 'windows_connector_service.dart';

class AppController extends ChangeNotifier {
  AppController(this.storage);
  final AppStorage storage;
  List<PrinterDevice> printers = [];
  List<PrintHost> hosts = [];
  List<PrintRecord> history = [];
  String? defaultPrinterId;
  final Map<String, bool?> printerOnlineStatus = {};
  final Map<String, String> printerStatusLabel = {};
  bool refreshingPrinters = false;
  final ValueNotifier<bool> darkModeNotifier = ValueNotifier<bool>(false);
  bool get darkMode => darkModeNotifier.value;
  set darkMode(bool value) => darkModeNotifier.value = value;
  bool loaded = false;

  PrinterDevice? get defaultPrinter {
    for (final p in printers) {
      if (p.id == defaultPrinterId) return p;
    }
    return null;
  }

  Future<void> initialize() async {
    final rawPrinters = await storage.getPrinters();
    // Automatically deduplicate any existing printer records by host & share/queue
    final seen = <String>{};
    final deduped = <PrinterDevice>[];
    for (final p in rawPrinters) {
      final key = p.isIpp
          ? 'ipp:${p.host.trim().toLowerCase()}:${p.port}:${p.path.trim().toLowerCase()}'
          : 'smb:${p.host.trim().toLowerCase()}:${p.shareName.trim().toLowerCase()}';
      if (seen.add(key)) {
        deduped.add(p);
      }
    }
    printers = deduped;

    final loadedHosts = await storage.getHosts();
    for (var i = 0; i < loadedHosts.length; i++) {
      final token = await storage.getHostAuthToken(loadedHosts[i].id);
      if (token != null && token.isNotEmpty) {
        loadedHosts[i] = loadedHosts[i].copyWith(authToken: token);
      }
    }
    hosts = loadedHosts;
    history = await storage.getHistory();
    defaultPrinterId = await storage.getDefaultPrinterId();
    if (defaultPrinterId != null && !printers.any((p) => p.id == defaultPrinterId)) {
      defaultPrinterId = printers.isNotEmpty ? printers.first.id : null;
    }
    darkMode = await storage.getDarkMode();
    loaded = true;
    notifyListeners();
  }

  // --- Printer Management ---

  Future<void> savePrinter(PrinterDevice printer, {String? password}) async {
    // If a printer with matching id OR matching host + shareName exists, update in-place to prevent duplicate cards
    final pos = printers.indexWhere((p) =>
        p.id == printer.id ||
        (!p.isIpp &&
            !printer.isIpp &&
            p.host.trim().toLowerCase() == printer.host.trim().toLowerCase() &&
            p.shareName.trim().toLowerCase() == printer.shareName.trim().toLowerCase()));

    String effectiveId = printer.id;
    if (pos >= 0) {
      effectiveId = printers[pos].id;
      printers[pos] = printer.copyWith(id: effectiveId);
    } else {
      printers.insert(0, printer);
    }
    defaultPrinterId ??= effectiveId;

    final tasks = <Future<void>>[
      storage.savePrinters(printers),
      storage.setDefaultPrinterId(defaultPrinterId),
    ];

    if (password != null) {
      tasks.add(storage.savePrinterPassword(effectiveId, password));
    }
    if (printer.authToken != null && printer.authToken!.isNotEmpty) {
      tasks.add(storage.savePrinterAuthToken(effectiveId, printer.authToken!));
    }

    await Future.wait(tasks);
    notifyListeners();
  }

  Future<void> removePrinter(String id) async {
    printers.removeWhere((p) => p.id == id);
    if (defaultPrinterId == id) {
      defaultPrinterId = printers.isEmpty ? null : printers.first.id;
      await storage.setDefaultPrinterId(defaultPrinterId);
    }
    await Future.wait([
      storage.savePrinters(printers),
      storage.deletePrinterPassword(id),
      storage.deletePrinterAuthToken(id),
    ]);
    notifyListeners();
  }

  Future<String?> getPrinterPassword(String id) =>
      storage.getPrinterPassword(id);

  Future<void> setDefaultPrinter(String id) async {
    defaultPrinterId = id;
    await storage.setDefaultPrinterId(id);
    notifyListeners();
  }

  Future<void> toggleFavorite(PrinterDevice printer) =>
      savePrinter(printer.copyWith(isFavorite: !printer.isFavorite));

  // --- Print Host Management ---

  PrintHost? getHost(String id) {
    for (final h in hosts) {
      if (h.id == id) return h;
    }
    return null;
  }

  PrintHost? getHostForPrinter(PrinterDevice printer) {
    if (printer.hostId != null && printer.hostId!.isNotEmpty) {
      return getHost(printer.hostId!);
    }
    // Match by IP/hostname and connector port
    for (final h in hosts) {
      if (h.host == printer.host && h.port == printer.connectorPort) {
        return h;
      }
    }
    return null;
  }

  List<PrinterDevice> getPrintersForHost(String hostId) {
    return printers.where((p) => p.hostId == hostId).toList();
  }

  Future<void> saveHost(PrintHost host, {String? authToken}) async {
    final token = authToken ?? host.authToken;
    final hostToSave = host.copyWith(authToken: token);
    final pos = hosts.indexWhere((h) => h.id == host.id);
    if (pos >= 0) {
      hosts[pos] = hostToSave;
    } else {
      hosts.insert(0, hostToSave);
    }

    final tasks = <Future<void>>[
      storage.saveHosts(hosts),
    ];
    if (token.isNotEmpty) {
      tasks.add(storage.saveHostAuthToken(host.id, token));
    }

    await Future.wait(tasks);
    notifyListeners();
  }

  Future<void> removeHost(String id) async {
    hosts.removeWhere((h) => h.id == id);
    // Unlink any printers referencing this host
    for (var i = 0; i < printers.length; i++) {
      if (printers[i].hostId == id) {
        printers[i] = printers[i].copyWith(clearHostId: true);
      }
    }

    await Future.wait([
      storage.saveHosts(hosts),
      storage.savePrinters(printers),
      storage.deleteHostAuthToken(id),
    ]);
    notifyListeners();
  }

  Future<String?> getHostAuthToken(String hostId) =>
      storage.getHostAuthToken(hostId);

  Future<PrintHost> pairHost(PrintHost host, String pairingCode) async {
    final deviceId = await storage.getOrCreateInstallationId();
    final token = await const WindowsConnectorService().pairDevice(
      host.host,
      host.port,
      pairingCode: pairingCode,
      deviceId: deviceId,
      deviceName: 'Universal Print Android',
      certificateSha256: host.certificateSha256,
    );
    final paired = host.copyWith(
      authToken: token,
      secure: true,
      status: HostHealthStatus.unknown,
      statusMessage: 'Paired; health check required',
    );
    await saveHost(paired, authToken: token);
    return paired;
  }

  /// Returns true for built-in Windows virtual/software queues that should not
  /// clutter user printer lists when physical printers exist.
  static bool isVirtualWindowsQueue(String name) {
    final lower = name.trim().toLowerCase();
    return lower.contains('microsoft print to pdf') ||
        lower.contains('microsoft xps document writer') ||
        lower.contains('onenote') ||
        lower == 'fax';
  }

  /// Automatically adds or refreshes physical printers reported by [host],
  /// assigning a default printer if none is configured yet.
  Future<List<PrinterDevice>> syncPrintersFromHost(PrintHost host) async {
    final hardwareQueues = host.discoveredPrinters
        .where((q) => !isVirtualWindowsQueue(q.name))
        .toList();
    if (hardwareQueues.isEmpty) return const [];

    final synced = <PrinterDevice>[];
    final hadDefaultBefore = defaultPrinterId != null &&
        printers.any((p) => p.id == defaultPrinterId);
    String? preferredDefaultId;

    for (var i = 0; i < hardwareQueues.length; i++) {
      final q = hardwareQueues[i];
      final share =
          (q.shareName?.trim().isNotEmpty == true) ? q.shareName!.trim() : q.name;
      final existingIdx = printers.indexWhere((saved) {
        if (saved.isIpp) return false;
        final sameHost = (saved.hostId != null && saved.hostId == host.id) ||
            saved.host.trim().toLowerCase() == host.host.trim().toLowerCase();
        if (!sameHost) return false;
        return saved.shareName.trim().toLowerCase() == share.toLowerCase() ||
            saved.name.trim().toLowerCase() == q.name.trim().toLowerCase();
      });

      final effectiveToken =
          host.authToken.isNotEmpty ? host.authToken : null;
      final PrinterDevice target;
      if (existingIdx >= 0) {
        final current = printers[existingIdx];
        target = current.copyWith(
          host: host.host,
          shareName: share,
          useConnector: true,
          connectorPort: host.port,
          connectorSecure: host.secure,
          connectorCertificateSha256: host.certificateSha256,
          hostId: host.id,
          authToken: effectiveToken ?? current.authToken,
        );
      } else {
        final safeKey = share.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
        target = PrinterDevice(
          id: 'win_${host.id}_${safeKey}_$i',
          name: q.name,
          host: host.host,
          port: 445,
          type: PrinterType.windowsConnector,
          shareName: share,
          useConnector: true,
          connectorPort: host.port,
          connectorSecure: host.secure,
          connectorCertificateSha256: host.certificateSha256,
          hostId: host.id,
          authToken: effectiveToken,
        );
      }

      await savePrinter(target);
      final savedRecord = printers.firstWhere(
        (p) =>
            !p.isIpp &&
            p.host.trim().toLowerCase() == target.host.trim().toLowerCase() &&
            p.shareName.trim().toLowerCase() ==
                target.shareName.trim().toLowerCase(),
        orElse: () => target,
      );
      printerOnlineStatus[savedRecord.id] =
          !q.status.toLowerCase().contains('offline');
      printerStatusLabel[savedRecord.id] =
          q.status.isNotEmpty ? q.status : 'Ready';
      synced.add(savedRecord);

      if (q.isDefault || preferredDefaultId == null) {
        preferredDefaultId = savedRecord.id;
      }
    }

    if (preferredDefaultId != null &&
        (!hadDefaultBefore ||
            defaultPrinterId == null ||
            !printers.any((p) => p.id == defaultPrinterId))) {
      await setDefaultPrinter(preferredDefaultId);
    }

    return synced;
  }

  /// Matches LAN UDP beacons against paired hosts by pinned SHA-256 certificate
  /// and automatically updates rotated DHCP IP addresses and ports.
  Future<int> reconcileDiscoveredHosts(List<PrintHost> beacons) async {
    var updatedCount = 0;
    var printersChanged = false;

    for (final beacon in beacons) {
      final fp = beacon.certificateSha256.trim().toLowerCase();
      if (fp.isEmpty) continue;

      final hostIdx = hosts.indexWhere(
        (h) => h.certificateSha256.trim().toLowerCase() == fp,
      );
      if (hostIdx < 0) continue;

      final existing = hosts[hostIdx];
      if (existing.host == beacon.host && existing.port == beacon.port) {
        continue;
      }

      final oldHostIp = existing.host;
      final oldPort = existing.port;
      hosts[hostIdx] = existing.copyWith(
        host: beacon.host,
        port: beacon.port,
      );
      updatedCount++;

      for (var i = 0; i < printers.length; i++) {
        final p = printers[i];
        if (p.isIpp) continue;
        final matchesHost = p.hostId == existing.id ||
            (p.host == oldHostIp && p.connectorPort == oldPort);
        if (matchesHost) {
          printers[i] = p.copyWith(
            host: beacon.host,
            connectorPort: beacon.port,
            hostId: existing.id,
          );
          printersChanged = true;
        }
      }
    }

    if (updatedCount > 0) {
      final writes = <Future<void>>[storage.saveHosts(hosts)];
      if (printersChanged) writes.add(storage.savePrinters(printers));
      await Future.wait(writes);
      notifyListeners();
    }
    return updatedCount;
  }

  Future<void> updateHostStatus(
    String id,
    HostHealthStatus status, {
    String? message,
    int? latencyMs,
    String? osInfo,
    String? version,
    List<WindowsPrinterInfo>? discoveredPrinters,
  }) async {
    final pos = hosts.indexWhere((h) => h.id == id);
    if (pos >= 0) {
      hosts[pos] = hosts[pos].copyWith(
        status: status,
        statusMessage: message ?? hosts[pos].statusMessage,
        latencyMs: latencyMs,
        osInfo: osInfo ?? hosts[pos].osInfo,
        version: version ?? hosts[pos].version,
        lastChecked: DateTime.now(),
        discoveredPrinters: discoveredPrinters ?? hosts[pos].discoveredPrinters,
      );
      await storage.saveHosts(hosts);
      notifyListeners();
    }
  }

  // --- History & Theme ---

  Future<void> addRecord(PrintRecord record) async {
    history.insert(0, record);
    if (history.length > 100) history = history.take(100).toList();
    await storage.saveHistory(history);
    notifyListeners();
  }

  Future<void> updateRecord(
    String id, {
    String? status,
    String? details,
  }) async {
    final pos = history.indexWhere((r) => r.id == id);
    if (pos < 0) return;
    history[pos] = history[pos].copyWith(status: status, details: details);
    await storage.saveHistory(history);
    notifyListeners();
  }

  Future<void> refreshPrinterStatuses({
    WindowsConnectorService? connector,
    IppService? ipp,
    SmbService? smb,
  }) async {
    if (refreshingPrinters || printers.isEmpty) return;
    refreshingPrinters = true;
    notifyListeners();

    final effectiveConnector = connector ?? const WindowsConnectorService();
    final effectiveIpp = ipp ?? IppService();
    final effectiveSmb = smb ?? SmbService(connectorService: effectiveConnector);

    try {
      await Future.wait(
        printers.map((p) async {
          try {
            if (p.isIpp) {
              final cap = await effectiveIpp
                  .probe(p)
                  .timeout(const Duration(seconds: 3));
              final offline = cap.state.toLowerCase().contains('stopped') ||
                  cap.state.toLowerCase().contains('offline');
              printerOnlineStatus[p.id] = !offline;
              printerStatusLabel[p.id] = cap.state;
            } else if (p.useConnector) {
              final host = getHostForPrinter(p);
              var token = p.authToken;
              if ((token == null || token.isEmpty) && host != null) {
                token = await getHostAuthToken(host.id);
                if (token == null || token.isEmpty) token = host.authToken;
              }
              final res = await effectiveConnector.checkStatus(
                p.host,
                p.connectorPort,
                printerName: p.shareName.isNotEmpty ? p.shareName : p.name,
                authToken: token,
                secure: host?.secure ?? p.connectorSecure,
                certificateSha256: (host?.certificateSha256.isNotEmpty ?? false)
                    ? host!.certificateSha256
                    : p.connectorCertificateSha256,
                timeout: const Duration(seconds: 3),
              );
              final printerOffline = res.printerStatus.toLowerCase().contains('offline') ||
                  res.printerStatus.toLowerCase().contains('notfound');
              printerOnlineStatus[p.id] = res.isOnline && !printerOffline;
              printerStatusLabel[p.id] = res.isOnline
                  ? (res.printerStatus.isNotEmpty ? res.printerStatus : 'Ready')
                  : (res.isUnauthorized ? 'Needs Pairing' : 'Offline');
              if (host != null) {
                final nextStatus = res.isOnline
                    ? HostHealthStatus.online
                    : (res.isUnauthorized
                        ? HostHealthStatus.unauthorized
                        : HostHealthStatus.error);
                final idx = hosts.indexWhere((h) => h.id == host.id);
                if (idx >= 0) {
                  hosts[idx] = hosts[idx].copyWith(
                    status: nextStatus,
                    latencyMs: res.latencyMs,
                    lastChecked: DateTime.now(),
                  );
                }
              }
            } else {
              final smbRes = await effectiveSmb
                  .testConnection(p)
                  .timeout(const Duration(seconds: 3));
              printerOnlineStatus[p.id] = smbRes.isReachable;
              printerStatusLabel[p.id] =
                  smbRes.isReachable ? (smbRes.dialect ?? 'Online') : 'Offline';
            }
          } catch (_) {
            printerOnlineStatus[p.id] = false;
            printerStatusLabel[p.id] = 'Offline';
          }
        }),
      );
      if (hosts.isNotEmpty) {
        await storage.saveHosts(hosts);
      }
    } finally {
      refreshingPrinters = false;
      notifyListeners();
    }
  }

  Future<void> clearHistory() async {
    history.clear();
    await storage.clearHistory();
    notifyListeners();
  }

  Future<void> setDarkMode(bool value) async {
    darkModeNotifier.value = value;
    await storage.setDarkMode(value);
    notifyListeners();
  }

  @override
  void dispose() {
    darkModeNotifier.dispose();
    super.dispose();
  }
}
