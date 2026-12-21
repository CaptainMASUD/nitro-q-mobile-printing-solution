import 'dart:convert';
import '../models/host_models.dart';
import 'host_bridge_stub.dart' if (dart.library.js_interop) 'host_bridge_web.dart' as platform;

typedef RawBridgeCaller = Future<String> Function(String action, String paramsJson);

class HostBridgeException implements Exception {
  HostBridgeException(this.message);
  final String message;

  @override
  String toString() => message;
}

class HostBridge {
  HostBridge({RawBridgeCaller? caller, bool Function()? isAttachedOverride})
      : _caller = caller ?? platform.invokeNativeBridge,
        _isAttachedOverride = isAttachedOverride;

  final RawBridgeCaller _caller;
  final bool Function()? _isAttachedOverride;

  bool get isAttached => _isAttachedOverride?.call() ?? platform.isNativeBridgeAttached();

  Future<dynamic> invoke(String action, [Map<String, dynamic>? params]) async {
    final encodedParams = jsonEncode(params ?? const <String, dynamic>{});
    final rawResponse = await _caller(action, encodedParams);
    final decoded = jsonDecode(rawResponse) as Map<String, dynamic>;
    if (decoded['success'] != true) {
      throw HostBridgeException(
        decoded['error']?.toString() ?? 'Unknown desktop host error ($action).',
      );
    }
    return decoded['data'];
  }

  Future<HostSnapshot> fetchSnapshot({String? ip}) async {
    final data = await invoke(
      'get_dashboard_snapshot',
      ip == null || ip.isEmpty ? null : {'ip': ip},
    );
    return HostSnapshot.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> startService() => invoke('start_service');
  Future<void> stopService() => invoke('stop_service');
  Future<void> restartService() => invoke('restart_service');

  Future<void> setDefaultPrinter(String printerName) =>
      invoke('set_default_printer', {'printerName': printerName});

  Future<String> printTestPage(String printerName) async {
    final data = await invoke('print_test_page', {'printerName': printerName});
    if (data is Map && data['message'] != null) {
      return data['message'].toString();
    }
    return 'Test page sent to $printerName.';
  }

  Future<void> openPrintQueue(String printerName) =>
      invoke('open_print_queue', {'printerName': printerName});

  Future<String?> pickFolder() async {
    final data = await invoke('pick_folder');
    if (data is Map) {
      final path = data['path']?.toString() ?? '';
      if (data['cancelled'] == true || path.isEmpty) return null;
      return path;
    }
    return null;
  }

  Future<void> createShare({
    required String name,
    required String path,
    required String description,
    required String accessLevel,
    required String grantee,
  }) =>
      invoke('create_share', {
        'name': name,
        'path': path,
        'description': description,
        'accessLevel': accessLevel,
        'grantee': grantee,
      });

  Future<void> removeShare(String name) =>
      invoke('remove_share', {'name': name});

  Future<void> openFolder(String path) =>
      invoke('open_folder', {'path': path});

  Future<HostPairingState> getPairing({String? ip}) async {
    final data = await invoke('get_pairing', ip == null ? null : {'ip': ip});
    return HostPairingState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostPairingState> rotatePairingCode({String? ip}) async {
    final data = await invoke(
      'rotate_pairing_code',
      ip == null ? null : {'ip': ip},
    );
    return HostPairingState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostPairingState> revokeDevice(String deviceId) async {
    final data = await invoke('revoke_device', {'deviceId': deviceId});
    return HostPairingState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> pauseJob(String jobId) =>
      invoke('pause_job', {'jobId': jobId});

  Future<void> resumeJob(String jobId) =>
      invoke('resume_job', {'jobId': jobId});

  Future<void> cancelJob(String jobId) =>
      invoke('cancel_job', {'jobId': jobId});

  Future<void> clearJobs() => invoke('clear_jobs');

  Future<HostSettingsData> saveSettings({
    required bool startWithWindows,
    required bool minimizeToTrayOnClose,
    required bool startMinimized,
    required bool darkMode,
    String? updateManifestUrl,
  }) async {
    final data = await invoke('save_settings', {
      'startWithWindows': startWithWindows,
      'minimizeToTrayOnClose': minimizeToTrayOnClose,
      'startMinimized': startMinimized,
      'darkMode': darkMode,
      if (updateManifestUrl != null) 'updateManifestUrl': updateManifestUrl,
    });
    return HostSettingsData.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> copyText(String text) => invoke('copy_text', {'text': text});

  Future<({String path, String fileName, String extension, int sizeBytes})?> pickPrintFile() async {
    final data = await invoke('pick_print_file');
    if (data is Map) {
      final path = data['path']?.toString() ?? '';
      if (data['cancelled'] == true || path.isEmpty) return null;
      return (
        path: path,
        fileName: data['fileName']?.toString() ?? 'Document.pdf',
        extension: data['extension']?.toString() ?? '',
        sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
      );
    }
    return null;
  }

  Future<({String fileName, String path, String extension, int sizeBytes, String base64})?> readLocalFileBytes(
    String filePath,
  ) async {
    final data = await invoke('read_local_file_bytes', {'filePath': filePath});
    if (data is Map) {
      final b64 = data['base64']?.toString() ?? '';
      if (b64.isEmpty) return null;
      return (
        fileName: data['fileName']?.toString() ?? 'Document',
        path: data['path']?.toString() ?? filePath,
        extension: data['extension']?.toString() ?? '',
        sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
        base64: b64,
      );
    }
    return null;
  }

  Future<({String message, bool queued, int? jobId})> printLocalFile({
    required String printerName,
    String? filePath,
    String? pdfBase64,
    String? documentName,
    int copies = 1,
    bool landscape = false,
    String paperSize = 'A4',
    String? pageRange,
    bool fitToPage = true,
    String priority = 'Normal',
    DateTime? scheduledAt,
  }) async {
    final data = await invoke('print_local_file', {
      'printerName': printerName,
      if (filePath != null && filePath.isNotEmpty) 'filePath': filePath,
      if (pdfBase64 != null && pdfBase64.isNotEmpty) 'pdfBase64': pdfBase64,
      if (documentName != null && documentName.isNotEmpty) 'documentName': documentName,
      'copies': copies,
      'landscape': landscape,
      'orientation': landscape ? 'landscape' : 'portrait',
      'paperSize': paperSize,
      if (pageRange != null && pageRange.trim().isNotEmpty) 'pageRange': pageRange.trim(),
      'fitToPage': fitToPage,
      'priority': priority,
      if (scheduledAt != null) 'scheduledAtUtc': scheduledAt.toUtc().toIso8601String(),
    });
    if (data is Map) {
      return (
        message: data['message']?.toString() ?? 'Print job submitted to $printerName.',
        queued: data['queued'] == true,
        jobId: (data['jobId'] as num?)?.toInt(),
      );
    }
    return (
      message: 'Print job submitted to $printerName.',
      queued: false,
      jobId: null,
    );
  }

  Future<void> togglePrinterShare({
    required String printerName,
    required bool shared,
    String? shareName,
  }) =>
      invoke('toggle_printer_share', {
        'printerName': printerName,
        'shared': shared,
        if (shareName != null && shareName.isNotEmpty) 'shareName': shareName,
      });

  Future<List<String>> fetchLogs() async {
    final data = await invoke('get_logs');
    if (data is Map && data['lines'] is List) {
      return (data['lines'] as List).map((e) => e.toString()).toList();
    }
    return const [];
  }

  Future<HostSecurityState> setFileSharingEnabled(bool enabled) async {
    final data = await invoke('set_file_sharing_enabled', {'enabled': enabled});
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> setFileDeviceLimit(int? maxFileDevices) async {
    final data = await invoke('set_file_device_limit', {
      'maxFileDevices': maxFileDevices,
    });
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> setSessionTimeout(int minutes) async {
    final data = await invoke('set_session_timeout', {'minutes': minutes});
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecureQrIssue> generateSecureFileQr({
    String? targetDeviceId,
    required String permissionLevel,
    int? accessDurationHours,
    String? ip,
  }) async {
    final data = await invoke('generate_secure_file_qr', {
      if (targetDeviceId != null && targetDeviceId.isNotEmpty)
        'targetDeviceId': targetDeviceId,
      'permissionLevel': permissionLevel,
      if (accessDurationHours != null)
        'accessDurationHours': accessDurationHours,
      if (ip != null && ip.isNotEmpty) 'ip': ip,
    });
    return HostSecureQrIssue.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> setDevicePermission({
    required String deviceId,
    required String permissionLevel,
    List<String>? allowedFolderIds,
    DateTime? fileAccessExpiresAtUtc,
  }) async {
    final data = await invoke('set_device_permission', {
      'deviceId': deviceId,
      'permissionLevel': permissionLevel,
      if (allowedFolderIds != null) 'allowedFolderIds': allowedFolderIds,
      if (fileAccessExpiresAtUtc != null)
        'fileAccessExpiresAtUtc': fileAccessExpiresAtUtc.toUtc().toIso8601String(),
    });
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> revokeFileAccess(String deviceId) async {
    final data = await invoke('revoke_file_access', {'deviceId': deviceId});
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> setDeviceBlocked(String deviceId, bool blocked) async {
    final data = await invoke('set_device_blocked', {
      'deviceId': deviceId,
      'blocked': blocked,
    });
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> saveAuthorizedFolder({
    String? id,
    required String name,
    required String path,
    required String accessMode,
    List<String> allowedDeviceIds = const [],
  }) async {
    final data = await invoke('save_authorized_folder', {
      if (id != null && id.isNotEmpty) 'id': id,
      'name': name,
      'path': path,
      'accessMode': accessMode,
      'allowedDeviceIds': allowedDeviceIds,
    });
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<HostSecurityState> removeAuthorizedFolder(String folderId) async {
    final data = await invoke('remove_authorized_folder', {'folderId': folderId});
    return HostSecurityState.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> clearSecurityAudit() => invoke('clear_security_audit');

  Future<List<HostFolderItem>> listLocalFolderEntries({
    required String rootPath,
    String subPath = '',
  }) async {
    final data = await invoke('list_local_folder_entries', {
      'rootPath': rootPath,
      if (subPath.isNotEmpty) 'subPath': subPath,
    });
    if (data is Map) {
      final raw = data['entries'];
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => HostFolderItem.fromJson(e.cast<String, dynamic>()))
            .toList();
      }
    }
    return const [];
  }

  Future<HostUpdateCheckResult> checkForUpdates({String? manifestUrl}) async {
    final data = await invoke('check_for_updates', {
      if (manifestUrl != null && manifestUrl.isNotEmpty)
        'manifestUrl': manifestUrl,
    });
    return HostUpdateCheckResult.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<void> downloadAndLaunchUpdate({
    required String installerUrl,
    required String sha256,
  }) =>
      invoke('download_and_launch_update', {
        'installerUrl': installerUrl,
        'sha256': sha256,
      });
}
