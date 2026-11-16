import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/smb_service.dart';
import 'package:universal_print/services/windows_connector_service.dart';

Uint8List _createMockSmb2Response({
  required int status,
  required int dialectRevision,
}) {
  final b = BytesBuilder(copy: false);
  // NetBIOS Session header (4 bytes): length = 64 + 6 = 70 bytes
  b.add([0x00, 0x00, 0x00, 70]);

  // SMB2 Header (64 bytes):
  b.add([0xFE, 0x53, 0x4D, 0x42]); // 4..7: Magic
  b.add([0x40, 0x00]); // 8..9: StructureSize (64)
  b.add([0x00, 0x00]); // 10..11: CreditCharge
  // 12..15: Status (little-endian)
  b.add([
    status & 0xFF,
    (status >> 8) & 0xFF,
    (status >> 16) & 0xFF,
    (status >> 24) & 0xFF,
  ]);
  b.add([0x00, 0x00]); // 16..17: Command (0: NEGOTIATE)
  b.add([0x01, 0x00]); // 18..19: Credits
  b.add([0x01, 0x00, 0x00, 0x00]); // 20..23: Flags (SMB2_FLAGS_SERVER_TO_REDIR)
  b.add([0x00, 0x00, 0x00, 0x00]); // 24..27: NextCommand
  b.add(Uint8List(8)); // 28..35: MessageId
  b.add(Uint8List(4)); // 36..39: Reserved
  b.add(Uint8List(4)); // 40..43: TreeId
  b.add(Uint8List(8)); // 44..51: SessionId
  b.add(Uint8List(16)); // 52..67: Signature (16 bytes)

  // SMB2 Negotiate Response Body (at offset 68):
  b.add([0x41, 0x00]); // 68..69: StructureSize (65)
  b.add([0x01, 0x00]); // 70..71: SecurityMode
  b.add([dialectRevision & 0xFF, (dialectRevision >> 8) & 0xFF]); // 72..73: DialectRevision
  b.add(Uint8List(2)); // padding

  return b.takeBytes();
}

void main() {
  group('SmbService SMB2 Packet Construction & Parsing', () {
    test('buildSmb2NegotiatePacket creates valid MS-SMB2 packet with NetBIOS header', () {
      final packet = SmbService.buildSmb2NegotiatePacket();

      // NetBIOS Session header: 4 bytes (0x00 followed by 3-byte length)
      expect(packet[0], 0x00);
      final payloadLen = (packet[1] << 16) | (packet[2] << 8) | packet[3];
      expect(packet.length - 4, payloadLen);

      // SMB2 Magic: 0xFE 'S' 'M' 'B'
      expect(packet[4], 0xFE);
      expect(packet[5], 0x53);
      expect(packet[6], 0x4D);
      expect(packet[7], 0x42);

      // Structure size: 64 (0x0040)
      expect(packet[8], 0x40);
      expect(packet[9], 0x00);

      // Command: 0 (SMB2_NEGOTIATE)
      expect(packet[16], 0x00);
      expect(packet[17], 0x00);
    });

    test('parseSmb2NegotiateResponse identifies SMB 3.0.2 dialect from response', () {
      final response = _createMockSmb2Response(
        status: 0,
        dialectRevision: 0x0302, // SMB 3.0.2
      );

      final result = SmbService.parseSmb2NegotiateResponse(response);
      expect(result.isReachable, true);
      expect(result.dialect, 'SMB 3.0.2');
      expect(result.statusMessage, contains('SMB 3.0.2 active'));
    });

    test('parseSmb2NegotiateResponse handles error status properly', () {
      final response = _createMockSmb2Response(
        status: 0xC0000022, // STATUS_ACCESS_DENIED
        dialectRevision: 0x0202,
      );

      final result = SmbService.parseSmb2NegotiateResponse(response);
      expect(result.isReachable, false);
      expect(result.statusMessage, contains('c0000022'));
    });

    test('parseSmb2NegotiateResponse rejects invalid magic header', () {
      final invalid = Uint8List(80);
      final result = SmbService.parseSmb2NegotiateResponse(invalid);
      expect(result.isReachable, false);
      expect(result.statusMessage, contains('valid SMB2 header'));
    });
  });

  group('WindowsConnectorService Test Page Generation', () {
    test('generateTestPage produces valid vector PDF document', () async {
      const connector = WindowsConnectorService();
      final pdfBytes = await connector.generateTestPage(
        printerName: 'HP LaserJet Pro M12a',
        host: '192.168.1.100',
        connectionType: 'Windows Print Connector (Host Driver)',
      );

      expect(pdfBytes.isNotEmpty, true);
      // Valid PDF starts with %PDF-
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });

  group('Direct SMB Non-Connector Safety & Error Handling', () {
    test('printPdf blocks raw PDF to host-based printer when connector is disabled', () async {
      final smb = SmbService();
      const printer = PrinterDevice(
        id: 'hp-m12a',
        name: 'HP LaserJet Pro M12a',
        host: '127.0.0.1',
        port: 445,
        type: PrinterType.smb,
        shareName: 'HP_LaserJet_Pro_M12a',
        useConnector: false,
      );

      final dummyPdf = Uint8List.fromList('%PDF-1.4 test'.codeUnits);
      // Should throw UnsupportedError rather than sending raw bytes to GDI printer
      expect(
        () => smb.printPdf(printer, dummyPdf, 'test_job'),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('printPdf returns honest failure without fabricating job IDs for generic SMB printers', () async {
      final smb = SmbService();
      const printer = PrinterDevice(
        id: 'generic-smb',
        name: 'Generic PostScript Printer',
        host: '127.0.0.1',
        port: 445,
        type: PrinterType.smb,
        shareName: 'Generic_Shared_Queue',
        useConnector: false,
      );

      final dummyPdf = Uint8List.fromList('%PDF-1.4 test'.codeUnits);
      final result = await smb.printPdf(printer, dummyPdf, 'test_job');
      expect(result['success'], isFalse);
      expect(result['verified'], isFalse);
      expect(result['jobId'], isNull);
      expect(result['error'], contains('not supported'));
    });
  });
}
