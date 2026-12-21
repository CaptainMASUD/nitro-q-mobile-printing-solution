enum QrPayloadKind {
  standardPrinter,
  secureFileAccess,
}

/// Represents a NitroQ QR code payload for either:
/// 1. Standard Printer pairing: universalprint://pair?code=12345678&host=...&port=9123&cert=...
/// 2. Secure File Access pairing: universalprint://file-pair?token=SFQR-...&host=...&port=9123&cert=...&perm=FilesRead
class PairingQrPayload {
  final QrPayloadKind kind;
  final String code;
  final String host;
  final int port;
  final String certificateSha256;
  final String permissionLevel;
  final String? targetDeviceId;

  const PairingQrPayload({
    this.kind = QrPayloadKind.standardPrinter,
    required this.code,
    required this.host,
    this.port = 9123,
    this.certificateSha256 = '',
    this.permissionLevel = 'PrintOnly',
    this.targetDeviceId,
  });

  bool get isSecureFileQr => kind == QrPayloadKind.secureFileAccess;

  /// Safely parses a raw pairing string or deep link.
  /// Returns null if required fields cannot be determined.
  static PairingQrPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    try {
      Uri uri;
      if (trimmed.startsWith('universalprint://') ||
          trimmed.startsWith('http://') ||
          trimmed.startsWith('https://')) {
        uri = Uri.parse(trimmed);
      } else if ((trimmed.contains('code=') || trimmed.contains('token=')) &&
          trimmed.contains('host=')) {
        final isFile = trimmed.contains('token=');
        uri = Uri.parse(
          'universalprint://${isFile ? 'file-pair' : 'pair'}?$trimmed',
        );
      } else {
        return null;
      }

      final query = uri.queryParameters;
      final isSecureFile = uri.host.toLowerCase() == 'file-pair' ||
          uri.path.toLowerCase().contains('file-pair') ||
          query['type']?.trim().toLowerCase() == 'file_access';

      final code = (isSecureFile
              ? (query['token'] ?? query['code'])
              : query['code'])
          ?.trim() ??
          '';
      final host = query['host']?.trim() ?? '';
      final portStr = query['port']?.trim();
      final port = (portStr != null ? int.tryParse(portStr) : null) ?? 9123;
      final cert = query['cert']?.trim() ?? '';
      final perm = query['perm']?.trim() ??
          (isSecureFile ? 'FilesRead' : 'PrintOnly');
      final deviceId = query['deviceId']?.trim();

      if (code.isEmpty || host.isEmpty) return null;

      return PairingQrPayload(
        kind: isSecureFile
            ? QrPayloadKind.secureFileAccess
            : QrPayloadKind.standardPrinter,
        code: code,
        host: host,
        port: port,
        certificateSha256: cert,
        permissionLevel: perm,
        targetDeviceId:
            deviceId != null && deviceId.isNotEmpty ? deviceId : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Re-encodes the payload into a standard deep-link URI.
  String toUriString() {
    if (isSecureFileQr) {
      final query = <String, String>{
        'token': code,
        'host': host,
        'port': port.toString(),
        if (certificateSha256.isNotEmpty) 'cert': certificateSha256,
        'perm': permissionLevel,
        if (targetDeviceId != null && targetDeviceId!.isNotEmpty)
          'deviceId': targetDeviceId!,
      };
      return Uri(
        scheme: 'universalprint',
        host: 'file-pair',
        queryParameters: query,
      ).toString();
    }

    final query = <String, String>{
      'code': code,
      'host': host,
      'port': port.toString(),
      if (certificateSha256.isNotEmpty) 'cert': certificateSha256,
    };
    return Uri(
      scheme: 'universalprint',
      host: 'pair',
      queryParameters: query,
    ).toString();
  }
}
