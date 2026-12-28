import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/screens/print_preview_screen.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/excel_preview_view.dart';
import 'package:universal_print/widgets/nitro_mobile_artwork.dart';

void main() {
  Widget wrap(
    Widget child, {
    ThemeData? theme,
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) {
    return MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: child,
      ),
    );
  }

  testWidgets(
      'PrintPreviewScreen uses custom NitroQ chrome without stock PdfPreview bar',
      (tester) async {
    var shared = false;
    var printed = false;

    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Employee_ID_Card_2026_Super_Long_File_Name.pdf',
          optionsSummary: '1 copy • All pages • A4 • Portrait',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.a4,
          onShare: () async {
            shared = true;
            return true;
          },
          onPrint: () async {
            printed = true;
            return true;
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(MobileDocTypeBadge), findsOneWidget);
    expect(
      find.text('Employee_ID_Card_2026_Super_Long_File_Name.pdf'),
      findsOneWidget,
    );
    expect(find.text('1 copy • All pages • A4 • Portrait'), findsOneWidget);

    final pdfPreview = tester.widget<PdfPreview>(find.byType(PdfPreview));
    expect(pdfPreview.useActions, isFalse);
    expect(pdfPreview.canDebug, isFalse);
    expect(pdfPreview.allowPrinting, isFalse);
    expect(pdfPreview.allowSharing, isFalse);
    expect(pdfPreview.scrollViewDecoration, const BoxDecoration(color: Colors.transparent));
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.text('Share'));
    await tester.pump();
    expect(shared, isTrue);

    await tester.tap(find.text('Print'));
    await tester.pump();
    expect(printed, isTrue);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PrintPreviewScreen renders cleanly on compact 320x568 with 1.35x text and dark theme',
      (tester) async {
    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Quarterly_Report.xlsx',
          optionsSummary: '2 copies • Pages 1-4 • Letter • Landscape',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.letter.landscape,
          previewOverride: const Center(child: Text('Preview Canvas')),
        ),
        theme: AppTheme.dark(),
        size: const Size(320, 568),
        textScale: 1.35,
      ),
    );
    await tester.pump();

    expect(find.text('Quarterly_Report.xlsx'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Print'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PrintPreviewScreen back button pops route', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PrintPreviewScreen(
                        documentName: 'Test.pdf',
                        optionsSummary: '1 copy • All pages • A4 • Portrait',
                        pdfBytes: Uint8List.fromList(const [1, 2, 3]),
                        pageFormat: PdfPageFormat.a4,
                        previewOverride: const SizedBox.shrink(),
                      ),
                    ),
                  );
                },
                child: const Text('Open Preview'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Preview'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintPreviewScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintPreviewScreen), findsNothing);
  });

  testWidgets(
      'Spreadsheet PrintPreviewScreen opens Sheet & Cutoffs view with PC cut lines and live Landscape switch',
      (tester) async {
    PrintJobOptions? rebuiltWith;
    final wideSheets = [
      ExcelSheetData(
        name: 'Orders',
        rows: [
          [
            for (var c = 1; c <= 10; c++) 'ColumnHeader_$c',
          ],
          [
            for (var c = 1; c <= 10; c++) 'DataValue_Row1_$c',
          ],
        ],
      ),
      const ExcelSheetData(
        name: 'Totals',
        rows: [
          ['Item', 'Amount'],
          ['Paper', '500'],
        ],
      ),
    ];

    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Monthly_Orders.xlsx',
          optionsSummary: '1 copy • All pages • A4 • Portrait',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.a4,
          initialOptions: const PrintJobOptions(),
          spreadsheetSheets: wideSheets,
          onRebuildPdf: (next) async {
            rebuiltWith = next;
            return PreparedPdfResult(
              bytes: Uint8List.fromList(const [4, 5, 6]),
              pageCount: 1,
              pageRangeAppliedInPdf: true,
              layoutAppliedInPdf: true,
            );
          },
          previewOverride: const Center(child: Text('PDF Canvas')),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ExcelPreviewView), findsOneWidget);
    expect(find.text('Sheet & Cutoffs'), findsOneWidget);
    expect(find.text('Print Pages'), findsOneWidget);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Totals'), findsOneWidget);
    expect(find.text('Cut'), findsWidgets);

    // Switch to Landscape live and confirm rebuild triggers
    await tester.tap(find.text('Landscape'));
    await tester.pump();
    expect(rebuiltWith?.landscape, isTrue);

    // Switch second worksheet tab
    await tester.tap(find.text('Totals'));
    await tester.pump();
    expect(find.text('All columns fit width'), findsOneWidget);

    // Switch to Print Pages PDF tab
    await tester.tap(find.text('Print Pages'));
    await tester.pump();
    expect(find.text('PDF Canvas'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('PrintPreviewScreen forwards updated options to onPrintWithNitroQ',
      (tester) async {
    PrintJobOptions? printedOptions;
    const sheets = [
      ExcelSheetData(
        name: 'Sheet1',
        rows: [
          ['Col1', 'Col2', 'Col3', 'Col4', 'Col5', 'Col6', 'Col7', 'Col8'],
          ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'],
        ],
      ),
    ];

    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Budget.xlsx',
          optionsSummary: '1 copy • All pages • A4 • Portrait',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.a4,
          initialOptions: const PrintJobOptions(),
          spreadsheetSheets: sheets,
          onRebuildPdf: (next) async => PreparedPdfResult(
            bytes: Uint8List.fromList(const [4, 5, 6]),
            pageCount: 1,
            pageRangeAppliedInPdf: true,
            layoutAppliedInPdf: true,
          ),
          onPrintWithNitroQ: (currentOptions) async {
            printedOptions = currentOptions;
          },
          previewOverride: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Landscape'));
    await tester.pump();

    await tester.tap(find.text('Print'));
    await tester.pump();

    expect(printedOptions?.landscape, isTrue);
  });

  testWidgets(
      'Non-spreadsheet PrintPreviewScreen toggles Landscape live and syncs options back',
      (tester) async {
    PrintJobOptions? rebuiltWith;
    PrintJobOptions? syncedOptions;
    PrintJobOptions? printedOptions;

    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Invoice.pdf',
          optionsSummary: '1 copy • All pages • A4 • Portrait',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.a4,
          initialOptions: const PrintJobOptions(),
          onRebuildPdf: (next) async {
            rebuiltWith = next;
            return PreparedPdfResult(
              bytes: Uint8List.fromList(const [7, 8, 9]),
              pageCount: 1,
              pageRangeAppliedInPdf: true,
              layoutAppliedInPdf: true,
            );
          },
          onOptionsChanged: (next) => syncedOptions = next,
          onPrintWithNitroQ: (currentOptions) async {
            printedOptions = currentOptions;
          },
          previewOverride: const Center(child: Text('PDF Canvas')),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Portrait'), findsOneWidget);
    expect(find.text('Landscape'), findsOneWidget);
    expect(find.text('Fit'), findsOneWidget);
    expect(find.text('Actual'), findsOneWidget);

    await tester.tap(find.text('Landscape'));
    await tester.pump();

    expect(rebuiltWith?.landscape, isTrue);
    expect(syncedOptions?.landscape, isTrue);
    expect(find.text('1 copy • All pages • A4 • Landscape'), findsOneWidget);

    await tester.tap(find.text('Print'));
    await tester.pump();
    expect(printedOptions?.landscape, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PrintPreviewScreen reverts options cleanly when onRebuildPdf fails',
      (tester) async {
    PrintJobOptions? syncedOptions;

    await tester.pumpWidget(
      wrap(
        PrintPreviewScreen(
          documentName: 'Broken.pdf',
          optionsSummary: '1 copy • All pages • A4 • Portrait',
          pdfBytes: Uint8List.fromList(const [1, 2, 3]),
          pageFormat: PdfPageFormat.a4,
          initialOptions: const PrintJobOptions(),
          onRebuildPdf: (_) async {
            throw const FormatException('Cannot rotate PDF.');
          },
          onOptionsChanged: (next) => syncedOptions = next,
          previewOverride: const Center(child: Text('PDF Canvas')),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Landscape'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(syncedOptions?.landscape, isFalse);
    expect(find.text('1 copy • All pages • A4 • Portrait'), findsOneWidget);
  });
}
