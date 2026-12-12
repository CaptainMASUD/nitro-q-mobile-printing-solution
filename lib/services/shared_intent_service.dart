import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'document_service.dart';

/// Metadata describing an incoming file shared into Universal Print from Android.
class SharedFilePayload {
  const SharedFilePayload({
    required this.name,
    required this.path,
    this.mimeType = '',
    this.error,
  });

  final String name;
  final String path;
  final String mimeType;
  final String? error;
}

/// Bridges Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE` / `ACTION_VIEW` intents
/// into Flutter [SelectedDocument] instances.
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
      if ((error != null && error.isNotEmpty) || path.isNotEmpty) {
        items.add(SharedFilePayload(
          name: name,
          path: path,
          mimeType: mimeType,
          error: error,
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
      'text/csv' || 'text/comma-separated-values' => 'csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document' =>
        'docx',
      _ => null,
    };
    if (extFromMime != null && dotIdx <= 0) {
      return '$name.$extFromMime';
    }
    return name;
  }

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
        final effectiveName = resolveDocumentName(payload);
        final ext = effectiveName.split('.').last.toLowerCase();
        if (!DocumentService.acceptedExtensions.contains(ext)) {
          throw UnsupportedError(
            'Unsupported shared file "${payload.name}". '
            'Universal Print supports PDF, JPG, PNG, TXT, CSV, and DOCX files.',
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
