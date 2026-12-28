import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/print_options_sheet.dart';

void main() {
  final sampleDoc = SelectedDocument(
    name: 'Invoice_2026.pdf',
    bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 mock')),
  );

  const samplePrinter = PrinterDevice(
    id: 'p1',
    name: 'HP LaserJet Pro M12a',
    type: PrinterType.smb,
    host: '192.168.15.12',
    port: 445,
    shareName: 'HPLaserJet',
    useConnector: true,
    connectorPort: 9123,
  );

  testWidgets('PrintOptionsSheet adjusts copies, paper, orientation, and custom page range',
      (tester) async {
    PrinterDevice? chosenPrinter;
    PrintJobOptions? chosenOptions;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: PrintOptionsSheet(
            document: sampleDoc,
            printers: const [samplePrinter],
            onSelectSystem: (_) {},
            onSelectPrinter: (printer, options) {
              chosenPrinter = printer;
              chosenOptions = options;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Print Document'), findsOneWidget);
    expect(find.text('Invoice_2026.pdf'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    // Increment copies twice (1 -> 3)
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);

    // Choose Landscape + Letter
    await tester.tap(find.text('Landscape'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Letter'));
    await tester.pumpAndSettle();

    // Default printer is pre-selected in the bottom dropdown
    expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);

    // Enable Custom range and test invalid validation first
    await tester.tap(find.text('Custom range'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '5-2');
    await tester.tap(find.text('Print Now'));
    await tester.pumpAndSettle();

    expect(find.text('Enter pages like 1-3, 5'), findsOneWidget);
    expect(chosenPrinter, isNull);

    // Fix range to valid and submit via fixed Print Now pill button
    await tester.enterText(find.byType(TextField), '1-2, 4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Print Now'));
    await tester.pumpAndSettle();

    expect(chosenPrinter?.name, 'HP LaserJet Pro M12a');
    expect(chosenOptions?.copies, 3);
    expect(chosenOptions?.landscape, isTrue);
    expect(chosenOptions?.paperSize, PrintPaperSize.letter);
    expect(chosenOptions?.pageRange, '1-2,4');
  });

  testWidgets('PrintOptionsSheet renders without overflow on compact 320px width at 1.35x text scale',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.35),
            ),
            child: Scaffold(
              body: PrintOptionsSheet(
                document: sampleDoc,
                printers: const [samplePrinter],
                onPreview: (_) async => null,
                onSelectSystem: (_) {},
                onSelectPrinter: (_, __) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('PrintOptionsSheet shows Grid selector for multi-photo batches', (tester) async {
    PrintJobOptions? chosen;
    final photoBatch = SelectedDocument(
      name: '4 Photos',
      bytes: Uint8List.fromList([1, 2, 3]),
      photoBatch: [
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList([4, 5, 6]),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: PrintOptionsSheet(
            document: photoBatch,
            printers: const [samplePrinter],
            onSelectSystem: (opts) => chosen = opts,
            onSelectPrinter: (_, __) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('1 / page'), findsOneWidget);
    expect(find.text('2 / page'), findsOneWidget);
    expect(find.text('4 / page'), findsOneWidget);

    await tester.tap(find.text('4 / page'));
    await tester.pumpAndSettle();
    // Switch printer dropdown from default printer to Android print service, then tap Print Now
    await tester.tap(find.text('HP LaserJet Pro M12a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Android print service'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Print Now'));
    await tester.pumpAndSettle();

    expect(chosen?.photosPerPage, 4);
  });

  testWidgets('PrintOptionsSheet Eye preview icon validates and forwards selected settings',
      (tester) async {
    PrintJobOptions? previewedOptions;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: PrintOptionsSheet(
            document: sampleDoc,
            printers: const [samplePrinter],
            onPreview: (opts) async {
              previewedOptions = opts;
              return null;
            },
            onSelectSystem: (_) {},
            onSelectPrinter: (_, __) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);

    await tester.tap(find.text('Landscape'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Legal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Actual size'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Preview'));
    await tester.pumpAndSettle();

    expect(previewedOptions?.landscape, isTrue);
    expect(previewedOptions?.paperSize, PrintPaperSize.legal);
    expect(previewedOptions?.scaleMode, PrintScaleMode.actual);
    expect(previewedOptions?.copies, 2);
  });

  testWidgets('PrintOptionsSheet surfaces inline preview errors and clears them on edit',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: PrintOptionsSheet(
            document: sampleDoc,
            printers: const [samplePrinter],
            onPreview: (_) async => 'Page 2 is out of range (document has 1 page).',
            onSelectSystem: (_) {},
            onSelectPrinter: (_, __) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Preview'));
    await tester.pumpAndSettle();

    expect(
      find.text('Page 2 is out of range (document has 1 page).'),
      findsOneWidget,
    );

    // Changing any print setting clears the stale inline error banner
    await tester.tap(find.text('Landscape'));
    await tester.pumpAndSettle();

    expect(
      find.text('Page 2 is out of range (document has 1 page).'),
      findsNothing,
    );
  });
}
