import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import '../models/print_host.dart';
import 'app_storage.dart';

class PinVerificationResult {
  const PinVerificationResult({
    required this.success,
    this.lockedOut = false,
    this.remainingAttempts,
    this.lockSecondsRemaining,
    this.message,
  });

  final bool success;
  final bool lockedOut;
  final int? remainingAttempts;
  final int? lockSecondsRemaining;
  final String? message;
}

/// Manages mobile secondary security for authorized file access:
/// - Separate File Access PIN (salted iterated SHA-256 hash in secure storage)
/// - Brute-force lockout after failed attempts
/// - Biometric authentication via Android BiometricPrompt
/// - 15-minute (or host-configured) inactivity auto-lock & immediate revocation lock
class FileSecurityService {
  FileSecurityService(this._storage);

  static const _channel = MethodChannel('universal_print/biometrics');
  static const _pinHashKey = 'file_pin_hash_v1';
  static const _pinSaltKey = 'file_pin_salt_v1';
  static const _pinFailuresKey = 'file_pin_failures_v1';
  static const _pinLockUntilKey = 'file_pin_lock_until_v1';
  static const _biometricPrefKey = 'file_biometric_enabled_v1';
  static const _bioKeyStorageKey = 'file_biometric_key_v1';

  static const int maxPinAttempts = 5;
  static const Duration pinLockDuration = Duration(minutes: 5);

  final AppStorage _storage;
  final Map<String, DateTime> _lastActivityByHost = {};

  Future<bool> hasFilePin() async {
    final hash = await _storage.readSecureValue(_pinHashKey);
    final salt = await _storage.readSecureValue(_pinSaltKey);
    return hash != null && hash.isNotEmpty && salt != null && salt.isNotEmpty;
  }

  Future<String?> setFilePin(String pin) async {
    final clean = pin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(clean)) {
      return 'File Access PIN must be 4 to 8 digits.';
    }
    final rnd = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    final salt = base64Url.encode(saltBytes);
    final hash = _stretchHash(clean, salt);
    await _storage.writeSecureValue(_pinSaltKey, salt);
    await _storage.writeSecureValue(_pinHashKey, hash);
    await _storage.deleteSecureValue(_pinFailuresKey);
    await _storage.deleteSecureValue(_pinLockUntilKey);
    return null;
  }

  Future<void> clearFilePin() async {
    await _storage.deleteSecureValue(_pinSaltKey);
    await _storage.deleteSecureValue(_pinHashKey);
    await _storage.deleteSecureValue(_pinFailuresKey);
    await _storage.deleteSecureValue(_pinLockUntilKey);
    await _storage.deleteSecureValue(_bioKeyStorageKey);
  }

  Future<String?> getBiometricUnlockKey() =>
      _storage.readSecureValue(_bioKeyStorageKey);

  Future<String> getOrCreateBiometricUnlockKey() async {
    final existing = await _storage.readSecureValue(_bioKeyStorageKey);
    if (existing != null && existing.length >= 32) {
      return existing;
    }
    final rnd = Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    final generated =
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _storage.writeSecureValue(_bioKeyStorageKey, generated);
    return generated;
  }

  Future<PinVerificationResult> verifyFilePin(String pin) async {
    final now = DateTime.now().toUtc();
    final lockRaw = await _storage.readSecureValue(_pinLockUntilKey);
    if (lockRaw != null && lockRaw.isNotEmpty) {
      final lockUntil = DateTime.tryParse(lockRaw);
      if (lockUntil != null && lockUntil.isAfter(now)) {
        final secs = lockUntil.difference(now).inSeconds.clamp(1, 3600);
        return PinVerificationResult(
          success: false,
          lockedOut: true,
          lockSecondsRemaining: secs,
          message:
              'Too many incorrect File PIN attempts. Try again in ${(secs / 60).ceil()} minute(s).',
        );
      }
      await _storage.deleteSecureValue(_pinLockUntilKey);
      await _storage.deleteSecureValue(_pinFailuresKey);
    }

    final salt = await _storage.readSecureValue(_pinSaltKey);
    final expectedHash = await _storage.readSecureValue(_pinHashKey);
    if (salt == null || expectedHash == null) {
      return const PinVerificationResult(
        success: false,
        message: 'File Access PIN is not configured yet.',
      );
    }

    final actualHash = _stretchHash(pin.trim(), salt);
    if (_constantTimeEquals(actualHash, expectedHash)) {
      await _storage.deleteSecureValue(_pinFailuresKey);
      await _storage.deleteSecureValue(_pinLockUntilKey);
      return const PinVerificationResult(success: true);
    }

    final failuresStr = await _storage.readSecureValue(_pinFailuresKey);
    final failures = (int.tryParse(failuresStr ?? '') ?? 0) + 1;
    if (failures >= maxPinAttempts) {
      final lockUntil = now.add(pinLockDuration);
      await _storage.writeSecureValue(
        _pinLockUntilKey,
        lockUntil.toIso8601String(),
      );
      await _storage.writeSecureValue(_pinFailuresKey, failures.toString());
      return PinVerificationResult(
        success: false,
        lockedOut: true,
        remainingAttempts: 0,
        lockSecondsRemaining: pinLockDuration.inSeconds,
        message:
            'Too many incorrect attempts. File access locked for ${pinLockDuration.inMinutes} minutes.',
      );
    }

    await _storage.writeSecureValue(_pinFailuresKey, failures.toString());
    final remaining = maxPinAttempts - failures;
    return PinVerificationResult(
      success: false,
      remainingAttempts: remaining,
      message: 'Incorrect File Access PIN. $remaining attempt(s) remaining.',
    );
  }

  Future<bool> isBiometricsAvailable() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel
          .invokeMethod<bool>('canAuthenticate')
          .timeout(const Duration(milliseconds: 500), onTimeout: () => false);
      return res == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isBiometricsEnabled() async {
    final val = await _storage.readSecureValue(_biometricPrefKey);
    return val != 'false';
  }

  Future<void> setBiometricsEnabled(bool enabled) async {
    await _storage.writeSecureValue(_biometricPrefKey, enabled ? 'true' : 'false');
  }

  Future<bool> authenticateWithBiometrics({
    String title = 'Unlock NitroQ Files',
    String subtitle = 'Verify identity to browse authorized PC folders',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('authenticate', {
        'title': title,
        'subtitle': subtitle,
      });
      return res == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isHostFileSessionUnlocked(PrintHost host) async {
    if (!host.hasFileAccess) {
      await lockHost(host.id);
      return false;
    }
    final sessionToken = await _storage.getFileSessionToken(host.id);
    if (sessionToken == null || sessionToken.isEmpty) {
      return false;
    }
    final last = _lastActivityByHost[host.id];
    if (last == null) {
      return false;
    }
    final timeout = Duration(minutes: host.sessionTimeoutMinutes.clamp(1, 1440));
    if (DateTime.now().difference(last) > timeout) {
      await lockHost(host.id);
      return false;
    }
    return true;
  }

  Future<void> markUnlocked(String hostId, String sessionToken) async {
    await _storage.saveFileSessionToken(hostId, sessionToken);
    _lastActivityByHost[hostId] = DateTime.now();
  }

  void recordActivity(String hostId) {
    if (_lastActivityByHost.containsKey(hostId)) {
      _lastActivityByHost[hostId] = DateTime.now();
    }
  }

  Future<void> lockHost(String hostId) async {
    _lastActivityByHost.remove(hostId);
    await _storage.deleteFileSessionToken(hostId);
  }

  Future<void> lockAll() async {
    final ids = _lastActivityByHost.keys.toList();
    _lastActivityByHost.clear();
    for (final id in ids) {
      await _storage.deleteFileSessionToken(id);
    }
  }

  static String _stretchHash(String pin, String salt) {
    List<int> digest = utf8.encode('$salt:$pin');
    for (var i = 0; i < 4000; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64Url.encode(digest);
  }

  static bool _constantTimeEquals(String a, String b) {
    final bytesA = utf8.encode(a);
    final bytesB = utf8.encode(b);
    if (bytesA.length != bytesB.length) return false;
    var diff = 0;
    for (var i = 0; i < bytesA.length; i++) {
      diff |= bytesA[i] ^ bytesB[i];
    }
    return diff == 0;
  }
}
