import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/print_host.dart';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import '../models/printer_health.dart';
import '../models/print_record.dart';
import 'app_storage.dart';
import 'document_vault_service.dart';
import 'file_security_service.dart';
import 'ipp_service.dart';
import 'local_notification_service.dart';
import 'shared_intent_service.dart';
import 'smb_service.dart';
import 'windows_connector_service.dart';

class AppController extends ChangeNotifier {
  AppController(
    this.storage, {
    DocumentVaultService? vault,
    LocalNotificationService? localNotifications,
    FileSecurityService? fileSecurity,
  })  : vault = vault ?? DocumentVaultService(inMemory: storage.isInMemory),
        localNotifications =
            localNotifications ?? const LocalNotificationService(),
        fileSecurity = fileSecurity ?? FileSecurityService(storage);

  final AppStorage storage;
  final DocumentVaultService vault;
  final LocalNotificationService localNotifications;
  final FileSecurityService fileSecurity;

  List<PrinterDevice> printers = [];
  List<PrintHost> hosts = [];
  List<PrintRecord> history = [];
  List<JobNotificationItem> notifications = [];
  List<SmartPrintPreset> presets = [];
  String? defaultPrinterId;
  final Map<String, bool?> printerOnlineStatus = {};
  final Map<String, String> printerStatusLabel = {};
  final Map<String, PrinterLiveHealth> printerHealth = {};
  bool refreshingPrinters = false;
  final ValueNotifier<bool> darkModeNotifier = ValueNotifier<bool>(false);
  bool get darkMode => darkModeNotifier.value;
  set darkMode(bool value) => darkModeNotifier.value = value;
  bool loaded = false;

  // Retry & retention preferences
  bool autoRetryEnabled = true;
  int maxRetryAttempts = 3;
  int retryIntervalSeconds = 15;
  int cachedDocRetentionHours = 24;

  int get effectiveMaxRetries => autoRetryEnabled ? maxRetryAttempts : 0;
  int get unreadNotificationCount =>
      notifications.where((n) => !n.isRead).length;
  int get activeJobsCount =>
      history.where((r) => r.isActiveQueueItem).length;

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
    notifications = JobNotificationItem.decodeAll(await storage.getRawNotifications());
    presets = SmartPrintPreset.decodeAll(await storage.getRawPresets());
    final jobSettings = await storage.getJobSettings();
    autoRetryEnabled = jobSettings['autoRetryEnabled'] as bool? ?? true;
    maxRetryAttempts =
        ((jobSettings['maxRetryAttempts'] as num?)?.toInt() ?? 3).clamp(1, 5);
    retryIntervalSeconds =
        ((jobSettings['retryIntervalSeconds'] as num?)?.toInt() ?? 15).clamp(5, 120);
    cachedDocRetentionHours =
        ((jobSettings['cachedDocRetentionHours'] as num?)?.toInt() ?? 24).clamp(1, 168);

    defaultPrinterId = await storage.getDefaultPrinterId();
    if (defaultPrinterId != null && !printers.any((p) => p.id == defaultPrinterId)) {
      defaultPrinterId = printers.isNotEmpty ? printers.first.id : null;
    }
    darkMode = await storage.getDarkMode();
    loaded = true;
    notifyListeners();
    unawaited(syncPrintersToSystemSpooler());
    await purgeExpiredVaultFiles();
  }

  /// Mirrors saved printer metadata to the Android System PrintService cache so
  /// Chrome, Gmail, and File Manager show up-to-date printers in the OS dialog.
  Future<void> syncPrintersToSystemSpooler() async {
    if (storage.isInMemory) return;
    final payload = [
      for (final p in printers)
        <String, dynamic>{
          'id': p.id,
          'name': p.name,
          'host': p.host,
          'type': p.type.name,
          if (p.capabilities?.supportsColor != null)
            'supportsColor': p.capabilities!.supportsColor,
          if (p.capabilities?.supportsDuplex != null)
            'supportsDuplex': p.capabilities!.supportsDuplex,
          'supportedPaperSizes':
              p.capabilities?.supportedPaperSizes ?? const ['A4', 'Letter'],
          'isDefault': p.id == defaultPrinterId,
          'isOnline': printerOnlineStatus[p.id] != false,
        },
    ];
    await SharedIntentService.syncSystemPrinters(payload);
  }

  PrinterDevice? getPrinterById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in printers) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> saveJobSettings({
    bool? autoRetryEnabled,
    int? maxRetryAttempts,
    int? retryIntervalSeconds,
    int? cachedDocRetentionHours,
  }) async {
    if (autoRetryEnabled != null) this.autoRetryEnabled = autoRetryEnabled;
    if (maxRetryAttempts != null) {
      this.maxRetryAttempts = maxRetryAttempts.clamp(1, 5);
    }
    if (retryIntervalSeconds != null) {
      this.retryIntervalSeconds = retryIntervalSeconds.clamp(5, 120);
    }
    if (cachedDocRetentionHours != null) {
      this.cachedDocRetentionHours = cachedDocRetentionHours.clamp(1, 168);
    }
    await storage.saveJobSettings({
      'autoRetryEnabled': this.autoRetryEnabled,
      'maxRetryAttempts': this.maxRetryAttempts,
      'retryIntervalSeconds': this.retryIntervalSeconds,
      'cachedDocRetentionHours': this.cachedDocRetentionHours,
    });
    notifyListeners();
  }

  Future<void> purgeExpiredVaultFiles() async {
    final pinned = history
        .where((r) =>
            (r.isActiveQueueItem || r.isOffline) &&
            r.cachedPdfFileName != null)
        .map((r) => r.cachedPdfFileName!)
        .toSet();
    final removed = await vault.purgeExpired(pinnedFileNames: pinned);
    if (removed.isEmpty) return;
    final removedSet = removed.toSet();
    var changed = false;
    for (var i = 0; i < history.length; i++) {
      final f = history[i].cachedPdfFileName;
      if (f != null && removedSet.contains(f)) {
        history[i] = history[i].copyWith(clearCachedPdfFileName: true);
        changed = true;
      }
    }
    if (changed) {
      await storage.saveHistory(history);
      notifyListeners();
    }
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
    unawaited(syncPrintersToSystemSpooler());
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
    unawaited(syncPrintersToSystemSpooler());
    notifyListeners();
  }

  Future<String?> getPrinterPassword(String id) =>
      storage.getPrinterPassword(id);

  Future<void> setDefaultPrinter(String id) async {
    defaultPrinterId = id;
    await storage.setDefaultPrinterId(id);
    unawaited(syncPrintersToSystemSpooler());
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
      fileSecurity.lockHost(id),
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
      deviceName: 'NitroQ Android',
      certificateSha256: host.certificateSha256,
    );
    final paired = host.copyWith(
      authToken: token,
      secure: true,
      deviceId: deviceId,
      permissionLevel:
          host.permissionLevel == 'PrintOnly' ? 'PrintOnly' : host.permissionLevel,
      status: HostHealthStatus.unknown,
      statusMessage: 'Paired (Print Only default); health check required',
    );
    await saveHost(paired, authToken: token);
    return paired;
  }

  final Set<String> _hostsNeedingServerPinSetup = {};

  bool needsServerFilePinSetup(String hostId) =>
      _hostsNeedingServerPinSetup.contains(hostId);

  void markServerFilePinConfigured(String hostId) =>
      _hostsNeedingServerPinSetup.remove(hostId);

  Future<PrintHost> pairHostForFileAccess(
    PrintHost host, {
    required String qrToken,
    WindowsConnectorService connector = const WindowsConnectorService(),
  }) async {
    if (host.authToken.isEmpty) {
      throw FileAccessSecurityException(
        'Pair this Windows PC with Standard Printer QR or PIN before activating Secure File Access.',
        statusCode: 401,
        code: 'PAIR_FIRST_REQUIRED',
      );
    }
    final deviceId = (host.deviceId != null && host.deviceId!.isNotEmpty)
        ? host.deviceId!
        : await storage.getOrCreateInstallationId();
    final res = await connector.redeemSecureFileQr(
      host.host,
      host.port,
      qrToken: qrToken,
      deviceId: deviceId,
      deviceName: 'NitroQ Android',
      certificateSha256: host.certificateSha256,
      authToken: host.authToken,
    );
    final effectiveToken =
        (res.authToken != null && res.authToken!.isNotEmpty)
            ? res.authToken!
            : host.authToken;

    final updated = host.copyWith(
      authToken: effectiveToken,
      secure: true,
      deviceId: res.deviceId ?? deviceId,
      permissionLevel: res.permissionLevel,
      fileSharingEnabled: res.fileSharingEnabled,
      isBlocked: false,
      fileAccessExpiresAt: res.fileAccessExpiresAtUtc,
      clearFileAccessExpiresAt: res.fileAccessExpiresAtUtc == null,
      sessionTimeoutMinutes: res.sessionTimeoutMinutes,
      status: HostHealthStatus.online,
      statusMessage: 'Authorized for ${res.permissionLevel}',
      lastChecked: DateTime.now(),
    );

    await saveHost(updated, authToken: effectiveToken);
    if (res.hasFilePinConfigured) {
      _hostsNeedingServerPinSetup.remove(updated.id);
    } else {
      _hostsNeedingServerPinSetup.add(updated.id);
    }
    if (res.fileSessionToken != null && res.fileSessionToken!.isNotEmpty) {
      await fileSecurity.markUnlocked(updated.id, res.fileSessionToken!);
    }
    return updated;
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
          capabilities: q.toCapabilities(),
          groupName: current.groupName.isEmpty && host.siteLabel.isNotEmpty
              ? host.siteLabel
              : current.groupName,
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
          capabilities: q.toCapabilities(),
          groupName: host.siteLabel,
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
      final fp = WindowsConnectorService.normalizeCertificateFingerprint(
        beacon.certificateSha256,
      );
      if (fp.isEmpty) continue;

      final hostIdx = hosts.indexWhere(
        (h) =>
            WindowsConnectorService.normalizeCertificateFingerprint(
              h.certificateSha256,
            ) ==
            fp,
      );
      if (hostIdx < 0) continue;

      final existing = hosts[hostIdx];
      final altChanged = beacon.alternateHosts.isNotEmpty &&
          beacon.alternateHosts.join(',') != existing.alternateHosts.join(',');
      if (existing.host == beacon.host &&
          existing.port == beacon.port &&
          !altChanged) {
        continue;
      }

      final oldHostIp = existing.host;
      final oldPort = existing.port;
      hosts[hostIdx] = existing.copyWith(
        host: beacon.host,
        port: beacon.port,
        alternateHosts: beacon.alternateHosts.isNotEmpty
            ? beacon.alternateHosts
            : existing.alternateHosts,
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
    ConnectorStatusResult? statusResult,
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
        permissionLevel:
            statusResult != null && status == HostHealthStatus.online
                ? statusResult.permissionLevel
                : (statusResult?.isBlocked == true
                    ? 'PrintOnly'
                    : hosts[pos].permissionLevel),
        fileSharingEnabled:
            statusResult != null && status == HostHealthStatus.online
                ? statusResult.fileSharingEnabled
                : (statusResult?.isBlocked == true
                    ? false
                    : hosts[pos].fileSharingEnabled),
        isBlocked: statusResult?.isBlocked ?? hosts[pos].isBlocked,
        fileAccessExpiresAt: statusResult != null
            ? statusResult.fileAccessExpiresAtUtc
            : hosts[pos].fileAccessExpiresAt,
        clearFileAccessExpiresAt: statusResult != null &&
            statusResult.fileAccessExpiresAtUtc == null,
        sessionTimeoutMinutes: statusResult?.sessionTimeoutMinutes ??
            hosts[pos].sessionTimeoutMinutes,
        officeConversionAvailable: statusResult != null && status == HostHealthStatus.online
            ? statusResult.officeConversionAvailable
            : hosts[pos].officeConversionAvailable,
        deviceId: statusResult?.deviceId ?? hosts[pos].deviceId,
      );
      if (!hosts[pos].hasFileAccess) {
        await fileSecurity.lockHost(hosts[pos].id);
      }
      await storage.saveHosts(hosts);
      notifyListeners();
    }
  }

  Future<void> downgradeHostToPrintOnly(String hostId, {bool blocked = false}) async {
    final pos = hosts.indexWhere((h) => h.id == hostId);
    if (pos >= 0) {
      hosts[pos] = hosts[pos].copyWith(
        permissionLevel: 'PrintOnly',
        fileSharingEnabled: false,
        isBlocked: blocked ? true : hosts[pos].isBlocked,
        clearFileAccessExpiresAt: true,
      );
      await fileSecurity.lockHost(hostId);
      await storage.saveHosts(hosts);
      notifyListeners();
    }
  }

  // --- History, Notifications & Theme ---

  Future<void> addRecord(PrintRecord record) async {
    history.insert(0, record);
    if (history.length > 200) history = history.take(200).toList();
    await storage.saveHistory(history);
    notifyListeners();
  }

  Future<void> upsertRecord(PrintRecord record) async {
    final pos = history.indexWhere(
      (r) =>
          r.id == record.id ||
          (record.jobUuid != null &&
              r.jobUuid != null &&
              r.jobUuid == record.jobUuid),
    );
    if (pos >= 0) {
      history[pos] = record;
    } else {
      history.insert(0, record);
      if (history.length > 200) history = history.take(200).toList();
    }
    await storage.saveHistory(history);
    notifyListeners();
  }

  Future<void> patchRecord(
    String id,
    PrintRecord Function(PrintRecord current) transform,
  ) async {
    final pos = history.indexWhere((r) => r.id == id || r.jobUuid == id);
    if (pos < 0) return;
    history[pos] = transform(history[pos]);
    await storage.saveHistory(history);
    notifyListeners();
  }

  Future<void> removeRecord(String id) async {
    final pos = history.indexWhere((r) => r.id == id || r.jobUuid == id);
    if (pos < 0) return;
    final removed = history.removeAt(pos);
    await Future.wait([
      storage.saveHistory(history),
      if (removed.cachedPdfFileName != null)
        vault.deletePdf(removed.cachedPdfFileName),
    ]);
    notifyListeners();
  }

  Future<void> updateRecord(
    String id, {
    String? status,
    String? details,
  }) async {
    await patchRecord(
      id,
      (current) => current.copyWith(status: status, details: details),
    );
  }

  Future<void> emitNotificationForRecord(PrintRecord record) async {
    final norm = record.status.trim().toLowerCase();
    if (record.notificationEmittedStatus == norm) return;
    final isNotifiable = norm == 'completed' ||
        norm == 'printed' ||
        norm == 'sent to printer' ||
        norm == 'senttoprinter' ||
        norm == 'paused' ||
        norm == 'cancelled' ||
        norm == 'canceled' ||
        norm == 'failed' ||
        record.isFailed;
    if (!isNotifiable) return;

    final item = LocalNotificationService.buildTransitionAlert(
      jobId: record.effectiveJobId,
      documentName: record.fileName,
      printerName: record.destination,
      status: record.status,
      confirmedPrinted: record.confirmedPrinted,
      errorMessage: record.errorMessage,
    );

    notifications.removeWhere((n) => n.id == item.id);
    notifications.insert(0, item);
    if (notifications.length > 50) {
      notifications = notifications.take(50).toList();
    }

    await patchRecord(
      record.id,
      (curr) => curr.copyWith(notificationEmittedStatus: norm),
    );
    await storage.saveRawNotifications(
      JobNotificationItem.encodeAll(notifications),
    );
    notifyListeners();
    await localNotifications.dispatchOsNotification(item);
  }

  Future<void> markAllNotificationsRead() async {
    if (!notifications.any((n) => !n.isRead)) return;
    notifications = notifications.map((n) => n.copyWith(isRead: true)).toList();
    await storage.saveRawNotifications(
      JobNotificationItem.encodeAll(notifications),
    );
    notifyListeners();
  }

  Future<void> clearNotifications() async {
    notifications.clear();
    await storage.saveRawNotifications('[]');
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
      var printersDirty = false;
      await Future.wait(
        printers.map((p) async {
          try {
            if (p.isIpp) {
              final cap = await effectiveIpp
                  .probe(p)
                  .timeout(const Duration(seconds: 3));
              final health = cap.toLiveHealth();
              printerHealth[p.id] = health;
              printerOnlineStatus[p.id] = health.isOnline;
              printerStatusLabel[p.id] = health.statusLabel;

              final nextCaps = cap.toPrinterCapabilities();
              final pIdx = printers.indexWhere((x) => x.id == p.id);
              if (pIdx >= 0) {
                printers[pIdx] = printers[pIdx].copyWith(capabilities: nextCaps);
                printersDirty = true;
              }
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
              final health = res.liveHealth;
              if (health != null) {
                printerHealth[p.id] = health;
                printerOnlineStatus[p.id] = res.isOnline && health.isOnline;
                printerStatusLabel[p.id] = res.isOnline
                    ? health.statusLabel
                    : (res.isUnauthorized ? 'Needs Pairing' : 'Offline');
                if (health.capabilities != null) {
                  final pIdx = printers.indexWhere((x) => x.id == p.id);
                  if (pIdx >= 0) {
                    printers[pIdx] = printers[pIdx].copyWith(
                      capabilities: health.capabilities,
                    );
                    printersDirty = true;
                  }
                }
              } else {
                final printerOffline =
                    res.printerStatus.toLowerCase().contains('offline') ||
                    res.printerStatus.toLowerCase().contains('notfound');
                printerOnlineStatus[p.id] = res.isOnline && !printerOffline;
                printerStatusLabel[p.id] = res.isOnline
                    ? (res.printerStatus.isNotEmpty ? res.printerStatus : 'Ready')
                    : (res.isUnauthorized ? 'Needs Pairing' : 'Offline');
              }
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
                    permissionLevel: res.isOnline
                        ? res.permissionLevel
                        : (res.isBlocked ? 'PrintOnly' : hosts[idx].permissionLevel),
                    fileSharingEnabled: res.isOnline
                        ? res.fileSharingEnabled
                        : (res.isBlocked ? false : hosts[idx].fileSharingEnabled),
                    isBlocked: res.isBlocked,
                    fileAccessExpiresAt: res.fileAccessExpiresAtUtc,
                    clearFileAccessExpiresAt:
                        res.isOnline && res.fileAccessExpiresAtUtc == null,
                    sessionTimeoutMinutes: res.sessionTimeoutMinutes,
                    officeConversionAvailable: res.isOnline
                        ? res.officeConversionAvailable
                        : hosts[idx].officeConversionAvailable,
                    deviceId: res.deviceId ?? hosts[idx].deviceId,
                  );
                  if (!hosts[idx].hasFileAccess) {
                    await fileSecurity.lockHost(hosts[idx].id);
                  }
                }
              }
            } else {
              final smbRes = await effectiveSmb
                  .testConnection(p)
                  .timeout(const Duration(seconds: 3));
              printerOnlineStatus[p.id] = smbRes.isReachable;
              printerStatusLabel[p.id] =
                  smbRes.isReachable ? (smbRes.dialect ?? 'Online') : 'Offline';
              printerHealth[p.id] = PrinterLiveHealth(
                isOnline: smbRes.isReachable,
                statusLabel: printerStatusLabel[p.id]!,
                lastChecked: DateTime.now(),
              );
            }
          } catch (_) {
            printerOnlineStatus[p.id] = false;
            printerStatusLabel[p.id] = 'Offline';
            printerHealth[p.id] = PrinterLiveHealth(
              isOnline: false,
              statusLabel: 'Offline',
              lastChecked: DateTime.now(),
            );
          }
        }),
      );
      if (hosts.isNotEmpty) {
        await storage.saveHosts(hosts);
      }
      if (printersDirty) {
        await storage.savePrinters(printers);
      }
      unawaited(syncPrintersToSystemSpooler());
    } finally {
      refreshingPrinters = false;
      notifyListeners();
    }
  }

  /// Automatically updates IP address / port on saved IPP printers whose router
  /// DHCP lease changed, matching by mDNS service identity or printer name + port.
  Future<int> reconcileDiscoveredIppPrinters(
    List<PrinterDevice> discoveredIpp,
  ) async {
    var updated = 0;
    for (final found in discoveredIpp) {
      if (!found.isIpp) continue;
      final idx = printers.indexWhere((saved) {
        if (!saved.isIpp) return false;
        if (saved.serviceIdentity != null &&
            found.serviceIdentity != null &&
            saved.serviceIdentity == found.serviceIdentity) {
          return true;
        }
        return saved.name.trim().toLowerCase() ==
                found.name.trim().toLowerCase() &&
            saved.port == found.port &&
            saved.secure == found.secure;
      });
      if (idx < 0) continue;
      final current = printers[idx];
      if (current.host == found.host &&
          current.serviceIdentity == found.serviceIdentity) {
        continue;
      }
      printers[idx] = current.copyWith(
        host: found.host,
        port: found.port,
        serviceIdentity: found.serviceIdentity ?? current.serviceIdentity,
      );
      updated++;
    }
    if (updated > 0) {
      await storage.savePrinters(printers);
      notifyListeners();
    }
    return updated;
  }

  /// Ranks saved printers for smart recommendation based on availability,
  /// faults, favorite/default preference, paper compatibility, and active queue.
  ({List<PrinterDevice> ranked, String? recommendedId}) rankPrintersForDocument({
    PrintJobOptions options = const PrintJobOptions(),
  }) {
    if (printers.isEmpty) {
      return (ranked: const [], recommendedId: null);
    }

    int scoreFor(PrinterDevice p) {
      final online = printerOnlineStatus[p.id];
      final health = printerHealth[p.id];
      var score = 0;

      if (online == true) {
        score += 100;
      } else if (online == null) {
        score += 40;
      } else {
        score -= 100;
      }

      if (health != null) {
        if (health.hasCriticalFault) score -= 120;
        if (health.isTonerLow) score -= 10;
        score -= health.activeJobs.clamp(0, 10) * 4;
      }

      if (p.id == defaultPrinterId) score += 35;
      if (p.isFavorite) score += 25;

      final caps = health?.capabilities ?? p.capabilities;
      if (caps != null) {
        if (p.isIpp && !caps.acceptsPdf) score -= 60;
        if (caps.supportedPaperSizes.contains(options.paperSize.label)) {
          score += 15;
        }
      }
      return score;
    }

    final ranked = [...printers]..sort((a, b) => scoreFor(b).compareTo(scoreFor(a)));
    final top = ranked.first;
    final topHealth = printerHealth[top.id];
    final topOnline = printerOnlineStatus[top.id] != false;
    final isRecommendable = topOnline && !(topHealth?.hasCriticalFault ?? false);

    return (
      ranked: ranked,
      recommendedId: isRecommendable ? top.id : null,
    );
  }

  /// Returns saved printers sorted with Default first, then Favorites, then Online.
  List<PrinterDevice> get sortedPrinters {
    final copy = [...printers];
    copy.sort((a, b) {
      final aDef = a.id == defaultPrinterId ? 1 : 0;
      final bDef = b.id == defaultPrinterId ? 1 : 0;
      if (aDef != bDef) return bDef.compareTo(aDef);
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      final aOn = printerOnlineStatus[a.id] == true ? 1 : 0;
      final bOn = printerOnlineStatus[b.id] == true ? 1 : 0;
      if (aOn != bOn) return bOn.compareTo(aOn);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return copy;
  }

  List<String> get printerGroups {
    final groups = <String>{};
    for (final p in printers) {
      final g = p.groupName.trim();
      if (g.isNotEmpty) groups.add(g);
    }
    final list = groups.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  Future<void> savePreset(SmartPrintPreset preset) async {
    final idx = presets.indexWhere((p) => p.id == preset.id);
    if (idx >= 0) {
      presets[idx] = preset;
    } else {
      presets.insert(0, preset);
    }
    await storage.saveRawPresets(SmartPrintPreset.encodeAll(presets));
    notifyListeners();
  }

  Future<void> deletePreset(String id) async {
    presets.removeWhere((p) => p.id == id);
    await storage.saveRawPresets(SmartPrintPreset.encodeAll(presets));
    notifyListeners();
  }

  /// Finds an alternative online printer if [printer]'s Windows Host is offline.
  PrinterDevice? getBackupPrinterForOfflineHost(PrinterDevice printer) {
    if (printer.isIpp) return null;
    final currentOnline = printerOnlineStatus[printer.id];
    if (currentOnline != false) return null;

    // 1. Exact same printer name on another online Windows Host
    final sameModel = printers.where((p) =>
        p.id != printer.id &&
        printerOnlineStatus[p.id] == true &&
        p.name.trim().toLowerCase() == printer.name.trim().toLowerCase()).firstOrNull;
    if (sameModel != null) return sameModel;

    // 2. Any online printer in the same group
    if (printer.groupName.trim().isNotEmpty) {
      return printers.where((p) =>
          p.id != printer.id &&
          printerOnlineStatus[p.id] == true &&
          p.groupName.trim().toLowerCase() ==
              printer.groupName.trim().toLowerCase()).firstOrNull;
    }
    return null;
  }

  Future<void> clearHistory({bool keepActiveQueue = true}) async {
    if (keepActiveQueue) {
      final removed = history.where((r) => !r.isActiveQueueItem).toList();
      history = history.where((r) => r.isActiveQueueItem).toList();
      await storage.saveHistory(history);
      for (final r in removed) {
        if (r.cachedPdfFileName != null) {
          await vault.deletePdf(r.cachedPdfFileName);
        }
      }
    } else {
      history.clear();
      await storage.clearHistory();
      await vault.clearAll();
    }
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
