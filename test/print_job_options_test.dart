import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:universal_print/models/print_job_options.dart';

void main() {
  group('PrintJobOptions', () {
    test('default values and summary string', () {
      const opts = PrintJobOptions();
      expect(opts.copies, 1);
      expect(opts.isAllPages, isTrue);
      expect(opts.paperSize, PrintPaperSize.a4);
      expect(opts.landscape, isFalse);
      expect(opts.scaleMode, PrintScaleMode.fit);
      expect(opts.summary, '1 copy • All pages • A4 • Portrait');
    });

    test('parses valid single pages and ranges cleanly', () {
      expect(PrintJobOptions.parsePageRange(''), isEmpty);
      expect(PrintJobOptions.parsePageRange('all'), isEmpty);
      expect(PrintJobOptions.parsePageRange('1'), [const PageRangeSpan(1, 1)]);
      expect(
        PrintJobOptions.parsePageRange('1-3, 5, 7 - 9'),
        [
          const PageRangeSpan(1, 3),
          const PageRangeSpan(5, 5),
          const PageRangeSpan(7, 9),
        ],
      );
      expect(PrintJobOptions.normalizePageRange('1-3, 5, 7 - 9'), '1-3,5,7-9');
    });

    test('rejects malformed or inverted page ranges', () {
      expect(PrintJobOptions.parsePageRange('0'), isNull);
      expect(PrintJobOptions.parsePageRange('5-2'), isNull);
      expect(PrintJobOptions.parsePageRange('1,,3'), isNull);
      expect(PrintJobOptions.parsePageRange('1-3;calc.exe'), isNull);
      expect(PrintJobOptions.parsePageRange('-5'), isNull);
      expect(PrintJobOptions.isValidPageRange('abc'), isFalse);
    });

    test('builds portrait and landscape page formats', () {
      expect(
        PrintPaperSize.a4.pdfPageFormat(landscape: false),
        PdfPageFormat.a4,
      );
      expect(
        PrintPaperSize.letter.pdfPageFormat(landscape: true),
        PdfPageFormat.letter.landscape,
      );
    });

    test('copyWith clamps copies to valid bounds', () {
      const base = PrintJobOptions();
      expect(base.copyWith(copies: 0).copies, 1);
      expect(base.copyWith(copies: 150).copies, 99);
      expect(base.copyWith(copies: 4).copies, 4);
    });

    test('needsClientPdfTransform detects layout, scale, grid, and page changes', () {
      expect(const PrintJobOptions().needsClientPdfTransform, isFalse);
      expect(const PrintJobOptions(copies: 3).needsClientPdfTransform, isFalse);
      expect(
        const PrintJobOptions(pageRange: '2').needsClientPdfTransform,
        isTrue,
      );
      expect(
        const PrintJobOptions(landscape: true).needsClientPdfTransform,
        isTrue,
      );
      expect(
        const PrintJobOptions(paperSize: PrintPaperSize.letter)
            .needsClientPdfTransform,
        isTrue,
      );
      expect(
        const PrintJobOptions(scaleMode: PrintScaleMode.actual)
            .needsClientPdfTransform,
        isTrue,
      );
      expect(
        const PrintJobOptions(photosPerPage: 2).needsClientPdfTransform,
        isTrue,
      );
      expect(
        const PrintJobOptions(scaleMode: PrintScaleMode.actual).summary,
        contains('Actual size'),
      );
    });

    test('resolveZeroBasedPages deduplicates and validates bounds', () {
      expect(
        PrintJobOptions.resolveZeroBasedPages(
          const PrintJobOptions(pageRange: '1-2, 2, 4'),
          5,
        ),
        [0, 1, 3],
      );

      expect(
        () => PrintJobOptions.resolveZeroBasedPages(
          const PrintJobOptions(pageRange: '2'),
          1,
        ),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('document has 1 page'),
        )),
      );
    });
  });
}
