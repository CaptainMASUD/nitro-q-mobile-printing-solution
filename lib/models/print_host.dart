import 'dart:convert';
import '../services/windows_connector_service.dart';

enum HostHealthStatus {
  unknown,
  online,
  offline,
  unauthorized,
  error;

  String get label => switch (this) {
        HostHealthStatus.unknown => 'Unknown',
        HostHealthStatus.online => 'Online',
        HostHealthStatus.offline => 'Offline',
        HostHealthStatus.unauthorized => 'Auth Required',
        HostHealthStatus.error => 'Connection Error',
      };
}

class PrintHost {
  const PrintHost({
    required this.id,
    required this.name,
    required this.host,
    this.port = 9123,
    this.siteLabel = 'Local Network',
    this.authToken = '',
    this.secure = true,
    this.certificateSha256 = '',
    this.isDiscovered = false,
    this.status = HostHealthStatus.unknown,
    this.statusMessage = '',
    this.osInfo,
    this.version,
    this.latencyMs,
    this.lastChecked,
    this.discoveredPrinters = const [],
    this.alternateHosts = const [],
    this.permissionLevel = 'PrintOnly',
    this.fileSharingEnabled = false,
    this.isBlocked = false,
    this.fileAccessExpiresAt,
    this.sessionTimeoutMinutes = 15,
    this.officeConversionAvailable = false,
    this.deviceId,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String siteLabel;
  final String authToken;
  final bool secure;
  final String certificateSha256;
  final bool isDiscovered;
  final HostHealthStatus status;
  final String statusMessage;
  final String? osInfo;
  final String? version;
  final int? latencyMs;
  final DateTime? lastChecked;
  final List<WindowsPrinterInfo> discoveredPrinters;
  final List<String> alternateHosts;
  final String permissionLevel;
  final bool fileSharingEnabled;
  final bool isBlocked;
  final DateTime? fileAccessExpiresAt;
  final int sessionTimeoutMinutes;
  final bool officeConversionAvailable;
  final String? deviceId;

  bool get isOnline => status == HostHealthStatus.online;
  String get address => '$host:$port';

  bool get hasFileAccess =>
      authToken.isNotEmpty &&
      !isBlocked &&
      fileSharingEnabled &&
      permissionLevel != 'PrintOnly' &&
      (fileAccessExpiresAt == null ||
          fileAccessExpiresAt!.isAfter(DateTime.now().toUtc()));

  bool get canWriteFiles =>
      hasFileAccess && permissionLevel == 'FilesReadWrite';

  String get permissionDisplayLabel => switch (permissionLevel) {
        'FilesRead' => 'Files Read',
        'FilesReadWrite' => 'Files Read & Write',
        _ => 'Print Only',
      };

  Uri get baseUri => Uri(
        scheme: secure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/',
      );

  PrintHost copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    String? siteLabel,
    String? authToken,
    bool? secure,
    String? certificateSha256,
    bool? isDiscovered,
    HostHealthStatus? status,
    String? statusMessage,
    String? osInfo,
    String? version,
    int? latencyMs,
    DateTime? lastChecked,
    List<WindowsPrinterInfo>? discoveredPrinters,
    List<String>? alternateHosts,
    String? permissionLevel,
    bool? fileSharingEnabled,
    bool? isBlocked,
    DateTime? fileAccessExpiresAt,
    bool clearFileAccessExpiresAt = false,
    int? sessionTimeoutMinutes,
    bool? officeConversionAvailable,
    String? deviceId,
  }) =>
      PrintHost(
        id: id ?? this.id,
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        siteLabel: siteLabel ?? this.siteLabel,
        authToken: authToken ?? this.authToken,
        secure: secure ?? this.secure,
        certificateSha256: certificateSha256 ?? this.certificateSha256,
        isDiscovered: isDiscovered ?? this.isDiscovered,
        status: status ?? this.status,
        statusMessage: statusMessage ?? this.statusMessage,
        osInfo: osInfo ?? this.osInfo,
        version: version ?? this.version,
        latencyMs: latencyMs ?? this.latencyMs,
        lastChecked: lastChecked ?? this.lastChecked,
        discoveredPrinters: discoveredPrinters ?? this.discoveredPrinters,
        alternateHosts: alternateHosts ?? this.alternateHosts,
        permissionLevel: permissionLevel ?? this.permissionLevel,
        fileSharingEnabled: fileSharingEnabled ?? this.fileSharingEnabled,
        isBlocked: isBlocked ?? this.isBlocked,
        fileAccessExpiresAt: clearFileAccessExpiresAt
            ? null
            : (fileAccessExpiresAt ?? this.fileAccessExpiresAt),
        sessionTimeoutMinutes:
            sessionTimeoutMinutes ?? this.sessionTimeoutMinutes,
        officeConversionAvailable:
            officeConversionAvailable ?? this.officeConversionAvailable,
        deviceId: deviceId ?? this.deviceId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'siteLabel': siteLabel,
        'secure': secure,
        'certificateSha256': certificateSha256,
        'isDiscovered': isDiscovered,
        'status': status.name,
        'statusMessage': statusMessage,
        'osInfo': osInfo,
        'version': version,
        'latencyMs': latencyMs,
        'lastChecked': lastChecked?.toIso8601String(),
        'discoveredPrinters': discoveredPrinters.map((e) => {
          'name': e.name,
          'shareName': e.shareName,
          'status': e.status,
          'isDefault': e.isDefault,
          'driverName': e.driverName,
        }).toList(),
        'alternateHosts': alternateHosts,
        'permissionLevel': permissionLevel,
        'fileSharingEnabled': fileSharingEnabled,
        'isBlocked': isBlocked,
        if (fileAccessExpiresAt != null)
          'fileAccessExpiresAt': fileAccessExpiresAt!.toUtc().toIso8601String(),
        'sessionTimeoutMinutes': sessionTimeoutMinutes,
        'officeConversionAvailable': officeConversionAvailable,
        if (deviceId != null) 'deviceId': deviceId,
      };

  factory PrintHost.fromJson(Map<String, dynamic> value) {
    HostHealthStatus parsedStatus = HostHealthStatus.unknown;
    final statusStr = value['status'] as String?;
    if (statusStr != null) {
      for (final s in HostHealthStatus.values) {
        if (s.name == statusStr) {
          parsedStatus = s;
          break;
        }
      }
    }

    final printersRaw = value['discoveredPrinters'] as List<dynamic>?;
    final printersList = <WindowsPrinterInfo>[];
    if (printersRaw != null) {
      for (final item in printersRaw) {
        if (item is Map<String, dynamic>) {
          printersList.add(WindowsPrinterInfo.fromJson(item));
        }
      }
    }

    return PrintHost(
      id: value['id'] as String,
      name: value['name'] as String,
      host: value['host'] as String,
      port: (value['port'] as num?)?.toInt() ?? 9123,
      siteLabel: value['siteLabel'] as String? ?? 'Local Network',
      authToken: '', // Kept out of plain JSON; loaded from secure vault
      secure: value['secure'] as bool? ?? true,
      certificateSha256: value['certificateSha256'] as String? ?? '',
      isDiscovered: value['isDiscovered'] as bool? ?? false,
      status: parsedStatus,
      statusMessage: value['statusMessage'] as String? ?? '',
      osInfo: value['osInfo'] as String?,
      version: value['version'] as String?,
      latencyMs: (value['latencyMs'] as num?)?.toInt(),
      lastChecked: value['lastChecked'] != null
          ? DateTime.tryParse(value['lastChecked'] as String)
          : null,
      discoveredPrinters: printersList,
      alternateHosts: ((value['alternateHosts'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      permissionLevel: value['permissionLevel'] as String? ?? 'PrintOnly',
      fileSharingEnabled: value['fileSharingEnabled'] as bool? ?? false,
      isBlocked: value['isBlocked'] as bool? ?? false,
      fileAccessExpiresAt: value['fileAccessExpiresAt'] != null
          ? DateTime.tryParse(value['fileAccessExpiresAt'] as String)
          : null,
      sessionTimeoutMinutes:
          (value['sessionTimeoutMinutes'] as num?)?.toInt() ?? 15,
      officeConversionAvailable:
          value['officeConversionAvailable'] as bool? ?? false,
      deviceId: value['deviceId'] as String?,
    );
  }

  static String encodeAll(List<PrintHost> hosts) =>
      jsonEncode(hosts.map((e) => e.toJson()).toList());

  static List<PrintHost> decodeAll(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => PrintHost.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
