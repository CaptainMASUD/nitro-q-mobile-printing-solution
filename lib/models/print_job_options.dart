import 'package:pdf/pdf.dart';

/// Supported paper dimensions for generated PDFs and printer job settings.
enum PrintPaperSize {
  a4('A4', 'a4'),
  letter('Letter', 'letter'),
  legal('Legal', 'legal');

  const PrintPaperSize(this.label, this.apiValue);

  final String label;
  final String apiValue;

  PdfPageFormat pdfPageFormat({required bool landscape}) {
    final base = switch (this) {
      PrintPaperSize.a4 => PdfPageFormat.a4,
      PrintPaperSize.letter => PdfPageFormat.letter,
      PrintPaperSize.legal => PdfPageFormat.legal,
    };
    return landscape ? base.landscape : base;
  }
}

/// How pages should be scaled onto physical paper.
enum PrintScaleMode {
  fit('Fit to page', 'fit'),
  actual('Actual size', 'noscale');

  const PrintScaleMode(this.label, this.apiValue);

  final String label;
  final String apiValue;
}

/// Print queue scheduling priority assigned to a job.
enum PrintJobPriority {
  low('Low', 'low', 0),
  normal('Normal', 'normal', 1),
  high('High', 'high', 2),
  urgent('Urgent', 'urgent', 3);

  const PrintJobPriority(this.label, this.apiValue, this.weight);

  final String label;
  final String apiValue;
  final int weight;

  static PrintJobPriority fromString(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    return PrintJobPriority.values.firstWhere(
      (p) => p.apiValue == norm || p.label.toLowerCase() == norm || p.weight.toString() == norm,
      orElse: () => PrintJobPriority.normal,
    );
  }
}

/// Inclusive 1-based page range.
class PageRangeSpan {
  const PageRangeSpan(this.start, this.end);

  final int start;
  final int end;

  String get formatted => start == end ? '$start' : '$start-$end';

  @override
  bool operator ==(Object other) =>
      other is PageRangeSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Per-job print options chosen before submitting a document.
class PrintJobOptions {
  const PrintJobOptions({
    this.copies = 1,
    this.pageRange = '',
    this.paperSize = PrintPaperSize.a4,
    this.landscape = false,
    this.scaleMode = PrintScaleMode.fit,
    this.photosPerPage = 1,
    this.priority = PrintJobPriority.normal,
    this.scheduledAt,
  }) : assert(copies >= 1 && copies <= 99);

  final int copies;
  final String pageRange;
  final PrintPaperSize paperSize;
  final bool landscape;
  final PrintScaleMode scaleMode;
  final int photosPerPage;
  final PrintJobPriority priority;
  final DateTime? scheduledAt;

  static final RegExp _singlePageRe = RegExp(r'^(\d+)$');
  static final RegExp _rangeRe = RegExp(r'^(\d+)\s*-\s*(\d+)$');

  bool get isScheduledInFuture =>
      scheduledAt != null && scheduledAt!.isAfter(DateTime.now().add(const Duration(seconds: 2)));

  bool get isAllPages {
    final trimmed = pageRange.trim();
    return trimmed.isEmpty || trimmed.toLowerCase() == 'all';
  }

  /// True when any page selection, paper size, orientation, or scaling option
  /// differs from an unaltered full-document A4 portrait fit pass-through.
  bool get needsClientPdfTransform =>
      !isAllPages ||
      landscape ||
      paperSize != PrintPaperSize.a4 ||
      scaleMode != PrintScaleMode.fit ||
      photosPerPage > 1;

  String get normalizedPageRange => normalizePageRange(pageRange) ?? '';

  String get summary {
    final copyLabel = copies == 1 ? '1 copy' : '$copies copies';
    final pagesLabel =
        isAllPages ? 'All pages' : 'Pages ${normalizedPageRange.isEmpty ? pageRange.trim() : normalizedPageRange}';
    final orientLabel = landscape ? 'Landscape' : 'Portrait';
    final scaleLabel = scaleMode == PrintScaleMode.actual ? ' • Actual size' : '';
    final gridLabel = photosPerPage > 1 ? ' • ${photosPerPage}x grid' : '';
    final prioLabel = priority != PrintJobPriority.normal ? ' • ${priority.label} priority' : '';
    final schedLabel = scheduledAt != null
        ? ' • Scheduled ${_fmtShortDateTime(scheduledAt!)}'
        : '';
    return '$copyLabel • $pagesLabel • ${paperSize.label} • $orientLabel$scaleLabel$gridLabel$prioLabel$schedLabel';
  }

  static String _fmtShortDateTime(DateTime dt) {
    final local = dt.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(local.day)}/${p(local.month)} ${p(local.hour)}:${p(local.minute)}';
  }

  Map<String, dynamic> toJson() => {
        'copies': copies,
        'pageRange': pageRange,
        'paperSize': paperSize.apiValue,
        'landscape': landscape,
        'scaleMode': scaleMode.apiValue,
        'photosPerPage': photosPerPage,
        'priority': priority.apiValue,
        if (scheduledAt != null) 'scheduledAt': scheduledAt!.toUtc().toIso8601String(),
      };

  factory PrintJobOptions.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const PrintJobOptions();
    final paperRaw = (m['paperSize'] as String? ?? 'a4').toLowerCase();
    final scaleRaw = (m['scaleMode'] as String? ?? 'fit').toLowerCase();
    return PrintJobOptions(
      copies: ((m['copies'] as num?)?.toInt() ?? 1).clamp(1, 99),
      pageRange: m['pageRange'] as String? ?? '',
      paperSize: PrintPaperSize.values.firstWhere(
        (p) => p.apiValue == paperRaw,
        orElse: () => PrintPaperSize.a4,
      ),
      landscape: m['landscape'] == true,
      scaleMode: PrintScaleMode.values.firstWhere(
        (s) => s.apiValue == scaleRaw,
        orElse: () => PrintScaleMode.fit,
      ),
      photosPerPage: ((m['photosPerPage'] as num?)?.toInt() ?? 1),
      priority: PrintJobPriority.fromString(m['priority'] as String?),
      scheduledAt: m['scheduledAt'] is String
          ? DateTime.tryParse(m['scheduledAt'] as String)?.toLocal()
          : null,
    );
  }

  /// Parses a user-entered page range such as `1-3, 5, 7-9`.
  ///
  /// Returns an empty list for blank/`all`, or `null` if invalid.
  static List<PageRangeSpan>? parsePageRange(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'all') {
      return const [];
    }

    final parts = trimmed.split(',');
    final spans = <PageRangeSpan>[];

    for (final rawPart in parts) {
      final part = rawPart.trim();
      if (part.isEmpty) return null;

      final singleMatch = _singlePageRe.firstMatch(part);
      if (singleMatch != null) {
        final page = int.tryParse(singleMatch.group(1)!);
        if (page == null || page < 1 || page > 9999) return null;
        spans.add(PageRangeSpan(page, page));
        continue;
      }

      final rangeMatch = _rangeRe.firstMatch(part);
      if (rangeMatch != null) {
        final start = int.tryParse(rangeMatch.group(1)!);
        final end = int.tryParse(rangeMatch.group(2)!);
        if (start == null ||
            end == null ||
            start < 1 ||
            end > 9999 ||
            end < start) {
          return null;
        }
        spans.add(PageRangeSpan(start, end));
        continue;
      }

      return null;
    }

    return spans;
  }

  static bool isValidPageRange(String raw) => parsePageRange(raw) != null;

  static String? normalizePageRange(String raw) {
    final spans = parsePageRange(raw);
    if (spans == null) return null;
    if (spans.isEmpty) return '';
    return spans.map((s) => s.formatted).join(',');
  }

  /// Resolves [options.pageRange] against a known [totalPages] count into unique
  /// 0-based page indices, throwing a clear [FormatException] if any page exceeds bounds.
  static List<int> resolveZeroBasedPages(PrintJobOptions options, int totalPages) {
    if (totalPages <= 0) {
      throw const FormatException('Document has no printable pages.');
    }
    if (options.isAllPages) {
      return [for (var i = 0; i < totalPages; i++) i];
    }

    final spans = parsePageRange(options.pageRange);
    if (spans == null || spans.isEmpty) {
      throw const FormatException(
        'Invalid page range. Enter pages like 1-3, 5.',
      );
    }

    final seen = <int>{};
    final result = <int>[];
    for (final span in spans) {
      for (var p = span.start; p <= span.end; p++) {
        if (p > totalPages) {
          throw FormatException(
            'Page $p is out of range (document has $totalPages page${totalPages == 1 ? '' : 's'}).',
          );
        }
        final zeroIdx = p - 1;
        if (seen.add(zeroIdx)) {
          result.add(zeroIdx);
        }
      }
    }
    return result;
  }

  PrintJobOptions copyWith({
    int? copies,
    String? pageRange,
    PrintPaperSize? paperSize,
    bool? landscape,
    PrintScaleMode? scaleMode,
    int? photosPerPage,
    PrintJobPriority? priority,
    DateTime? scheduledAt,
    bool clearScheduledAt = false,
  }) {
    final effectivePhotos = photosPerPage ?? this.photosPerPage;
    return PrintJobOptions(
      copies: (copies ?? this.copies).clamp(1, 99),
      pageRange: pageRange ?? this.pageRange,
      paperSize: paperSize ?? this.paperSize,
      landscape: landscape ?? this.landscape,
      scaleMode: scaleMode ?? this.scaleMode,
      photosPerPage:
          (effectivePhotos == 2 || effectivePhotos == 4) ? effectivePhotos : 1,
      priority: priority ?? this.priority,
      scheduledAt: clearScheduledAt ? null : (scheduledAt ?? this.scheduledAt),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PrintJobOptions &&
      other.copies == copies &&
      other.normalizedPageRange == normalizedPageRange &&
      other.paperSize == paperSize &&
      other.landscape == landscape &&
      other.scaleMode == scaleMode &&
      other.photosPerPage == photosPerPage &&
      other.priority == priority &&
      other.scheduledAt == scheduledAt;

  @override
  int get hashCode => Object.hash(
        copies,
        normalizedPageRange,
        paperSize,
        landscape,
        scaleMode,
        photosPerPage,
        priority,
        scheduledAt,
      );
}
