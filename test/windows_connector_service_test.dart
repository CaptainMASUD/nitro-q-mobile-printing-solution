import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/windows_connector_service.dart';

void main() {
  group('WindowsConnectorService certificate fingerprints', () {
    test('normalizes a displayed SHA-256 fingerprint before comparison', () {
      expect(
        WindowsConnectorService.normalizeCertificateFingerprint(
          'aa:bb cc-dd',
        ),
        'AABBCCDD',
      );
    });

    test('matches SHA-256 certificate bytes and rejects a different pin', () {
      final bytes = Uint8List.fromList('abc'.codeUnits);
      const expected =
          'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD';

      expect(
        WindowsConnectorService.certificateMatchesFingerprint(
          bytes,
          expected,
        ),
        isTrue,
      );
      expect(
        WindowsConnectorService.certificateMatchesFingerprint(
          bytes,
          '00$expected',
        ),
        isFalse,
      );
    });
  });

  group('WindowsConnectorService print timeout diagnostics', () {
    test(
      'reports a connector processing timeout after the server accepts the request',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final requestAccepted = Completer<void>();

        server.listen((request) async {
          await request.drain<void>();
          if (!requestAccepted.isCompleted) requestAccepted.complete();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          request.response
            ..statusCode = HttpStatus.ok
            ..write('{"success":true,"jobId":1}');
          await request.response.close();
        });

        final printer = PrinterDevice(
          id: 'timeout-printer',
          name: 'Timeout Printer',
          host: InternetAddress.loopbackIPv4.address,
          type: PrinterType.windowsConnector,
          shareName: 'Timeout_Printer',
          useConnector: true,
          connectorPort: server.port,
          connectorSecure: false,
        );

        try {
          final result = const WindowsConnectorService().printPdf(
            printer,
            Uint8List.fromList('%PDF-1.4 test'.codeUnits),
            'Timeout test',
            timeout: const Duration(milliseconds: 75),
          );

          await expectLater(
            result,
            throwsA(
              predicate(
                (error) => error.toString().contains(
                      'Connector accepted the print request but did not finish processing it',
                    ),
              ),
            ),
          );
          await requestAccepted.future.timeout(const Duration(seconds: 1));
        } finally {
          await server.close(force: true);
        }
      },
    );
  });
}
