import 'dart:convert';
import 'printer_health.dart';

enum PrinterType {
  ipp,
  smb,
  windowsConnector;

  String get label => switch (this) {
        PrinterType.ipp => 'Direct IPP Network',
        PrinterType.smb => 'Windows Shared (SMB)',
        PrinterType.windowsConnector => 'Windows Connector (Driver)',
      };
}

class PrinterDevice {
  const PrinterDevice({
    required this.id,
    required this.name,
    required this.host,
    this.port = 631,
    this.path = '/ipp/print',
    this.secure = false,
    this.isFavorite = false,
    this.isDiscovered = false,
    this.type = PrinterType.ipp,
    this.shareName = '',
    this.domain = 'WORKGROUP',
    this.username = '',
    this.useConnector = false,
    this.connectorPort = 9123,
    this.connectorSecure = true,
    this.connectorCertificateSha256 = '',
    this.hostId,
    this.authToken,
    this.groupName = '',
    this.serviceIdentity,
    this.capabilities,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String path;
  final bool secure;
  final bool isFavorite;
  final bool isDiscovered;
  final PrinterType type;
  final String shareName;
  final String domain;
  final String username;
  final bool useConnector;
  final int connectorPort;
  final bool connectorSecure;
  final String connectorCertificateSha256;
  final String? hostId;
  final String? authToken;
  final String groupName;
  final String? serviceIdentity;
  final PrinterCapabilities? capabilities;

  bool get isIpp => type == PrinterType.ipp;
  bool get isSmb => type == PrinterType.smb;
  bool get isWindowsConnector => type == PrinterType.windowsConnector;

  String get smbSharePath => '\\\\$host\\$shareName';

  Uri get connectorUri => Uri(
        scheme: connectorSecure ? 'https' : 'http',
        host: host,
        port: connectorPort,
        path: '/',
      );

  Uri get uri => Uri(
        scheme: secure ? 'ipps' : 'ipp',
        host: host,
        port: port,
        path: path.startsWith('/') ? path : '/$path',
      );

  // IPP is sent via HTTP(S). The printer-uri attribute remains ipp(s)://.
  Uri get httpUri => Uri(
        scheme: secure ? 'https' : 'http',
        host: host,
        port: port,
        path: path.startsWith('/') ? path : '/$path',
      );

  PrinterDevice copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    String? path,
    bool? secure,
    bool? isFavorite,
    bool? isDiscovered,
    PrinterType? type,
    String? shareName,
    String? domain,
    String? username,
    bool? useConnector,
    int? connectorPort,
    bool? connectorSecure,
    String? connectorCertificateSha256,
    String? hostId,
    String? authToken,
    String? groupName,
    String? serviceIdentity,
    PrinterCapabilities? capabilities,
    bool clearHostId = false,
  }) =>
      PrinterDevice(
        id: id ?? this.id,
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        path: path ?? this.path,
        secure: secure ?? this.secure,
        isFavorite: isFavorite ?? this.isFavorite,
        isDiscovered: isDiscovered ?? this.isDiscovered,
        type: type ?? this.type,
        shareName: shareName ?? this.shareName,
        domain: domain ?? this.domain,
        username: username ?? this.username,
        useConnector: useConnector ?? this.useConnector,
        connectorPort: connectorPort ?? this.connectorPort,
        connectorSecure: connectorSecure ?? this.connectorSecure,
        connectorCertificateSha256:
            connectorCertificateSha256 ?? this.connectorCertificateSha256,
        hostId: clearHostId ? null : (hostId ?? this.hostId),
        authToken: authToken ?? this.authToken,
        groupName: groupName ?? this.groupName,
        serviceIdentity: serviceIdentity ?? this.serviceIdentity,
        capabilities: capabilities ?? this.capabilities,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'path': path,
        'secure': secure,
        'isFavorite': isFavorite,
        'isDiscovered': isDiscovered,
        'type': type.name,
        'shareName': shareName,
        'domain': domain,
        'username': username,
        'useConnector': useConnector,
        'connectorPort': connectorPort,
        'connectorSecure': connectorSecure,
        'connectorCertificateSha256': connectorCertificateSha256,
        'hostId': hostId,
        if (groupName.isNotEmpty) 'groupName': groupName,
        if (serviceIdentity != null) 'serviceIdentity': serviceIdentity,
        if (capabilities != null) 'capabilities': capabilities!.toJson(),
      };

  factory PrinterDevice.fromJson(Map<String, dynamic> value) {
    PrinterType parsedType = PrinterType.ipp;
    final typeStr = value['type'] as String?;
    if (typeStr != null) {
      for (final t in PrinterType.values) {
        if (t.name == typeStr) {
          parsedType = t;
          break;
        }
      }
    } else if (value['shareName'] != null &&
        (value['shareName'] as String).isNotEmpty) {
      parsedType = PrinterType.smb;
    }

    return PrinterDevice(
      id: value['id'] as String,
      name: value['name'] as String,
      host: value['host'] as String,
      port: (value['port'] as num?)?.toInt() ?? (parsedType == PrinterType.smb ? 445 : 631),
      path: value['path'] as String? ?? '/ipp/print',
      secure: value['secure'] as bool? ?? false,
      isFavorite: value['isFavorite'] as bool? ?? false,
      isDiscovered: value['isDiscovered'] as bool? ?? false,
      type: parsedType,
      shareName: value['shareName'] as String? ?? '',
      domain: value['domain'] as String? ?? 'WORKGROUP',
      username: value['username'] as String? ?? '',
      useConnector: value['useConnector'] as bool? ?? false,
      connectorPort: (value['connectorPort'] as num?)?.toInt() ?? 9123,
      connectorSecure: value['connectorSecure'] as bool? ?? true,
      connectorCertificateSha256:
          value['connectorCertificateSha256'] as String? ?? '',
      hostId: value['hostId'] as String?,
      groupName: value['groupName'] as String? ?? '',
      serviceIdentity: value['serviceIdentity'] as String?,
      capabilities: value['capabilities'] is Map<String, dynamic>
          ? PrinterCapabilities.fromJson(
              value['capabilities'] as Map<String, dynamic>,
            )
          : null,
      // Legacy values are intentionally not restored from ordinary storage.
      authToken: null,
    );
  }

  static String encodeAll(List<PrinterDevice> printers) =>
      jsonEncode(printers.map((e) => e.toJson()).toList());

  static List<PrinterDevice> decodeAll(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => PrinterDevice.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
