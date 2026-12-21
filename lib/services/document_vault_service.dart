import 'dart:io';
import 'package:flutter/services.dart';

/// Manages app-private cached PDF payloads for the Offline Print Queue and
/// One-Tap Reprinting, enforcing automatic TTL cleanup and size caps.
class DocumentVaultService {
  DocumentVaultService({
    this.inMemory = false,
    Duration retention = const Duration(hours: 24),
    int maxStorageBytes = 100 * 1024 * 1024,
  })  : _retention = retention,
        _maxStorageBytes = maxStorageBytes;

  static const MethodChannel _channel = MethodChannel('universal_print/jobs');

  final bool inMemory;
  final Duration _retention;
  final int _maxStorageBytes;
  final Map<String, Uint8List> _memoryPayloads = {};
  final Map<String, DateTime> _memoryTimestamps = {};
  Directory? _resolvedDir;

  Future<Directory> _ensureDir() async {
    if (_resolvedDir != null) return _resolvedDir!;
    String? path;
    if (Platform.isAndroid) {
      try {
        path = await _channel.invokeMethod<String>('getVaultDir');
      } on MissingPluginException {
        path = null;
      } catch (_) {
        path = null;
      }
    }
    final dir = Directory(
      path ??
          '${Directory.systemTemp.path}${Platform.pathSeparator}universal_print_vault',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDir = dir;
    return dir;
  }

  String _sanitizeName(String raw) {
    final safe = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return safe.endsWith('.pdf') ? safe : '$safe.pdf';
  }

  Future<String> storePdf(String jobUuid, Uint8List bytes) async {
    final fileName = _sanitizeName(jobUuid);
    if (inMemory) {
      _memoryPayloads[fileName] = Uint8List.fromList(bytes);
      _memoryTimestamps[fileName] = DateTime.now();
      return fileName;
    }
    final dir = await _ensureDir();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return fileName;
  }

  Future<Uint8List?> loadPdf(String? fileName) async {
    if (fileName == null || fileName.isEmpty) return null;
    final safe = _sanitizeName(fileName);
    if (inMemory) {
      return _memoryPayloads[safe];
    }
    try {
      final dir = await _ensureDir();
      final file = File('${dir.path}${Platform.pathSeparator}$safe');
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasPdf(String? fileName) async {
    if (fileName == null || fileName.isEmpty) return false;
    final safe = _sanitizeName(fileName);
    if (inMemory) return _memoryPayloads.containsKey(safe);
    try {
      final dir = await _ensureDir();
      return await File('${dir.path}${Platform.pathSeparator}$safe').exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> deletePdf(String? fileName) async {
    if (fileName == null || fileName.isEmpty) return;
    final safe = _sanitizeName(fileName);
    if (inMemory) {
      _memoryPayloads.remove(safe);
      _memoryTimestamps.remove(safe);
      return;
    }
    try {
      final dir = await _ensureDir();
      final file = File('${dir.path}${Platform.pathSeparator}$safe');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Deletes expired non-pinned payloads exceeding retention TTL or storage cap.
  /// Any file listed in [pinnedFileNames] (e.g. Offline Queue / Scheduled) is preserved.
  Future<List<String>> purgeExpired({
    Set<String> pinnedFileNames = const {},
    DateTime? now,
  }) async {
    final cutoff = (now ?? DateTime.now()).subtract(_retention);
    final sanitizedPinned = pinnedFileNames.map(_sanitizeName).toSet();
    final removed = <String>[];

    if (inMemory) {
      final keys = _memoryPayloads.keys.toList();
      for (final key in keys) {
        if (sanitizedPinned.contains(key)) continue;
        final ts = _memoryTimestamps[key] ?? DateTime.fromMillisecondsSinceEpoch(0);
        if (ts.isBefore(cutoff)) {
          _memoryPayloads.remove(key);
          _memoryTimestamps.remove(key);
          removed.add(key);
        }
      }
      return removed;
    }

    try {
      final dir = await _ensureDir();
      if (!await dir.exists()) return removed;
      final entries = <({File file, String name, FileStat stat})>[];
      var totalSize = 0;

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        final stat = await entity.stat();
        if (!sanitizedPinned.contains(name) && stat.modified.isBefore(cutoff)) {
          try {
            await entity.delete();
            removed.add(name);
            continue;
          } catch (_) {}
        }
        totalSize += stat.size;
        entries.add((file: entity, name: name, stat: stat));
      }

      if (totalSize > _maxStorageBytes) {
        entries.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
        for (final entry in entries) {
          if (totalSize <= _maxStorageBytes) break;
          if (sanitizedPinned.contains(entry.name)) continue;
          try {
            await entry.file.delete();
            totalSize -= entry.stat.size;
            removed.add(entry.name);
          } catch (_) {}
        }
      }
    } catch (_) {}

    return removed;
  }

  Future<void> clearAll() async {
    if (inMemory) {
      _memoryPayloads.clear();
      _memoryTimestamps.clear();
      return;
    }
    try {
      final dir = await _ensureDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
