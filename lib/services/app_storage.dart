import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:math';
import '../models/print_host.dart';
import '../models/print_record.dart';
import '../models/printer_device.dart';

class AppStorage {
  AppStorage({bool inMemory = false, SharedPreferencesAsync? prefs})
      : _inMemory = inMemory,
        _prefs = inMemory ? null : (prefs ?? SharedPreferencesAsync());

  static const _printersKey = 'printers.v1';
  static const _historyKey = 'history.v1';
  static const _defaultPrinterKey = 'defaultPrinter.v1';
  static const _darkModeKey = 'darkMode.v1';
  static const _hostsKey = 'hosts.v2';

  final bool _inMemory;
  bool get isInMemory => _inMemory;
  final Map<String, dynamic> _memoryStore = {};
  final SharedPreferencesAsync? _prefs;
  final FlutterSecureStorage _secure = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: true,
    ),
  );

  // In-memory vault fallback for test runners / environments without platform channels
  final Map<String, String> _fallbackVault = {};

  Future<List<PrinterDevice>> getPrinters() async {
    final printers = _inMemory
        ? PrinterDevice.decodeAll(_memoryStore[_printersKey] as String?)
        : PrinterDevice.decodeAll(await _prefs!.getString(_printersKey));
    final enriched = <PrinterDevice>[];
    for (final printer in printers) {
      final token = await getPrinterAuthToken(printer.id);
      enriched.add(printer.copyWith(authToken: token));
    }
    return enriched;
  }

  Future<void> savePrinters(List<PrinterDevice> printers) async {
    final encoded = PrinterDevice.encodeAll(printers);
    if (_inMemory) {
      _memoryStore[_printersKey] = encoded;
      return;
    }
    await _prefs!.setString(_printersKey, encoded);
  }

  Future<List<PrintHost>> getHosts() async {
    final raw = _inMemory
        ? _memoryStore[_hostsKey] as String?
        : await _prefs!.getString(_hostsKey);
    final hosts = PrintHost.decodeAll(raw);
    // Enrich hosts with secure auth tokens
    final enriched = <PrintHost>[];
    for (final h in hosts) {
      final token = await getHostAuthToken(h.id);
      enriched.add(h.copyWith(authToken: token ?? ''));
    }
    return enriched;
  }

  Future<void> saveHosts(List<PrintHost> hosts) async {
    final encoded = PrintHost.encodeAll(hosts);
    if (_inMemory) {
      _memoryStore[_hostsKey] = encoded;
      return;
    }
    await _prefs!.setString(_hostsKey, encoded);
  }

  Future<List<PrintRecord>> getHistory() async {
    if (_inMemory) {
      return PrintRecord.decodeAll(_memoryStore[_historyKey] as String?);
    }
    return PrintRecord.decodeAll(await _prefs!.getString(_historyKey));
  }

  Future<void> saveHistory(List<PrintRecord> records) async {
    final encoded = PrintRecord.encodeAll(records.take(100).toList());
    if (_inMemory) {
      _memoryStore[_historyKey] = encoded;
      return;
    }
    await _prefs!.setString(_historyKey, encoded);
  }

  Future<void> clearHistory() async {
    if (_inMemory) {
      _memoryStore.remove(_historyKey);
      return;
    }
    await _prefs!.remove(_historyKey);
  }

  Future<String?> getDefaultPrinterId() async {
    if (_inMemory) {
      return _memoryStore[_defaultPrinterKey] as String?;
    }
    return _prefs!.getString(_defaultPrinterKey);
  }

  Future<void> setDefaultPrinterId(String? id) async {
    if (_inMemory) {
      if (id == null) {
        _memoryStore.remove(_defaultPrinterKey);
      } else {
        _memoryStore[_defaultPrinterKey] = id;
      }
      return;
    }
    if (id == null) {
      await _prefs!.remove(_defaultPrinterKey);
    } else {
      await _prefs!.setString(_defaultPrinterKey, id);
    }
  }

  Future<bool> getDarkMode() async {
    if (_inMemory) {
      return (_memoryStore[_darkModeKey] as bool?) ?? false;
    }
    return await _prefs!.getBool(_darkModeKey) ?? false;
  }

  Future<void> setDarkMode(bool value) async {
    if (_inMemory) {
      _memoryStore[_darkModeKey] = value;
      return;
    }
    await _prefs!.setBool(_darkModeKey, value);
  }

  // --- Secure Credential Storage ---

  Future<void> savePrinterPassword(String printerId, String password) async {
    _fallbackVault['pwd_$printerId'] = password;
    if (_inMemory) return;
    try {
      await _secure.write(key: 'pwd_$printerId', value: password);
    } catch (_) {
      // In tests or environments without native secure storage plugin, fallback vault is used.
    }
  }

  Future<String?> getPrinterPassword(String printerId) async {
    if (_inMemory) return _fallbackVault['pwd_$printerId'];
    try {
      final value = await _secure.read(key: 'pwd_$printerId');
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {}
    return _fallbackVault['pwd_$printerId'];
  }

  Future<void> deletePrinterPassword(String printerId) async {
    _fallbackVault.remove('pwd_$printerId');
    if (_inMemory) return;
    try {
      await _secure.delete(key: 'pwd_$printerId');
    } catch (_) {}
  }

  Future<void> savePrinterAuthToken(String printerId, String token) async {
    _fallbackVault['printer_token_$printerId'] = token;
    if (_inMemory) return;
    try {
      await _secure.write(key: 'printer_token_$printerId', value: token);
    } catch (_) {}
  }

  Future<String?> getPrinterAuthToken(String printerId) async {
    if (_inMemory) return _fallbackVault['printer_token_$printerId'];
    try {
      final value = await _secure.read(key: 'printer_token_$printerId');
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {}
    return _fallbackVault['printer_token_$printerId'];
  }

  Future<void> deletePrinterAuthToken(String printerId) async {
    _fallbackVault.remove('printer_token_$printerId');
    if (_inMemory) return;
    try {
      await _secure.delete(key: 'printer_token_$printerId');
    } catch (_) {}
  }

  // --- Host Authentication Tokens ---

  Future<void> saveHostAuthToken(String hostId, String token) async {
    _fallbackVault['host_token_$hostId'] = token;
    if (_inMemory) return;
    try {
      await _secure.write(key: 'host_token_$hostId', value: token);
    } catch (_) {}
  }

  Future<String?> getHostAuthToken(String hostId) async {
    if (_inMemory) return _fallbackVault['host_token_$hostId'];
    try {
      final value = await _secure.read(key: 'host_token_$hostId');
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {}
    return _fallbackVault['host_token_$hostId'];
  }

  Future<void> deleteHostAuthToken(String hostId) async {
    _fallbackVault.remove('host_token_$hostId');
    if (_inMemory) return;
    try {
      await _secure.delete(key: 'host_token_$hostId');
    } catch (_) {}
  }

  Future<String> getOrCreateInstallationId() async {
    const key = 'installation_device_id';
    String? existing = _fallbackVault[key];
    if (!_inMemory) {
      try {
        existing = await _secure.read(key: key);
      } catch (_) {}
    }
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final bytes = List<int>.generate(18, (_) => random.nextInt(256));
    final created = 'android-${base64Url.encode(bytes).replaceAll('=', '')}';
    _fallbackVault[key] = created;
    if (!_inMemory) {
      try {
        await _secure.write(key: key, value: created);
      } catch (_) {}
    }
    return created;
  }
}
