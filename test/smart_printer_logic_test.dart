import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/models/print_record.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/models/printer_health.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/ipp_service.dart';
import 'package:universal_print/widgets/live_print_sheet.dart';

Uint8List _buildIppGetAttributesResponse({
  int requestId = 10,
  int status = 0x0000,
  required List<({int tag, String name, List<Uint8List> values})> attrs,
}) {
  final b = BytesBuilder(copy: false);
  b.add([1, 1]); // IPP 1.1
  b.add([(status >> 8) & 0xFF, status & 0xFF]);
  b.add([
    (requestId >> 24) & 0xFF,
    (requestId >> 16) & 0xFF,
    (requestId >> 8) & 0xFF,
    requestId & 0xFF,
  ]);
  b.addByte(0x01); // operation-attributes
  b.addByte(0x04); // printer-attributes
  for (final attr in attrs) {
    final nameBytes = utf8.encode(attr.name);
    for (var i = 0; i < attr.values.length; i++) {
      b.addByte(attr.tag);
      final nLen = i == 0 ? nameBytes.length : 0;
      b.add([(nLen >> 8) & 0xFF, nLen & 0xFF]);
      if (i == 0) b.add(nameBytes);
      final val = attr.values[i];
      b.add([(val.length >> 8) & 0xFF, val.length & 0xFF]);
      b.add(val);
    }
  }
  b.addByte(0x03); // end-of-attributes
  return b.takeBytes();
}

Uint8List _i32(int value) {
  final u = value & 0xFFFFFFFF;
  return Uint8List.fromList([
    (u >> 24) & 0xFF,
    (u >> 16) & 0xFF,
    (u >> 8) & 0xFF,
    u & 0xFF,
  ]);
}

void main() {
  group('Smart Printer Management - Models & IPP Probing', () {
    test('PrinterDevice preserves groupName, serviceIdentity, and capabilities through JSON roundtrip', () {
      const caps = PrinterCapabilities(
        supportsColor: true,
        supportsDuplex: true,
        supportedPaperSizes: ['A4', 'Letter'],
        acceptsPdf: true,
        canPauseJob: true,
        canResumeJob: true,
        canCancelJob: true,
      );
      const device = PrinterDevice(
        id: 'p_group_1',
        name: 'Accounts Color MFP',
        host: '192.168.10.22',
        port: 631,
        type: PrinterType.ipp,
        isFavorite: true,
        groupName: 'Accounts',
        serviceIdentity: 'accounts-mfp._ipp._tcp.local',
        capabilities: caps,
      );

      final decoded = PrinterDevice.decodeAll(PrinterDevice.encodeAll([device]));
      expect(decoded, hasLength(1));
      final restored = decoded.single;
      expect(restored.groupName, 'Accounts');
      expect(restored.serviceIdentity, 'accounts-mfp._ipp._tcp.local');
      expect(restored.capabilities?.supportsColor, isTrue);
      expect(restored.capabilities?.supportsDuplex, isTrue);
      expect(restored.capabilities?.supportedPaperSizes, ['A4', 'Letter']);
    });

    test('IppService.probe decodes 1setOf capabilities, signed marker levels, and paper faults', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        await req.drain<void>();
        final reply = _buildIppGetAttributesResponse(attrs: [
          (tag: 0x42, name: 'printer-name', values: [Uint8List.fromList(utf8.encode('Office IPP'))]),
          (tag: 0x23, name: 'printer-state', values: [_i32(5)]), // stopped
          (tag: 0x49, name: 'document-format-supported', values: [
            Uint8List.fromList(utf8.encode('application/pdf')),
            Uint8List.fromList(utf8.encode('image/jpeg')),
          ]),
          (tag: 0x22, name: 'color-supported', values: [Uint8List.fromList([1])]),
          (tag: 0x44, name: 'sides-supported', values: [
            Uint8List.fromList(utf8.encode('one-sided')),
            Uint8List.fromList(utf8.encode('two-sided-long-edge')),
          ]),
          (tag: 0x44, name: 'media-supported', values: [
            Uint8List.fromList(utf8.encode('iso_a4_210x297mm')),
            Uint8List.fromList(utf8.encode('na_letter_8.5x11in')),
          ]),
          (tag: 0x21, name: 'queued-job-count', values: [_i32(3)]),
          (tag: 0x41, name: 'marker-names', values: [
            Uint8List.fromList(utf8.encode('Black')),
            Uint8List.fromList(utf8.encode('Cyan')),
            Uint8List.fromList(utf8.encode('Waste')),
          ]),
          (tag: 0x21, name: 'marker-levels', values: [_i32(78), _i32(12), _i32(-3)]),
          (tag: 0x21, name: 'marker-high-levels', values: [_i32(100), _i32(100), _i32(100)]),
          (tag: 0x41, name: 'marker-colors', values: [
            Uint8List.fromList(utf8.encode('#000000')),
            Uint8List.fromList(utf8.encode('#00FFFF')),
            Uint8List.fromList(utf8.encode('#888888')),
          ]),
          (tag: 0x44, name: 'marker-types', values: [
            Uint8List.fromList(utf8.encode('toner')),
            Uint8List.fromList(utf8.encode('ink')),
            Uint8List.fromList(utf8.encode('waste-toner')),
          ]),
          (tag: 0x44, name: 'printer-state-reasons', values: [
            Uint8List.fromList(utf8.encode('media-jam-error')),
            Uint8List.fromList(utf8.encode('toner-low-warning')),
          ]),
        ]);
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.set('Content-Type', 'application/ipp')
          ..add(reply);
        await req.response.close();
      });

      final cap = await IppService().probe(PrinterDevice(
        id: 'ipp_probe',
        name: 'Office IPP',
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
        type: PrinterType.ipp,
      ));

      final health = cap.toLiveHealth();
      final caps = cap.toPrinterCapabilities();

      expect(caps.supportsColor, isTrue);
      expect(caps.supportsDuplex, isTrue);
      expect(caps.supportedPaperSizes, ['A4', 'Letter']);
      expect(caps.acceptsPdf, isTrue);

      expect(health.activeJobs, 3);
      expect(health.hasPaperJam, isTrue);
      expect(health.isTonerLow, isTrue);
      expect(health.hasCriticalFault, isTrue);
      expect(health.supplies, hasLength(3));
      expect(health.supplies[0].levelPercent, 78);
      expect(health.supplies[1].levelPercent, 12);
      expect(health.supplies[1].isLow, isTrue);
      expect(health.supplies[2].levelPercent, isNull);
      expect(health.supplies[2].stateNote, 'OK');
    });
  });

  group('Smart Printer Management - AppController Logic', () {
    test('reconcileDiscoveredIppPrinters updates DHCP IP by serviceIdentity', () async {
      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.savePrinter(const PrinterDevice(
        id: 'ipp1',
        name: 'Brother Laser',
        host: '192.168.1.50',
        port: 631,
        type: PrinterType.ipp,
        serviceIdentity: 'brother._ipp._tcp.local',
      ));

      final updated = await controller.reconcileDiscoveredIppPrinters(const [
        PrinterDevice(
          id: 'disc1',
          name: 'Brother Laser',
          host: '192.168.1.99',
          port: 631,
          type: PrinterType.ipp,
          serviceIdentity: 'brother._ipp._tcp.local',
        ),
      ]);

      expect(updated, 1);
      expect(controller.printers.single.host, '192.168.1.99');
    });

    test('rankPrintersForDocument demotes paper-jammed printer and recommends healthy fallback', () async {
      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();

      const jammedDefault = PrinterDevice(
        id: 'p_jam',
        name: 'Primary Laser',
        host: '192.168.1.10',
        type: PrinterType.windowsConnector,
        useConnector: true,
      );
      const healthyBackup = PrinterDevice(
        id: 'p_ok',
        name: 'Reception Inkjet',
        host: '192.168.1.11',
        type: PrinterType.windowsConnector,
        useConnector: true,
        isFavorite: true,
        capabilities: PrinterCapabilities(
          supportsColor: true,
          supportedPaperSizes: ['A4', 'Letter'],
        ),
      );

      await controller.savePrinter(jammedDefault);
      await controller.savePrinter(healthyBackup);
      await controller.setDefaultPrinter('p_jam');

      controller.printerOnlineStatus['p_jam'] = true;
      controller.printerHealth['p_jam'] = const PrinterLiveHealth(
        isOnline: true,
        statusLabel: 'Paper Jam',
        hasPaperJam: true,
      );
      controller.printerOnlineStatus['p_ok'] = true;
      controller.printerHealth['p_ok'] = const PrinterLiveHealth(
        isOnline: true,
        statusLabel: 'Ready',
        activeJobs: 0,
      );

      final result = controller.rankPrintersForDocument(
        options: const PrintJobOptions(paperSize: PrintPaperSize.a4),
      );
      expect(result.recommendedId, 'p_ok');
      expect(result.ranked.first.id, 'p_ok');
    });

    test('Presets persist and offline host failover discovers matching healthy queue', () async {
      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      const pOffline = PrinterDevice(
        id: 'p1',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.1.20',
        type: PrinterType.windowsConnector,
        useConnector: true,
        groupName: 'Office',
      );
      const pBackup = PrinterDevice(
        id: 'p2',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.1.30',
        type: PrinterType.windowsConnector,
        useConnector: true,
        groupName: 'Office',
      );
      await controller.savePrinter(pOffline);
      await controller.savePrinter(pBackup);
      controller.printerOnlineStatus['p1'] = false;
      controller.printerOnlineStatus['p2'] = true;

      expect(controller.printerGroups, ['Office']);
      expect(controller.getBackupPrinterForOfflineHost(pOffline)?.id, 'p2');

      const preset = SmartPrintPreset(
        id: 'pre1',
        name: 'Letter Landscape x2',
        optionsJson: {
          'copies': 2,
          'pageRange': '',
          'paperSize': 'letter',
          'landscape': true,
          'scaleMode': 'fit',
          'photosPerPage': 1,
          'priority': 'high',
        },
      );
      await controller.savePreset(preset);
      expect(controller.presets.single.name, 'Letter Landscape x2');

      final reloaded = AppController(storage);
      await reloaded.initialize();
      expect(reloaded.presets.single.name, 'Letter Landscape x2');

      await reloaded.deletePreset('pre1');
      expect(reloaded.presets, isEmpty);
    });

    test('refreshPrinterStatuses ingests Windows Agent capabilities, activeJobs, and paper faults', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/health') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'status': 'healthy', 'activeJobs': 2}));
        } else if (req.uri.path == '/status') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'printer': 'HP LaserJet Pro M12a',
              'isOnline': true,
              'printerStatus': 'Paper Out',
              'activeJobs': 2,
              'supportsColor': false,
              'supportsDuplex': false,
              'supportedPaperSizes': ['A4', 'Letter'],
              'isPaperOut': true,
              'isTonerLow': true,
              'inkTonerStatus': 'Low',
              'faultReasons': ['Paper tray is empty', 'Toner is low'],
            }));
        }
        await req.response.close();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.savePrinter(PrinterDevice(
        id: 'p_win',
        name: 'HP LaserJet Pro M12a',
        host: InternetAddress.loopbackIPv4.address,
        type: PrinterType.windowsConnector,
        shareName: 'HP LaserJet Pro M12a',
        useConnector: true,
        connectorPort: server.port,
        connectorSecure: false,
      ));

      await controller.refreshPrinterStatuses();

      final health = controller.printerHealth['p_win'];
      expect(health, isNotNull);
      expect(health!.isPaperOut, isTrue);
      expect(health.isTonerLow, isTrue);
      expect(health.activeJobs, 2);
      expect(controller.printerOnlineStatus['p_win'], isFalse);
      expect(controller.printers.single.capabilities?.supportsColor, isFalse);
      expect(controller.printers.single.capabilities?.supportedPaperSizes, ['A4', 'Letter']);
    });

    test('sortLivePrintQueue orders Printing first, then Priority FIFO, then Scheduled', () {
      final t0 = DateTime(2026, 12, 13, 10, 0);
      final printing = PrintRecord(
        id: 'j_print',
        fileName: 'Active.pdf',
        destination: 'HP',
        date: t0.add(const Duration(minutes: 2)),
        status: 'Printing',
      );
      final urgent = PrintRecord(
        id: 'j_urgent',
        fileName: 'Urgent.pdf',
        destination: 'HP',
        date: t0.add(const Duration(minutes: 1)),
        status: 'Queued',
        priority: PrintJobPriority.urgent,
      );
      final normal = PrintRecord(
        id: 'j_norm',
        fileName: 'Normal.pdf',
        destination: 'HP',
        date: t0,
        status: 'Queued',
        priority: PrintJobPriority.normal,
      );
      final scheduled = PrintRecord(
        id: 'j_sched',
        fileName: 'Later.pdf',
        destination: 'HP',
        date: t0,
        status: 'Scheduled',
        scheduledAt: t0.add(const Duration(hours: 1)),
      );

      final sorted = sortLivePrintQueue([scheduled, normal, printing, urgent]);
      expect(sorted.map((r) => r.id).toList(), ['j_print', 'j_urgent', 'j_norm', 'j_sched']);
    });
  });

  group('Direct Print Formats - Chrome HTML/URL & Gmail EML', () {
    test('DocumentService extracts HTML cleanly and converts .html to PDF', () async {
      const html = '''
      <html>
        <head>
          <title>Invoice &amp; Summary</title>
          <style>body { color: red; }</style>
        </head>
        <body>
          <h1>Order #102</h1>
          <script>alert("ignore me");</script>
          <p>Total due: &#36;45.00</p>
          <ul><li>Item One</li><li>Item Two</li></ul>
        </body>
      </html>
      ''';

      final extracted = DocumentService.extractHtmlText(html);
      expect(extracted, contains('Invoice & Summary'));
      expect(extracted, contains('Order #102'));
      expect(extracted, contains('Total due: \$45.00'));
      expect(extracted, contains('* Item One'));
      expect(extracted, isNot(contains('alert')));
      expect(extracted, isNot(contains('color: red')));

      final doc = SelectedDocument(
        name: 'Order.html',
        bytes: Uint8List.fromList(utf8.encode(html)),
      );
      final prepared = await DocumentService().preparePdf(doc);
      expect(prepared.bytes.sublist(0, 5), utf8.encode('%PDF-'));
      expect(prepared.pageCount, greaterThanOrEqualTo(1));
    });

    test('DocumentService extracts multipart .eml email and converts to PDF', () async {
      const eml = 'From: billing@example.com\r\n'
          'To: user@example.com\r\n'
          'Subject: Monthly Statement\r\n'
          'Content-Type: multipart/alternative; boundary="bnd42"\r\n'
          '\r\n'
          '--bnd42\r\n'
          'Content-Type: text/plain; charset="utf-8"\r\n'
          'Content-Transfer-Encoding: quoted-printable\r\n'
          '\r\n'
          'Hello,\r\nYour total=20is =2499.00.\r\n'
          '--bnd42\r\n'
          'Content-Type: text/html; charset="utf-8"\r\n'
          '\r\n'
          '<p>HTML fallback</p>\r\n'
          '--bnd42--\r\n';

      final text = DocumentService.extractEmlText(Uint8List.fromList(utf8.encode(eml)));
      expect(text, contains('Subject: Monthly Statement'));
      expect(text, contains('From: billing@example.com'));
      expect(text, contains('Your total is \$99.00.'));

      final doc = SelectedDocument(
        name: 'Statement.eml',
        bytes: Uint8List.fromList(utf8.encode(eml)),
      );
      final prepared = await DocumentService().preparePdf(doc);
      expect(prepared.bytes.sublist(0, 5), utf8.encode('%PDF-'));
    });

    test('fetchWebPageAsDocument fetches public HTML page and rejects HTTP 403 login walls', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/article') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write('<html><head><title>Chrome Report</title></head><body><p>Ready to print.</p></body></html>');
        } else {
          req.response.statusCode = HttpStatus.forbidden;
        }
        await req.response.close();
      });

      final host = InternetAddress.loopbackIPv4.address;
      final doc = await DocumentService.fetchWebPageAsDocument(
        'http://$host:${server.port}/article',
        title: 'Chrome Report',
      );
      expect(doc.name, 'Chrome Report.txt');
      final content = utf8.decode(doc.bytes);
      expect(content, contains('Ready to print.'));

      expect(
        () => DocumentService.fetchWebPageAsDocument('http://$host:${server.port}/private'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
