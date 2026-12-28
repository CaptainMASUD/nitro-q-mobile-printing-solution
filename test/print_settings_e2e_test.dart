import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/print_preview_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/ipp_service.dart';
import 'package:universal_print/services/job_queue_manager.dart';
import 'package:universal_print/services/smb_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/print_options_sheet.dart';

class _RealHttpOverrides extends HttpOverrides {}

Uint8List _mockDocxWithTable() {
  final archive = Archive();
  final xml = utf8.encode(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:body>'
    '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Order Report</w:t></w:r></w:p>'
    '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Item</w:t></w:r></w:p></w:tc>'
    '<w:tc><w:p><w:r><w:t>Qty</w:t></w:r></w:p></w:tc></w:tr>'
    '<w:tr><w:tc><w:p><w:r><w:t>Fabric</w:t></w:r></w:p></w:tc>'
    '<w:tc><w:p><w:r><w:t>50</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
    '</w:body></w:document>',
  );
  archive.addFile(ArchiveFile('word/document.xml', xml.length, xml));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('End-to-End Print Settings Pipeline Verification', () {
    testWidgets(
      'Selecting Landscape, Letter, Actual Size, Copies=3, Page Range, and Urgent Priority in UI generates Landscape PDF and delivers exact settings over HTTP /print',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. Open PrintOptionsSheet in UI with a multi-page text document
        final longText = List.generate(
          110,
          (i) => 'Row ${i + 1}: NitroQ Settings E2E Verification Line',
        ).join('\n');
        final doc = SelectedDocument(
          name: 'report.txt',
          bytes: Uint8List.fromList(utf8.encode(longText)),
        );
        final placeholderPrinter = const PrinterDevice(
          id: 'hp_win_1',
          name: 'HP LaserJet Pro M12a',
          type: PrinterType.smb,
          host: '127.0.0.1',
          port: 445,
          shareName: 'HP LaserJet Pro M12a',
          useConnector: true,
          connectorPort: 9101,
          connectorSecure: false,
        );

        PrinterDevice? chosenPrinter;
        PrintJobOptions? chosenOptions;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: PrintOptionsSheet(
                  document: doc,
                  printers: [placeholderPrinter],
                  defaultPrinterId: placeholderPrinter.id,
                  onSelectSystem: (_) {},
                  onSelectPrinter: (printer, options) {
                    chosenPrinter = printer;
                    chosenOptions = options;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Adjust all UI controls:
        // Copies: 1 -> 3
        await tester.ensureVisible(find.byIcon(Icons.add_rounded));
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pumpAndSettle();

        // Orientation: Landscape
        await tester.ensureVisible(find.text('Landscape'));
        await tester.tap(find.text('Landscape'));
        await tester.pump();

        // Paper size: Letter
        await tester.ensureVisible(find.text('Letter'));
        await tester.tap(find.text('Letter'));
        await tester.pump();

        // Scale mode: Actual size
        await tester.ensureVisible(find.text('Actual size'));
        await tester.tap(find.text('Actual size'));
        await tester.pump();

        // Page range: Custom range -> '2'
        await tester.ensureVisible(find.text('Custom range'));
        await tester.tap(find.text('Custom range'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(TextField).last);
        await tester.enterText(find.byType(TextField).last, '2');
        await tester.pump();

        // Priority: Urgent
        await tester.ensureVisible(find.text('Urgent'));
        await tester.tap(find.text('Urgent'));
        await tester.pump();

        // Tap Print Now
        await tester.ensureVisible(find.text('Print Now'));
        await tester.tap(find.text('Print Now'));
        await tester.pumpAndSettle();

        expect(chosenPrinter?.id, placeholderPrinter.id);
        expect(chosenOptions, isNotNull);
        expect(chosenOptions!.copies, 3);
        expect(chosenOptions!.landscape, isTrue);
        expect(chosenOptions!.paperSize, PrintPaperSize.letter);
        expect(chosenOptions!.scaleMode, PrintScaleMode.actual);
        expect(chosenOptions!.pageRange, '2');
        expect(chosenOptions!.priority, PrintJobPriority.urgent);

        // 2-4. Run real PDF generation & loopback HTTP /print transmission outside FakeAsync
        await tester.runAsync(() async {
          await HttpOverrides.runWithHttpOverrides(() async {
            final capturedRequests =
                <({Map<String, String> query, Uint8List body})>[];
            final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
            server.listen((request) async {
              final builder = BytesBuilder(copy: false);
              await for (final chunk in request) {
                builder.add(chunk);
              }
              if (request.uri.path == '/print') {
                capturedRequests.add((
                  query: Map<String, String>.from(request.uri.queryParameters),
                  body: builder.takeBytes(),
                ));
                request.response
                  ..statusCode = HttpStatus.ok
                  ..write(jsonEncode({
                    'success': true,
                    'verified': true,
                    'jobId': 305,
                    'jobUuid': 'e2e-job-305',
                    'status': 'Printing',
                    'message': 'Job #305 accepted in Landscape.',
                  }));
              } else {
                request.response.statusCode = HttpStatus.notFound;
              }
              await request.response.close();
            });

            try {
              final winPrinter = placeholderPrinter.copyWith(
                host: InternetAddress.loopbackIPv4.address,
                connectorPort: server.port,
              );

              // Prepare PDF using DocumentService exactly as _smbPrint does
              final docService = DocumentService();
              final prepared = await docService.preparePdf(
                doc,
                options: chosenOptions!,
              );
              expect(prepared.pageCount, 1);
              expect(prepared.pageRangeAppliedInPdf, isTrue);
              expect(prepared.layoutAppliedInPdf, isTrue);

              // Verify physical PDF dimensions: Letter Landscape = 792 x 612 pt
              final pdfText = latin1.decode(prepared.bytes, allowInvalid: true);
              expect(pdfText, contains('/MediaBox[0 0 792 612]'));
              expect(pdfText, contains('/Count 1'));

              // Submit over HTTP via JobQueueManager (matching main.dart _smbPrint)
              final controller = AppController(AppStorage(inMemory: true));
              await controller.initialize();
              await controller.savePrinter(winPrinter);

              final jobQueue = JobQueueManager(
                controller: controller,
                smb: SmbService(),
                ipp: IppService(),
              );
              final connectorOptions = prepared.pageRangeAppliedInPdf
                  ? chosenOptions!.copyWith(pageRange: '')
                  : chosenOptions!;
              final record = await jobQueue.submitJob(
                device: winPrinter,
                pdfBytes: prepared.bytes,
                fileName: doc.name,
                options: connectorOptions,
                pageCount: prepared.pageCount,
              );
              jobQueue.dispose();

              // Verify exact HTTP query params & uploaded PDF received by Windows Agent
              expect(capturedRequests, hasLength(1));
              final req = capturedRequests.single;
              expect(req.query['printer'], 'HP LaserJet Pro M12a');
              expect(req.query['copies'], '3');
              expect(req.query['orientation'], 'landscape');
              expect(req.query['paperSize'], 'letter');
              expect(req.query['fitToPage'], 'false');
              expect(req.query['priority'], 'urgent');
              expect(req.query['totalPages'], '1');
              // pageRange was already sliced locally to page 2 -> /Count 1, not re-sliced on Agent
              expect(req.query.containsKey('pageRange'), isFalse);
              expect(
                latin1.decode(req.body, allowInvalid: true),
                contains('/MediaBox[0 0 792 612]'),
              );

              expect(record.isFailed, isFalse);
              expect(record.spoolerJobId, 305);
              expect(record.options.landscape, isTrue);
              expect(record.options.copies, 3);
            } finally {
              await server.close(force: true);
            }
          }, _RealHttpOverrides());
        });
      },
    );

    test(
      'DocumentService produces Legal Landscape (1008x612), A4 Portrait (595.28x841.89), DOCX Landscape, and 4-up Landscape photo PDFs accurately',
      () async {
        final service = DocumentService();

        // 1. DOCX table in Legal Landscape
        final docxPrepared = await service.preparePdf(
          SelectedDocument(name: 'order.docx', bytes: _mockDocxWithTable()),
          options: const PrintJobOptions(
            paperSize: PrintPaperSize.legal,
            landscape: true,
          ),
        );
        final docxStr = latin1.decode(docxPrepared.bytes, allowInvalid: true);
        expect(docxStr, contains('/MediaBox[0 0 1008 612]'));
        expect(docxPrepared.layoutAppliedInPdf, isTrue);

        // 2. A4 Portrait baseline comparison
        final portraitPrepared = await service.preparePdf(
          SelectedDocument(name: 'order.docx', bytes: _mockDocxWithTable()),
          options: const PrintJobOptions(
            paperSize: PrintPaperSize.a4,
            landscape: false,
          ),
        );
        final portraitStr =
            latin1.decode(portraitPrepared.bytes, allowInvalid: true);
        expect(portraitStr, contains('/MediaBox[0 0 595.27559 841.88976]'));

        // 3. 4-up Landscape photo batch (4 photos -> 1 A4 Landscape page 841.89 x 595.28)
        final tinyPng = Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
          0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
          0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
          0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
          0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
        ]);
        final batchDoc = SelectedDocument(
          name: '4 Photos',
          bytes: tinyPng,
          photoBatch: [tinyPng, tinyPng, tinyPng, tinyPng],
        );
        final gridPrepared = await service.preparePdf(
          batchDoc,
          options: const PrintJobOptions(
            paperSize: PrintPaperSize.a4,
            landscape: true,
            photosPerPage: 4,
          ),
        );
        final gridStr = latin1.decode(gridPrepared.bytes, allowInvalid: true);
        expect(gridPrepared.pageCount, 1);
        expect(gridStr, contains('/MediaBox[0 0 841.88976 595.27559]'));
        expect(gridStr, contains('/Count 1'));
      },
    );

    testWidgets(
      'PrintPreviewScreen -> PrintOptionsSheet roundtrip keeps Landscape + Fit/Actual synchronized',
      (tester) async {
        PrintJobOptions? rebuiltWith;
        PrintJobOptions? sheetReceivedOptions;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: PrintPreviewScreen(
                  documentName: 'Statement.pdf',
                  optionsSummary: '1 copy • All pages • A4 • Portrait',
                  pdfBytes: Uint8List.fromList(const [1, 2, 3]),
                  pageFormat: PdfPageFormat.a4,
                  initialOptions: const PrintJobOptions(),
                  onRebuildPdf: (next) async {
                    rebuiltWith = next;
                    return PreparedPdfResult(
                      bytes: Uint8List.fromList(const [4, 5, 6]),
                      pageCount: 1,
                      pageRangeAppliedInPdf: true,
                      layoutAppliedInPdf: true,
                    );
                  },
                  onPrintWithNitroQ: (currentOptions) async {
                    sheetReceivedOptions = currentOptions;
                  },
                  previewOverride: const Center(child: Text('Preview Canvas')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Landscape'));
        await tester.pump();
        await tester.tap(find.text('Actual'));
        await tester.pump();
        await tester.tap(find.text('Print'));
        await tester.pump();

        expect(rebuiltWith?.landscape, isTrue);
        expect(rebuiltWith?.scaleMode, PrintScaleMode.actual);
        expect(sheetReceivedOptions?.landscape, isTrue);
        expect(sheetReceivedOptions?.scaleMode, PrintScaleMode.actual);
      },
    );
  });
}
