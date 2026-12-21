import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/pairing_qr_payload.dart';

void main() {
  group('PairingQrPayload Tests', () {
    test('parses full deep-link uri correctly', () {
      const uri = 'universalprint://pair?code=12345678&host=192.168.1.50&port=9123&cert=AA%3ABB%3ACC%3ADD';
      final payload = PairingQrPayload.tryParse(uri);

      expect(payload, isNotNull);
      expect(payload!.code, equals('12345678'));
      expect(payload.host, equals('192.168.1.50'));
      expect(payload.port, equals(9123));
      expect(payload.certificateSha256, equals('AA:BB:CC:DD'));
    });

    test('parses uri without port (defaults to 9123)', () {
      const uri = 'universalprint://pair?code=87654321&host=10.0.0.12';
      final payload = PairingQrPayload.tryParse(uri);

      expect(payload, isNotNull);
      expect(payload!.code, equals('87654321'));
      expect(payload.host, equals('10.0.0.12'));
      expect(payload.port, equals(9123));
      expect(payload.certificateSha256, isEmpty);
    });

    test('parses raw query string format', () {
      const raw = 'code=11223344&host=192.168.0.209&port=9123';
      final payload = PairingQrPayload.tryParse(raw);

      expect(payload, isNotNull);
      expect(payload!.code, equals('11223344'));
      expect(payload.host, equals('192.168.0.209'));
      expect(payload.port, equals(9123));
    });

    test('returns null on invalid or incomplete uri', () {
      expect(PairingQrPayload.tryParse(''), isNull);
      expect(PairingQrPayload.tryParse('invalid_string'), isNull);
      expect(PairingQrPayload.tryParse('universalprint://pair?code=123456'), isNull); // missing host
      expect(PairingQrPayload.tryParse('universalprint://pair?host=192.168.1.1'), isNull); // missing code
    });

    test('encodes to URI string correctly', () {
      const payload = PairingQrPayload(
        code: '99887766',
        host: '192.168.1.100',
        port: 9123,
        certificateSha256: '01:23:45:67',
      );

      final uriString = payload.toUriString();
      expect(uriString, contains('universalprint://pair'));
      expect(uriString, contains('code=99887766'));
      expect(uriString, contains('host=192.168.1.100'));
      expect(uriString, contains('port=9123'));

      final roundTrip = PairingQrPayload.tryParse(uriString);
      expect(roundTrip, isNotNull);
      expect(roundTrip!.isSecureFileQr, isFalse);
      expect(roundTrip.code, equals(payload.code));
      expect(roundTrip.host, equals(payload.host));
      expect(roundTrip.port, equals(payload.port));
      expect(roundTrip.certificateSha256, equals(payload.certificateSha256));
    });

    test('parses and round-trips Secure File Access QR payload cleanly', () {
      const uri =
          'universalprint://file-pair?token=SFQR-secret999&host=192.168.1.50&port=9123&cert=AA%3ABB&perm=FilesReadWrite&deviceId=android-dev1';
      final payload = PairingQrPayload.tryParse(uri);

      expect(payload, isNotNull);
      expect(payload!.kind, equals(QrPayloadKind.secureFileAccess));
      expect(payload.isSecureFileQr, isTrue);
      expect(payload.code, equals('SFQR-secret999'));
      expect(payload.host, equals('192.168.1.50'));
      expect(payload.port, equals(9123));
      expect(payload.certificateSha256, equals('AA:BB'));
      expect(payload.permissionLevel, equals('FilesReadWrite'));
      expect(payload.targetDeviceId, equals('android-dev1'));

      final encoded = payload.toUriString();
      expect(encoded, contains('universalprint://file-pair'));
      expect(encoded, contains('token=SFQR-secret999'));
      expect(encoded, contains('perm=FilesReadWrite'));
    });
  });
}
