/// Represents the parsed payload of a Universal Print pairing QR code or deep-link.
///
/// Format: universalprint://pair?code=12345678&host=192.168.1.50&port=9123&cert=AA%3ABB%3A...
class PairingQrPayload {
  final String code;
  final String host;
  final int port;
  final String certificateSha256;

  const PairingQrPayload({
    required this.code,
    required this.host,
    this.port = 9123,
    this.certificateSha256 = '',
  });

  /// Safely parses a raw pairing string or deep link.
  /// Returns null if required fields (code, host) cannot be determined.
  static PairingQrPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    try {
      Uri uri;
      if (trimmed.startsWith('universalprint://') ||
          trimmed.startsWith('http://') ||
          trimmed.startsWith('https://')) {
        uri = Uri.parse(trimmed);
      } else if (trimmed.contains('code=') && trimmed.contains('host=')) {
        uri = Uri.parse('universalprint://pair?$trimmed');
      } else {
        return null;
      }

      final query = uri.queryParameters;
      final code = query['code']?.trim() ?? '';
      final host = query['host']?.trim() ?? '';
      final portStr = query['port']?.trim();
      final port = (portStr != null ? int.tryParse(portStr) : null) ?? 9123;
      final cert = query['cert']?.trim() ?? '';

      if (code.isEmpty || host.isEmpty) return null;

      return PairingQrPayload(
        code: code,
        host: host,
        port: port,
        certificateSha256: cert,
      );
    } catch (_) {
      return null;
    }
  }

  /// Re-encodes the payload into a standard deep-link URI.
  String toUriString() {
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
