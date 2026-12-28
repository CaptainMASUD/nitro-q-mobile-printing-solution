import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_record.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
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

  group('C# Agent & PowerShell connector payload compatibility', () {
    test('parsePrintersResponse supports both C# Agent object and PowerShell array formats', () {
      final agentPayload = {
        'printers': [
          {
            'name': 'HP LaserJet Pro M12a',
            'shareName': 'HP LaserJet Pro M12a',
            'status': 'Normal',
            'isDefault': true,
            'driverName': 'HP LaserJet Pro M12a',
          },
        ],
      };
      final psArrayPayload = [
        {
          'name': 'Microsoft Print to PDF',
          'shareName': '',
          'status': 'Ready',
          'isDefault': false,
        },
      ];

      final fromAgent = WindowsConnectorService.parsePrintersResponse(agentPayload);
      final fromPs = WindowsConnectorService.parsePrintersResponse(psArrayPayload);

      expect(fromAgent, hasLength(1));
      expect(fromAgent.single.name, 'HP LaserJet Pro M12a');
      expect(fromAgent.single.isDefault, isTrue);

      expect(fromPs, hasLength(1));
      expect(fromPs.single.name, 'Microsoft Print to PDF');
    });

    test('checkStatus reads C# Agent machineName and printerStatus fields', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/health') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'status': 'healthy',
              'version': '2.0.0',
              'machineName': 'SERVER-PC-01',
              'os': 'Microsoft Windows 11',
            }));
        } else if (request.uri.path == '/status') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'printer': 'HP LaserJet Pro M12a',
              'isOnline': true,
              'printerStatus': 'Normal',
            }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      try {
        final result = await const WindowsConnectorService().checkStatus(
          InternetAddress.loopbackIPv4.address,
          server.port,
          printerName: 'HP LaserJet Pro M12a',
          authToken: 'UPD-test-token-1234567890abcdef1234',
          secure: false,
        );

        expect(result.isOnline, isTrue);
        expect(result.hostname, 'SERVER-PC-01');
        expect(result.printerStatus, 'Normal');
        expect(result.osInfo, 'Microsoft Windows 11');
      } finally {
        await server.close(force: true);
      }
    });

    test('getJobStatus fetches spooler progress and handles 404 gracefully', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/jobs/42') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'jobId': 42,
              'printer': 'HP LaserJet Pro M12a',
              'documentName': 'Invoice.pdf',
              'status': 'Printing',
              'inSpooler': true,
              'isTerminal': false,
              'hasError': false,
              'pagesPrinted': 1,
              'totalPages': 3,
              'message': 'Job #42: Printing (1/3 pages)',
            }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final printer = PrinterDevice(
        id: 'win-1',
        name: 'HP LaserJet Pro M12a',
        host: InternetAddress.loopbackIPv4.address,
        type: PrinterType.windowsConnector,
        shareName: 'HP LaserJet Pro M12a',
        useConnector: true,
        connectorPort: server.port,
        connectorSecure: false,
        authToken: 'UPD-token',
      );

      try {
        const connector = WindowsConnectorService();
        final active = await connector.getJobStatus(printer, 42);
        expect(active, isNotNull);
        expect(active!.status, 'Printing');
        expect(active.pagesPrinted, 1);
        expect(active.totalPages, 3);
        expect(active.isTerminal, isFalse);

        final legacy = await connector.getJobStatus(printer, 99);
        expect(legacy, isNull);
      } finally {
        await server.close(force: true);
      }
    });
  });

  group('AppController live status & history updates', () {
    test('refreshPrinterStatuses updates live map and updateRecord mutates status in-place',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/health') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'status': 'healthy',
              'version': '2.0.0',
              'machineName': 'DESK-PC',
            }));
        } else if (request.uri.path == '/status') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'printer': 'HP LaserJet Pro M12a',
              'isOnline': true,
              'printerStatus': 'Normal',
            }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      try {
        final controller = AppController(AppStorage(inMemory: true));
        await controller.initialize();
        await controller.savePrinter(PrinterDevice(
          id: 'p-live',
          name: 'HP LaserJet Pro M12a',
          host: InternetAddress.loopbackIPv4.address,
          type: PrinterType.windowsConnector,
          shareName: 'HP LaserJet Pro M12a',
          useConnector: true,
          connectorPort: server.port,
          connectorSecure: false,
        ));

        await controller.refreshPrinterStatuses();
        expect(controller.printerOnlineStatus['p-live'], isTrue);
        expect(controller.printerStatusLabel['p-live'], 'Normal');

        await controller.addRecord(PrintRecord(
          id: 'rec-1',
          fileName: 'Report.pdf',
          destination: 'HP LaserJet Pro M12a',
          date: DateTime(2026, 1, 1),
          status: 'Accepted by spooler',
          details: 'Job #42 accepted',
        ));
        await controller.updateRecord(
          'rec-1',
          status: 'Sent to printer',
          details: 'Job #42 finished spooling',
        );

        expect(controller.history.single.status, 'Sent to printer');
        expect(controller.history.single.details, 'Job #42 finished spooling');
      } finally {
        await server.close(force: true);
      }
    });
  });

  group('WindowsConnectorService Office conversion (/convert)', () {
    test('returns converted PDF bytes on HTTP 200 and null gracefully on HTTP 501', () async {
      final samplePdf = Uint8List.fromList('%PDF-1.4 mock-office-pdf'.codeUnits);
      var converterAvailable = true;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        if (request.uri.path == '/health') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'status': 'healthy',
              'version': '2.0.0',
              'machineName': 'OFFICE-PC',
              'officeConversionAvailable': converterAvailable,
            }));
        } else if (request.uri.path == '/convert') {
          if (converterAvailable) {
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType('application', 'pdf')
              ..add(samplePdf);
          } else {
            request.response
              ..statusCode = HttpStatus.notImplemented
              ..write('{"success":false,"code":"CONVERTER_UNAVAILABLE"}');
          }
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      try {
        const connector = WindowsConnectorService();
        final healthOn = await connector.checkStatus(
          InternetAddress.loopbackIPv4.address,
          server.port,
          secure: false,
        );
        expect(healthOn.isOnline, isTrue);
        expect(healthOn.officeConversionAvailable, isTrue);

        final pdf = await connector.convertDocumentToPdf(
          InternetAddress.loopbackIPv4.address,
          server.port,
          documentBytes: Uint8List.fromList([1, 2, 3, 4]),
          fileName: 'table.doc',
          secure: false,
        );
        expect(pdf, isNotNull);
        expect(ascii.decode(pdf!.sublist(0, 5)), '%PDF-');

        converterAvailable = false;
        final healthOff = await connector.checkStatus(
          InternetAddress.loopbackIPv4.address,
          server.port,
          secure: false,
        );
        expect(healthOff.officeConversionAvailable, isFalse);

        final fallbackNull = await connector.convertDocumentToPdf(
          InternetAddress.loopbackIPv4.address,
          server.port,
          documentBytes: Uint8List.fromList([1, 2, 3, 4]),
          fileName: 'table.doc',
          secure: false,
        );
        expect(fallbackNull, isNull);
      } finally {
        await server.close(force: true);
      }
    });
  });
}
