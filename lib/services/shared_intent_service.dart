import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'document_service.dart';

/// Metadata describing an incoming file or system print job shared into Universal Print.
class SharedFilePayload {
  const SharedFilePayload({
    required this.name,
    required this.path,
    this.mimeType = '',
    this.error,
    this.isSystemPrint = false,
    this.targetPrinterId,
    this.copies = 1,
    this.paperSize = 'a4',
    this.landscape = false,
    this.subject,
    this.sourceUrl,
  });

  final String name;
  final String path;
  final String mimeType;
  final String? error;
  final bool isSystemPrint;
  final String? targetPrinterId;
  final int copies;
  final String paperSize;
  final bool landscape;
  final String? subject;
  final String? sourceUrl;
}

/// Bridges Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE` / `ACTION_VIEW` / `PrintService`
/// intents into Flutter [SelectedDocument] instances.
class SharedIntentService {
  const SharedIntentService({
    MethodChannel methodChannel = _defaultMethodChannel,
    EventChannel eventChannel = _defaultEventChannel,
  })  : _methodChannel = methodChannel,
        _eventChannel = eventChannel;

  static const MethodChannel _defaultMethodChannel =
      MethodChannel('universal_print/share');
  static const EventChannel _defaultEventChannel =
      EventChannel('universal_print/share_events');
  static const MethodChannel _systemPrintChannel =
      MethodChannel('universal_print/system_print');

  static Future<void> syncSystemPrinters(
    List<Map<String, dynamic>> printers,
  ) async {
    if (!Platform.isAndroid) return;
    try {
      await _systemPrintChannel.invokeMethod<void>(
        'syncPrinters',
        {'printers': printers},
      );
    } on MissingPluginException {
      // Widget tests or desktop hosts
    } catch (_) {}
  }

  static Future<bool> openSystemPrintSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final opened = await _systemPrintChannel
          .invokeMethod<bool>('openSystemPrintSettings');
      return opened == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static const int maxFileSizeBytes = 35 * 1024 * 1024;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Future<List<SharedFilePayload>> getInitialSharedFiles() async {
    try {
      final raw =
          await _methodChannel.invokeMethod<dynamic>('getInitialSharedFiles');
      return parsePayloads(raw);
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Stream<List<SharedFilePayload>> sharedFilesStream({
    bool allowNonAndroid = false,
  }) {
    if (!allowNonAndroid && !Platform.isAndroid) {
      return const Stream.empty();
    }
    try {
      return _eventChannel
          .receiveBroadcastStream()
          .map(parsePayloads)
          .handleError((_) {});
    } on MissingPluginException {
      return const Stream.empty();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static List<SharedFilePayload> parsePayloads(dynamic raw) {
    if (raw is! List) return const [];
    final items = <SharedFilePayload>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final error = entry['error'] as String?;
      final name = (entry['name'] as String?)?.trim() ?? 'shared_document';
      final path = (entry['path'] as String?)?.trim() ?? '';
      final mimeType = (entry['mimeType'] as String?)?.trim() ?? '';
      final targetPrinter = (entry['targetPrinterId'] as String?)?.trim();
      final subject = (entry['subject'] as String?)?.trim();
      final sourceUrl = (entry['sourceUrl'] as String?)?.trim();
      final copies = ((entry['copies'] as num?)?.toInt() ?? 1).clamp(1, 99);
      final paperSize =
          (entry['paperSize'] as String?)?.trim().toLowerCase() ?? 'a4';
      final landscape = entry['landscape'] == true;
      final isSystemPrint = entry['isSystemPrint'] == true;
      if ((error != null && error.isNotEmpty) || path.isNotEmpty) {
        items.add(SharedFilePayload(
          name: name,
          path: path,
          mimeType: mimeType,
          error: error,
          isSystemPrint: isSystemPrint,
          targetPrinterId:
              (targetPrinter != null && targetPrinter.isNotEmpty)
                  ? targetPrinter
                  : null,
          copies: copies,
          paperSize: paperSize,
          landscape: landscape,
          subject: (subject != null && subject.isNotEmpty) ? subject : null,
          sourceUrl:
              (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : null,
        ));
      }
    }
    return items;
  }

  static String resolveDocumentName(SharedFilePayload payload) {
    final name = payload.name.trim().isEmpty ? 'shared_document' : payload.name.trim();
    final dotIdx = name.lastIndexOf('.');
    if (dotIdx > 0 && dotIdx < name.length - 1) {
      final ext = name.substring(dotIdx + 1).toLowerCase();
      if (ext == 'jpeg') return name;
      if (DocumentService.acceptedExtensions.contains(ext)) {
        return name;
      }
    }

    final mime = payload.mimeType.toLowerCase();
    final extFromMime = switch (mime) {
      'application/pdf' => 'pdf',
      'image/jpeg' => 'jpg',
      'image/png' => 'png',
      'text/plain' => 'txt',
      'text/html' || 'application/xhtml+xml' => 'html',
      'message/rfc822' => 'eml',
      'text/csv' || 'text/comma-separated-values' => 'csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document' =>
        'docx',
      'application/msword' || 'application/vnd.ms-word' => 'doc',
      'application/rtf' || 'text/rtf' => 'rtf',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' =>
        'xlsx',
      'application/vnd.ms-excel.sheet.macroenabled.12' => 'xlsm',
      'application/vnd.ms-excel' ||
      'application/msexcel' ||
      'application/x-msexcel' ||
      'application/x-ms-excel' ||
      'application/x-excel' ||
      'application/x-dos_ms_excel' ||
      'application/xls' ||
      'application/x-xls' =>
        'xls',
      _ => null,
    };
    if (extFromMime != null && dotIdx <= 0) {
      return '$name.$extFromMime';
    }
    return name;
  }

  static bool _isLegacyBinaryXls(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0;

  static bool _isOpenXmlZip(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;

  /// Reads shared staging files into validated [SelectedDocument] objects
  /// and deletes temporary staging files when done.
  static Future<List<SelectedDocument>> loadDocuments(
    List<SharedFilePayload> payloads, {
    bool deleteTempFiles = true,
  }) async {
    final docs = <SelectedDocument>[];
    for (final payload in payloads) {
      if (payload.error != null && payload.error!.isNotEmpty) {
        throw FormatException(payload.error!);
      }
      final file = File(payload.path);
      try {
        if (!await file.exists()) {
          throw FormatException('Shared file "${payload.name}" is no longer available.');
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) {
          throw FormatException('Shared file "${payload.name}" is empty.');
        }
        if (bytes.length > maxFileSizeBytes) {
          throw FormatException('Shared file "${payload.name}" exceeds the 35 MB limit.');
        }
        var effectiveName = resolveDocumentName(payload);
        var ext = effectiveName.split('.').last.toLowerCase();

        // WhatsApp, Chrome Downloads, and Telegram often share files without extensions
        // or with generic MIME types (octet-stream / application/download). Inspect magic bytes safely.
        if (ext == 'xls' && _isOpenXmlZip(bytes)) {
          effectiveName = '${effectiveName}x';
          ext = 'xlsx';
        } else if (!DocumentService.acceptedExtensions.contains(ext)) {
          if (bytes.length >= 5 &&
              bytes[0] == 0x25 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x44 &&
              bytes[3] == 0x46 &&
              bytes[4] == 0x2D) {
            effectiveName = '$effectiveName.pdf';
            ext = 'pdf';
          } else if (bytes.length >= 3 &&
              bytes[0] == 0xFF &&
              bytes[1] == 0xD8 &&
              bytes[2] == 0xFF) {
            effectiveName = '$effectiveName.jpg';
            ext = 'jpg';
          } else if (bytes.length >= 4 &&
              bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4E &&
              bytes[3] == 0x47) {
            effectiveName = '$effectiveName.png';
            ext = 'png';
          } else if (_isOpenXmlZip(bytes)) {
            try {
              final archive = ZipDecoder().decodeBytes(bytes);
              if (archive.findFile('xl/workbook.xml') != null) {
                effectiveName = '$effectiveName.xlsx';
                ext = 'xlsx';
              } else if (archive.findFile('word/document.xml') != null) {
                effectiveName = '$effectiveName.docx';
                ext = 'docx';
              }
            } catch (_) {}
          } else if (ext != 'xls' && _isLegacyBinaryXls(bytes)) {
            final lowerMime = payload.mimeType.toLowerCase();
            if (lowerMime.contains('msword') || lowerMime.contains('word')) {
              effectiveName = '$effectiveName.doc';
              ext = 'doc';
            }
          } else if (bytes.length >= 5) {
            final head = String.fromCharCodes(bytes.take(64)).trimLeft().toLowerCase();
            if (head.startsWith(r'{\rtf')) {
              effectiveName = '$effectiveName.rtf';
              ext = 'rtf';
            } else if (head.startsWith('<html') || head.startsWith('<!doctype')) {
              effectiveName = '$effectiveName.html';
              ext = 'html';
            }
          }
        }

        if (ext == 'xls' || (ext != 'doc' && _isLegacyBinaryXls(bytes))) {
          throw UnsupportedError(
            'Legacy binary Excel (.xls) files cannot be printed directly. '
            'Save or export "${payload.name}" as .xlsx or PDF first.',
          );
        }

        if (!DocumentService.acceptedExtensions.contains(ext)) {
          throw UnsupportedError(
            'Unsupported shared file "${payload.name}". '
            'NitroQ supports PDF, JPG, PNG, TXT, CSV, HTML, EML, DOC, DOCX, RTF, and XLSX files.',
          );
        }
        docs.add(SelectedDocument(name: effectiveName, bytes: bytes));
      } finally {
        if (deleteTempFiles) {
          try {
            if (await file.exists()) {
              await file.delete();
            }
          } catch (_) {}
        }
      }
    }
    return docs;
  }
}
