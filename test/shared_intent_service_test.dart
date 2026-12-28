import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/shared_intent_service.dart';
import 'package:universal_print/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SharedIntentService', () {
    test('parsePayloads extracts valid file payloads and ignores garbage', () {
      final parsed = SharedIntentService.parsePayloads([
        {'name': 'invoice.pdf', 'path': '/tmp/invoice.pdf', 'mimeType': 'application/pdf'},
        {'name': 'broken.pdf', 'path': '', 'error': 'File exceeds limit'},
        'invalid-item',
        {'name': 'missing-path.pdf'},
      ]);

      expect(parsed.length, 2);
      expect(parsed[0].name, 'invoice.pdf');
      expect(parsed[0].path, '/tmp/invoice.pdf');
      expect(parsed[1].error, 'File exceeds limit');
    });

    test('parsePayloads preserves Android PrintService attributes and Chrome URL metadata', () {
      final parsed = SharedIntentService.parsePayloads([
        {
          'name': 'Gmail_Thread.pdf',
          'path': '/tmp/gmail.pdf',
          'mimeType': 'application/pdf',
          'isSystemPrint': true,
          'targetPrinterId': 'hp_123',
          'copies': 3,
          'paperSize': 'letter',
          'landscape': true,
        },
        {
          'name': 'Article.txt',
          'path': '/tmp/article.txt',
          'mimeType': 'text/plain',
          'subject': 'Receipt Summary',
          'sourceUrl': 'https://example.com/receipt',
        },
      ]);

      expect(parsed, hasLength(2));
      expect(parsed[0].isSystemPrint, isTrue);
      expect(parsed[0].targetPrinterId, 'hp_123');
      expect(parsed[0].copies, 3);
      expect(parsed[0].paperSize, 'letter');
      expect(parsed[0].landscape, isTrue);
      expect(parsed[1].subject, 'Receipt Summary');
      expect(parsed[1].sourceUrl, 'https://example.com/receipt');
    });

    test('resolveDocumentName infers missing extension from MIME type', () {
      const payload = SharedFilePayload(
        name: 'WhatsApp Document 2026',
        path: '/tmp/doc',
        mimeType: 'application/pdf',
      );
      expect(SharedIntentService.resolveDocumentName(payload), 'WhatsApp Document 2026.pdf');

      const htmlPayload = SharedFilePayload(
        name: 'SavedPage',
        path: '/tmp/page',
        mimeType: 'text/html',
      );
      expect(SharedIntentService.resolveDocumentName(htmlPayload), 'SavedPage.html');

      const emlPayload = SharedFilePayload(
        name: 'OrderEmail',
        path: '/tmp/msg',
        mimeType: 'message/rfc822',
      );
      expect(SharedIntentService.resolveDocumentName(emlPayload), 'OrderEmail.eml');
    });

    test('loadDocuments reads temp file, returns SelectedDocument, and deletes staging file',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('up_share_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final tempFile = File('${tempDir.path}/receipt.pdf');
      await tempFile.writeAsBytes(utf8.encode('%PDF-1.4 shared payload'));

      final docs = await SharedIntentService.loadDocuments([
        SharedFilePayload(
          name: 'receipt.pdf',
          path: tempFile.path,
          mimeType: 'application/pdf',
        ),
      ]);

      expect(docs.length, 1);
      expect(docs.single.name, 'receipt.pdf');
      expect(docs.single.extension, 'pdf');
      expect(await tempFile.exists(), isFalse);
    });

    test('loadDocuments rejects unsupported extension cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('up_share_bad_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final tempFile = File('${tempDir.path}/archive.zip');
      await tempFile.writeAsBytes([1, 2, 3, 4]);

      expect(
        () => SharedIntentService.loadDocuments([
          SharedFilePayload(
            name: 'archive.zip',
            path: tempFile.path,
            mimeType: 'application/zip',
          ),
        ]),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('DocumentService.imagesToPdf merges multiple shared photos into a PDF', () async {
      // Minimal valid 1x1 transparent PNG
      final tinyPng = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);

      final docService = DocumentService();
      final pdfBytes = await docService.imagesToPdf([tinyPng, tinyPng]);
      expect(pdfBytes.isNotEmpty, isTrue);
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });

  testWidgets('PrintShell auto-loads initial Android shared PDF and opens Print Options',
      (tester) async {
    final sharedFile = File('${Directory.systemTemp.path}/up_Contract_Scan_${DateTime.now().microsecondsSinceEpoch}.pdf');
    await tester.runAsync(() async {
      await sharedFile.writeAsBytes(utf8.encode('%PDF-1.4 contract'));
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await sharedFile.exists()) await sharedFile.delete();
      });
    });

    const shareChannel = MethodChannel('universal_print/share');
    var mockCalled = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      shareChannel,
      (call) async {
        if (call.method == 'getInitialSharedFiles') {
          mockCalled = true;
          return [
            {
              'name': 'Contract_Scan.pdf',
              'path': sharedFile.path,
              'mimeType': 'application/pdf',
            }
          ];
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, null);
    });

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintShell(controller: controller),
      ),
    );
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (await tester.runAsync(sharedFile.exists) == false) break;
    }
    await tester.pumpAndSettle();

    expect(mockCalled, isTrue);
    expect(await tester.runAsync(sharedFile.exists), isFalse);
    expect(find.text('Contract_Scan.pdf'), findsWidgets);
    expect(find.text('Print Document'), findsOneWidget);
  });

  testWidgets('PrintShell pre-populates PrintOptionsSheet from Android PrintService attributes',
      (tester) async {
    final sharedFile = File(
      '${Directory.systemTemp.path}/up_Gmail_${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    await tester.runAsync(() async {
      await sharedFile.writeAsBytes(utf8.encode('%PDF-1.4 gmail print'));
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await sharedFile.exists()) await sharedFile.delete();
      });
    });

    const shareChannel = MethodChannel('universal_print/share');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      shareChannel,
      (call) async {
        if (call.method == 'getInitialSharedFiles') {
          return [
            {
              'name': 'Gmail_Email.pdf',
              'path': sharedFile.path,
              'mimeType': 'application/pdf',
              'isSystemPrint': true,
              'copies': 4,
              'paperSize': 'letter',
              'landscape': true,
            }
          ];
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, null);
    });

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintShell(controller: controller),
      ),
    );
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (await tester.runAsync(sharedFile.exists) == false) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('Gmail_Email.pdf'), findsWidgets);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Letter'), findsOneWidget);
    expect(find.text('Landscape'), findsOneWidget);
  });

  test('loadDocuments detects Chrome/Telegram extensionless downloads via magic bytes and OLE2 .doc',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('up_chrome_tg_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final pdfFile = File('${tempDir.path}/download_101');
    await pdfFile.writeAsBytes(utf8.encode('%PDF-1.4 chrome download'));

    final rtfFile = File('${tempDir.path}/telegram_note');
    await rtfFile.writeAsBytes(utf8.encode(r'{\rtf1\ansi Telegram Note\par}'));

    final docFile = File('${tempDir.path}/legacy_word');
    await docFile.writeAsBytes([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]);

    final docs = await SharedIntentService.loadDocuments([
      SharedFilePayload(
        name: 'download_101',
        path: pdfFile.path,
        mimeType: 'application/octet-stream',
      ),
      SharedFilePayload(
        name: 'telegram_note',
        path: rtfFile.path,
        mimeType: 'application/octet-stream',
      ),
      SharedFilePayload(
        name: 'legacy_word',
        path: docFile.path,
        mimeType: 'application/msword',
      ),
    ]);

    expect(docs, hasLength(3));
    expect(docs[0].name, 'download_101.pdf');
    expect(docs[0].extension, 'pdf');
    expect(docs[1].name, 'telegram_note.rtf');
    expect(docs[1].extension, 'rtf');
    expect(docs[2].name, 'legacy_word.doc');
    expect(docs[2].extension, 'doc');
  });

  testWidgets('PrintOptionsSheet updates live when paired printers load after opening',
      (tester) async {
    final sharedFile = File(
      '${Directory.systemTemp.path}/up_Chrome_DL_${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    await tester.runAsync(() async {
      await sharedFile.writeAsBytes(utf8.encode('%PDF-1.4 browser dl'));
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await sharedFile.exists()) await sharedFile.delete();
      });
    });

    const shareChannel = MethodChannel('universal_print/share');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      shareChannel,
      (call) async {
        if (call.method == 'getInitialSharedFiles') {
          return [
            {
              'name': 'Chrome_Ticket.pdf',
              'path': sharedFile.path,
              'mimeType': 'application/pdf',
            }
          ];
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(shareChannel, null);
    });

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintShell(controller: controller),
      ),
    );
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (await tester.runAsync(sharedFile.exists) == false) break;
    }
    await tester.pumpAndSettle();

    // Initially no printers saved -> falls back to Android print service
    expect(find.text('Android print service'), findsOneWidget);

    // Paired printer arrives right after sheet opened -> dropdown updates live & auto-selects it
    await controller.savePrinter(const PrinterDevice(
      id: 'p_live',
      name: 'HP LaserJet Office',
      host: '192.168.1.44',
      type: PrinterType.windowsConnector,
      shareName: 'HPLaserJet',
      useConnector: true,
    ));
    await tester.pumpAndSettle();

    expect(find.text('HP LaserJet Office'), findsOneWidget);
  });
}
