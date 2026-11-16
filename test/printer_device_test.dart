import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/printer_device.dart';

void main() {
  test('Printer JSON round trip and IPP URLs', () {
    const p = PrinterDevice(
      id: 'office-1',
      name: 'Reception',
      host: '192.168.0.25',
      port: 631,
      path: '/ipp/print',
      isFavorite: true,
    );
    final restored = PrinterDevice.decodeAll(PrinterDevice.encodeAll([p])).single;
    expect(restored.name, 'Reception');
    expect(restored.isFavorite, true);
    expect(restored.type, PrinterType.ipp);
    expect(restored.uri.toString(), 'ipp://192.168.0.25:631/ipp/print');
    expect(restored.httpUri.toString(), 'http://192.168.0.25:631/ipp/print');
  });

  test('Windows SMB printer serialization round trip', () {
    const p = PrinterDevice(
      id: 'win-hp-m12a',
      name: 'HP LaserJet M12a (Windows)',
      host: '192.168.1.150',
      port: 445,
      type: PrinterType.smb,
      shareName: 'HP_LaserJet_M12a',
      domain: 'WORKGROUP',
      username: 'Masud',
      useConnector: true,
      connectorPort: 9123,
    );
    final jsonStr = PrinterDevice.encodeAll([p]);
    final restored = PrinterDevice.decodeAll(jsonStr).single;

    expect(restored.id, 'win-hp-m12a');
    expect(restored.name, 'HP LaserJet M12a (Windows)');
    expect(restored.type, PrinterType.smb);
    expect(restored.shareName, 'HP_LaserJet_M12a');
    expect(restored.domain, 'WORKGROUP');
    expect(restored.username, 'Masud');
    expect(restored.useConnector, true);
    expect(restored.connectorPort, 9123);
    expect(restored.smbSharePath, r'\\192.168.1.150\HP_LaserJet_M12a');
  });

  test('Windows connector credentials are excluded from ordinary JSON storage', () {
    const printer = PrinterDevice(
      id: 'secure-printer',
      name: 'Secure Printer',
      host: 'print-pc.local',
      type: PrinterType.windowsConnector,
      shareName: 'Secure_Printer',
      useConnector: true,
      connectorPort: 9123,
      connectorSecure: true,
      connectorCertificateSha256: 'AA:BB:CC',
      authToken: 'device-secret',
    );

    final encoded = PrinterDevice.encodeAll([printer]);
    expect(encoded, isNot(contains('device-secret')));

    final restored = PrinterDevice.decodeAll(encoded).single;
    expect(restored.connectorSecure, isTrue);
    expect(restored.connectorCertificateSha256, 'AA:BB:CC');
    expect(restored.authToken, isNull);
  });

  test('Backward compatibility: decodes v1 JSON with missing type as IPP', () {
    final v1Json = jsonEncode([
      {
        'id': 'legacy-printer',
        'name': 'Old Office Deskjet',
        'host': '10.0.0.12',
        'port': 631,
        'path': '/ipp/printer',
        'secure': false,
        'isFavorite': false,
        'isDiscovered': false,
      }
    ]);

    final restored = PrinterDevice.decodeAll(v1Json).single;
    expect(restored.type, PrinterType.ipp);
    expect(restored.name, 'Old Office Deskjet');
    expect(restored.shareName, isEmpty);
  });

  test('Bad local data falls back to empty printer list', () {
    expect(PrinterDevice.decodeAll('{bad'), isEmpty);
  });
}
