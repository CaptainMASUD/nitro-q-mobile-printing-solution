import 'dart:convert';

/// Represents an ink, toner, or maintenance supply level reported by a printer.
class SupplyLevel {
  const SupplyLevel({
    required this.name,
    this.type = 'supply',
    this.levelPercent,
    this.colorHex,
    this.stateNote,
  });

  final String name;
  final String type;

  /// Percentage `0..100` when explicitly reported by IPP/SNMP; `null` when the
  /// driver/protocol only exposes a Low/Empty warning or no sensor data.
  final int? levelPercent;
  final String? colorHex;
  final String? stateNote;

  bool get isLow =>
      (stateNote?.toLowerCase().contains('low') ?? false) ||
      (levelPercent != null && levelPercent! > 0 && levelPercent! <= 15);

  bool get isEmpty =>
      (stateNote?.toLowerCase().contains('empty') ?? false) ||
      levelPercent == 0;

  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type,
        if (levelPercent != null) 'levelPercent': levelPercent,
        if (colorHex != null) 'colorHex': colorHex,
        if (stateNote != null) 'stateNote': stateNote,
      };

  factory SupplyLevel.fromJson(Map<String, dynamic> m) => SupplyLevel(
        name: m['name'] as String? ?? 'Ink / Toner',
        type: m['type'] as String? ?? 'supply',
        levelPercent: (m['levelPercent'] as num?)?.toInt(),
        colorHex: m['colorHex'] as String?,
        stateNote: m['stateNote'] as String?,
      );
}

/// Hardware/driver printing capabilities detected automatically from IPP or Windows Agent.
class PrinterCapabilities {
  const PrinterCapabilities({
    this.supportsColor,
    this.supportsDuplex,
    this.supportedPaperSizes = const [],
    this.acceptsPdf = true,
    this.canPauseJob = false,
    this.canResumeJob = false,
    this.canCancelJob = false,
    this.detectedAt,
  });

  final bool? supportsColor;
  final bool? supportsDuplex;
  final List<String> supportedPaperSizes;
  final bool acceptsPdf;
  final bool canPauseJob;
  final bool canResumeJob;
  final bool canCancelJob;
  final DateTime? detectedAt;

  String get colorLabel => switch (supportsColor) {
        true => 'Color',
        false => 'Monochrome',
        null => 'Unknown',
      };

  String get summaryLine {
    final parts = <String>[];
    if (supportsColor != null) {
      parts.add(supportsColor! ? 'Color' : 'Mono');
    }
    if (supportsDuplex == true) {
      parts.add('Duplex');
    }
    if (supportedPaperSizes.isNotEmpty) {
      parts.add(supportedPaperSizes.take(3).join('/'));
    }
    return parts.join(' • ');
  }

  Map<String, dynamic> toJson() => {
        if (supportsColor != null) 'supportsColor': supportsColor,
        if (supportsDuplex != null) 'supportsDuplex': supportsDuplex,
        if (supportedPaperSizes.isNotEmpty)
          'supportedPaperSizes': supportedPaperSizes,
        'acceptsPdf': acceptsPdf,
        'canPauseJob': canPauseJob,
        'canResumeJob': canResumeJob,
        'canCancelJob': canCancelJob,
        if (detectedAt != null) 'detectedAt': detectedAt!.toUtc().toIso8601String(),
      };

  factory PrinterCapabilities.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const PrinterCapabilities();
    return PrinterCapabilities(
      supportsColor: m['supportsColor'] as bool?,
      supportsDuplex: m['supportsDuplex'] as bool?,
      supportedPaperSizes:
          (m['supportedPaperSizes'] as List?)?.whereType<String>().toList() ??
              const [],
      acceptsPdf: m['acceptsPdf'] as bool? ?? true,
      canPauseJob: m['canPauseJob'] == true,
      canResumeJob: m['canResumeJob'] == true,
      canCancelJob: m['canCancelJob'] == true,
      detectedAt: m['detectedAt'] is String
          ? DateTime.tryParse(m['detectedAt'] as String)?.toLocal()
          : null,
    );
  }
}

/// Real-time operational health, alerts, supplies, and queue load for a printer.
class PrinterLiveHealth {
  const PrinterLiveHealth({
    required this.isOnline,
    required this.statusLabel,
    this.activeJobs = 0,
    this.hasPaperJam = false,
    this.isPaperOut = false,
    this.isDoorOpen = false,
    this.isTonerLow = false,
    this.isNoToner = false,
    this.supplies = const [],
    this.faultMessages = const [],
    this.capabilities,
    this.lastChecked,
  });

  final bool isOnline;
  final String statusLabel;
  final int activeJobs;
  final bool hasPaperJam;
  final bool isPaperOut;
  final bool isDoorOpen;
  final bool isTonerLow;
  final bool isNoToner;
  final List<SupplyLevel> supplies;
  final List<String> faultMessages;
  final PrinterCapabilities? capabilities;
  final DateTime? lastChecked;

  bool get hasCriticalFault => hasPaperJam || isPaperOut || isDoorOpen || isNoToner;
  bool get hasWarning => hasCriticalFault || isTonerLow || faultMessages.isNotEmpty;

  String? get primaryAlertMessage {
    if (hasPaperJam) return 'Paper jam detected — clear the paper path';
    if (isPaperOut) return 'Paper tray is empty — load paper';
    if (isDoorOpen) return 'Printer cover is open — close cover';
    if (isNoToner) return 'Toner or ink is empty — replace cartridge';
    if (isTonerLow) return 'Toner or ink is running low';
    return faultMessages.firstOrNull;
  }
}

/// Named print configuration preset saved by the user for one-tap reuse.
class SmartPrintPreset {
  const SmartPrintPreset({
    required this.id,
    required this.name,
    required this.optionsJson,
    this.recommendedForExtension,
  });

  final String id;
  final String name;
  final Map<String, dynamic> optionsJson;
  final String? recommendedForExtension;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'options': optionsJson,
        if (recommendedForExtension != null)
          'recommendedForExtension': recommendedForExtension,
      };

  factory SmartPrintPreset.fromJson(Map<String, dynamic> m) =>
      SmartPrintPreset(
        id: m['id'] as String,
        name: m['name'] as String,
        optionsJson:
            (m['options'] as Map?)?.cast<String, dynamic>() ?? const {},
        recommendedForExtension: m['recommendedForExtension'] as String?,
      );

  static String encodeAll(List<SmartPrintPreset> presets) =>
      jsonEncode(presets.map((p) => p.toJson()).toList());

  static List<SmartPrintPreset> decodeAll(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => SmartPrintPreset.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
