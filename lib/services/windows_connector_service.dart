import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/print_host.dart';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import '../models/printer_health.dart';
import 'network_status_service.dart';

class FileAccessSecurityException extends HttpException {
  FileAccessSecurityException(
    super.message, {
    required this.statusCode,
    this.code = 'FORBIDDEN',
  });

  final int statusCode;
  final String code;
}

class FilePairRedeemResult {
  const FilePairRedeemResult({
    required this.success,
    this.error,
    this.code,
    this.deviceId,
    this.authToken,
    this.permissionLevel = 'PrintOnly',
    this.fileSharingEnabled = false,
    this.fileSessionToken,
    this.fileSessionExpiresAtUtc,
    this.fileAccessExpiresAtUtc,
    this.sessionTimeoutMinutes = 15,
    this.hasFilePinConfigured = false,
    this.authorizedShares = const [],
    this.message,
  });

  final bool success;
  final String? error;
  final String? code;
  final String? deviceId;
  final String? authToken;
  final String permissionLevel;
  final bool fileSharingEnabled;
  final String? fileSessionToken;
  final DateTime? fileSessionExpiresAtUtc;
  final DateTime? fileAccessExpiresAtUtc;
  final int sessionTimeoutMinutes;
  final bool hasFilePinConfigured;
  final List<AgentShareFolder> authorizedShares;
  final String? message;

  factory FilePairRedeemResult.fromJson(Map<String, dynamic> json) {
    final sharesRaw = (json['authorizedShares'] as List?) ?? const [];
    return FilePairRedeemResult(
      success: json['success'] == true,
      error: json['error'] as String?,
      code: json['code'] as String?,
      deviceId: json['deviceId'] as String?,
      authToken: json['authToken'] as String?,
      permissionLevel: json['permissionLevel'] as String? ?? 'PrintOnly',
      fileSharingEnabled: json['fileSharingEnabled'] == true,
      fileSessionToken: json['fileSessionToken'] as String?,
      fileSessionExpiresAtUtc: json['fileSessionExpiresAtUtc'] != null
          ? DateTime.tryParse(json['fileSessionExpiresAtUtc'].toString())
          : null,
      fileAccessExpiresAtUtc: json['fileAccessExpiresAtUtc'] != null
          ? DateTime.tryParse(json['fileAccessExpiresAtUtc'].toString())
          : null,
      sessionTimeoutMinutes:
          (json['sessionTimeoutMinutes'] as num?)?.toInt() ?? 15,
      hasFilePinConfigured: json['hasFilePinConfigured'] == true,
      authorizedShares: sharesRaw
          .whereType<Map<String, dynamic>>()
          .map(AgentShareFolder.fromJson)
          .toList(),
      message: json['message'] as String?,
    );
  }
}

class FileSessionUnlockResult {
  const FileSessionUnlockResult({
    required this.success,
    this.error,
    this.fileSessionToken,
    this.fileSessionExpiresAtUtc,
    this.permissionLevel = 'PrintOnly',
    this.fileSharingEnabled = false,
    this.fileAccessExpiresAtUtc,
    this.sessionTimeoutMinutes = 15,
  });

  final bool success;
  final String? error;
  final String? fileSessionToken;
  final DateTime? fileSessionExpiresAtUtc;
  final String permissionLevel;
  final bool fileSharingEnabled;
  final DateTime? fileAccessExpiresAtUtc;
  final int sessionTimeoutMinutes;

  factory FileSessionUnlockResult.fromJson(Map<String, dynamic> json) =>
      FileSessionUnlockResult(
        success: json['success'] == true,
        error: json['error'] as String?,
        fileSessionToken: json['fileSessionToken'] as String?,
        fileSessionExpiresAtUtc: json['fileSessionExpiresAtUtc'] != null
            ? DateTime.tryParse(json['fileSessionExpiresAtUtc'].toString())
            : null,
        permissionLevel: json['permissionLevel'] as String? ?? 'PrintOnly',
        fileSharingEnabled: json['fileSharingEnabled'] == true,
        fileAccessExpiresAtUtc: json['fileAccessExpiresAtUtc'] != null
            ? DateTime.tryParse(json['fileAccessExpiresAtUtc'].toString())
            : null,
        sessionTimeoutMinutes:
            (json['sessionTimeoutMinutes'] as num?)?.toInt() ?? 15,
      );
}

class AgentShareFolder {
  const AgentShareFolder({
    this.id = '',
    required this.name,
    required this.description,
    required this.path,
    this.accessMode = 'ReadOnly',
    this.canWrite = false,
  });

  final String id;
  final String name;
  final String description;
  final String path;
  final String accessMode;
  final bool canWrite;

  factory AgentShareFolder.fromJson(Map<String, dynamic> json) {
    final mode = json['accessMode']?.toString() ?? 'ReadOnly';
    return AgentShareFolder(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      path: json['path'] as String? ?? '',
      accessMode: mode,
      canWrite: json['canWrite'] == true ||
          mode.toLowerCase() == 'readwrite',
    );
  }
}

class AgentFileItem {
  const AgentFileItem({
    required this.name,
    required this.relativePath,
    required this.isDirectory,
    this.sizeBytes = 0,
    this.lastModifiedUtc,
    this.extension = '',
  });

  final String name;
  final String relativePath;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime? lastModifiedUtc;
  final String extension;

  factory AgentFileItem.fromJson(Map<String, dynamic> json) => AgentFileItem(
        name: json['name'] as String? ?? '',
        relativePath: json['relativePath'] as String? ?? '',
        isDirectory: json['isDirectory'] == true,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        lastModifiedUtc: json['lastModifiedUtc'] != null
            ? DateTime.tryParse(json['lastModifiedUtc'].toString())
            : null,
        extension: json['extension'] as String? ?? '',
      );
}

class WindowsPrinterInfo {
  const WindowsPrinterInfo({
    required this.name,
    this.shareName,
    required this.status,
    this.isDefault = false,
    this.driverName,
    this.activeJobs = 0,
    this.supportsColor,
    this.supportsDuplex,
    this.supportedPaperSizes = const [],
    this.hasPaperJam = false,
    this.isPaperOut = false,
    this.isDoorOpen = false,
    this.isTonerLow = false,
    this.isNoToner = false,
    this.inkTonerStatus,
    this.faultReasons = const [],
  });

  final String name;
  final String? shareName;
  final String status;
  final bool isDefault;
  final String? driverName;
  final int activeJobs;
  final bool? supportsColor;
  final bool? supportsDuplex;
  final List<String> supportedPaperSizes;
  final bool hasPaperJam;
  final bool isPaperOut;
  final bool isDoorOpen;
  final bool isTonerLow;
  final bool isNoToner;
  final String? inkTonerStatus;
  final List<String> faultReasons;

  PrinterCapabilities toCapabilities() => PrinterCapabilities(
        supportsColor: supportsColor,
        supportsDuplex: supportsDuplex,
        supportedPaperSizes: supportedPaperSizes,
        acceptsPdf: true,
        canPauseJob: true,
        canResumeJob: true,
        canCancelJob: true,
        detectedAt: DateTime.now(),
      );

  factory WindowsPrinterInfo.fromJson(Map<String, dynamic> json) =>
      WindowsPrinterInfo(
        name: json['name'] as String? ?? 'Unknown',
        shareName: json['shareName'] as String?,
        status: json['status'] as String? ?? 'Ready',
        isDefault: json['isDefault'] as bool? ?? false,
        driverName: json['driverName'] as String?,
        activeJobs: (json['activeJobs'] as num?)?.toInt() ?? 0,
        supportsColor: json['supportsColor'] as bool?,
        supportsDuplex: json['supportsDuplex'] as bool?,
        supportedPaperSizes: (json['supportedPaperSizes'] as List?)
                ?.whereType<String>()
                .toList() ??
            const [],
        hasPaperJam: json['hasPaperJam'] == true,
        isPaperOut: json['isPaperOut'] == true,
        isDoorOpen: json['isDoorOpen'] == true,
        isTonerLow: json['isTonerLow'] == true,
        isNoToner: json['isNoToner'] == true,
        inkTonerStatus: json['inkTonerStatus'] as String?,
        faultReasons: (json['faultReasons'] as List?)
                ?.whereType<String>()
                .toList() ??
            const [],
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'shareName': shareName,
        'status': status,
        'isDefault': isDefault,
        'driverName': driverName,
        if (activeJobs > 0) 'activeJobs': activeJobs,
        if (supportsColor != null) 'supportsColor': supportsColor,
        if (supportsDuplex != null) 'supportsDuplex': supportsDuplex,
        if (supportedPaperSizes.isNotEmpty)
          'supportedPaperSizes': supportedPaperSizes,
        if (hasPaperJam) 'hasPaperJam': true,
        if (isPaperOut) 'isPaperOut': true,
        if (isDoorOpen) 'isDoorOpen': true,
        if (isTonerLow) 'isTonerLow': true,
        if (isNoToner) 'isNoToner': true,
        if (inkTonerStatus != null) 'inkTonerStatus': inkTonerStatus,
        if (faultReasons.isNotEmpty) 'faultReasons': faultReasons,
      };
}

class ConnectorJobStatus {
  const ConnectorJobStatus({
    required this.jobId,
    required this.printer,
    required this.status,
    this.jobUuid,
    this.priority = 'Normal',
    this.documentName = '',
    this.inSpooler = false,
    this.isTerminal = false,
    this.hasError = false,
    this.confirmedPrinted = false,
    this.outcomeUncertain = false,
    this.pagesPrinted = 0,
    this.totalPages = 0,
    this.progressPercent,
    this.retryCount = 0,
    this.maxRetries = 0,
    this.scheduledAt,
    this.nextRetryAt,
    this.canPause = false,
    this.canResume = false,
    this.canCancel = false,
    this.message = '',
    this.error,
  });

  final int jobId;
  final String? jobUuid;
  final String printer;
  final String status;
  final String priority;
  final String documentName;
  final bool inSpooler;
  final bool isTerminal;
  final bool hasError;
  final bool confirmedPrinted;
  final bool outcomeUncertain;
  final int pagesPrinted;
  final int totalPages;
  final int? progressPercent;
  final int retryCount;
  final int maxRetries;
  final DateTime? scheduledAt;
  final DateTime? nextRetryAt;
  final bool canPause;
  final bool canResume;
  final bool canCancel;
  final String message;
  final String? error;

  factory ConnectorJobStatus.fromJson(Map<String, dynamic> map) {
    return ConnectorJobStatus(
      jobId: (map['jobId'] as num?)?.toInt() ?? 0,
      jobUuid: map['jobUuid'] as String?,
      printer: (map['printer'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'Unknown',
      priority: (map['priority'] as String?) ?? 'Normal',
      documentName: (map['documentName'] as String?) ?? '',
      inSpooler: map['inSpooler'] == true,
      isTerminal: map['isTerminal'] == true,
      hasError: map['hasError'] == true,
      confirmedPrinted: map['confirmedPrinted'] == true,
      outcomeUncertain: map['outcomeUncertain'] == true,
      pagesPrinted: (map['pagesPrinted'] as num?)?.toInt() ?? 0,
      totalPages: (map['totalPages'] as num?)?.toInt() ?? 0,
      progressPercent: (map['progressPercent'] as num?)?.toInt(),
      retryCount: (map['retryCount'] as num?)?.toInt() ?? 0,
      maxRetries: (map['maxRetries'] as num?)?.toInt() ?? 0,
      scheduledAt: map['scheduledAt'] is String
          ? DateTime.tryParse(map['scheduledAt'] as String)?.toLocal()
          : null,
      nextRetryAt: map['nextRetryAt'] is String
          ? DateTime.tryParse(map['nextRetryAt'] as String)?.toLocal()
          : null,
      canPause: map['canPause'] == true,
      canResume: map['canResume'] == true,
      canCancel: map['canCancel'] == true,
      message: (map['message'] as String?) ?? '',
      error: map['error'] as String?,
    );
  }
}

class ConnectorJobControlResult {
  const ConnectorJobControlResult({
    required this.success,
    this.jobUuid,
    this.jobId,
    this.status = '',
    this.canPause = false,
    this.canResume = false,
    this.canCancel = false,
    this.message = '',
    this.error,
  });

  final bool success;
  final String? jobUuid;
  final int? jobId;
  final String status;
  final bool canPause;
  final bool canResume;
  final bool canCancel;
  final String message;
  final String? error;

  factory ConnectorJobControlResult.fromJson(Map<String, dynamic> map) =>
      ConnectorJobControlResult(
        success: map['success'] == true,
        jobUuid: map['jobUuid'] as String?,
        jobId: (map['jobId'] as num?)?.toInt(),
        status: (map['status'] as String?) ?? '',
        canPause: map['canPause'] == true,
        canResume: map['canResume'] == true,
        canCancel: map['canCancel'] == true,
        message: (map['message'] as String?) ?? '',
        error: map['error'] as String?,
      );
}

class ConnectorStatusResult {
  const ConnectorStatusResult({
    required this.isOnline,
    required this.message,
    this.printerStatus = 'Unknown',
    this.hostname,
    this.version,
    this.osInfo,
    this.latencyMs,
    this.isUnauthorized = false,
    this.isBlocked = false,
    this.printers = const [],
    this.activeJobs = 0,
    this.liveHealth,
    this.deviceId,
    this.permissionLevel = 'PrintOnly',
    this.fileSharingEnabled = false,
    this.fileAccessExpiresAtUtc,
    this.fileSessionActive = false,
    this.sessionTimeoutMinutes = 15,
    this.officeConversionAvailable = false,
  });

  final bool isOnline;
  final String message;
  final String printerStatus;
  final String? hostname;
  final String? version;
  final String? osInfo;
  final int? latencyMs;
  final bool isUnauthorized;
  final bool isBlocked;
  final List<WindowsPrinterInfo> printers;
  final int activeJobs;
  final PrinterLiveHealth? liveHealth;
  final String? deviceId;
  final String permissionLevel;
  final bool fileSharingEnabled;
  final DateTime? fileAccessExpiresAtUtc;
  final bool fileSessionActive;
  final int sessionTimeoutMinutes;
  final bool officeConversionAvailable;
}

class WindowsConnectorService {
  const WindowsConnectorService();

  static const _networkStatus = NetworkStatusService();

  static String normalizeCertificateFingerprint(String value) =>
      value.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();

  static bool certificateMatchesFingerprint(
    List<int> certificateDer,
    String expectedFingerprint,
  ) {
    final expected = normalizeCertificateFingerprint(expectedFingerprint);
    if (expected.length != 64) return false;
    final actual = sha256.convert(certificateDer).toString().toUpperCase();
    return actual == expected;
  }

  HttpClient _createClient({
    required Duration connectionTimeout,
    bool secure = false,
    String certificateSha256 = '',
  }) {
    if (secure && normalizeCertificateFingerprint(certificateSha256).length != 64) {
      throw const FormatException(
        'Secure connector requires the 64-character SHA-256 certificate fingerprint shown by Windows setup.',
      );
    }
    final client = HttpClient()..connectionTimeout = connectionTimeout;
    if (secure) {
      client.badCertificateCallback = (certificate, host, port) =>
          certificateMatchesFingerprint(certificate.der, certificateSha256);
    }
    return client;
  }

  Future<String> pairDevice(
    String host,
    int port, {
    required String pairingCode,
    required String deviceId,
    required String deviceName,
    required String certificateSha256,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (pairingCode.trim().isEmpty) {
      throw const FormatException('Enter the one-time pairing code shown by the Windows connector.');
    }
    final client = _createClient(
      connectionTimeout: timeout,
      secure: true,
      certificateSha256: certificateSha256,
    );
    try {
      final uri = Uri(scheme: 'https', host: host, port: port, path: '/pair');
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers
        ..set('Accept', 'application/json')
        ..set('Content-Length', '0')
        ..set('X-Pairing-Code', pairingCode.trim())
        ..set('X-Device-Id', deviceId)
        ..set('X-Device-Name', deviceName);
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join();

      Map<String, dynamic> decoded = const {};
      try {
        final raw = jsonDecode(body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}

      if (response.statusCode == 401) {
        final err = decoded['error'] as String?;
        throw HttpException(
          (err != null && err.isNotEmpty)
              ? err
              : 'Pairing code is invalid or expired. Generate a new code on Windows.',
        );
      }
      if (response.statusCode != 200) {
        final err = decoded['error'] as String?;
        throw HttpException(
          'Pairing failed with HTTP ${response.statusCode}: ${err ?? body}',
        );
      }
      final rawToken =
          (decoded['token'] as String?) ?? (decoded['authToken'] as String?) ?? '';
      final token = rawToken.trim();
      if ((!token.startsWith('UPD-') && !token.startsWith('UP-')) ||
          token.length < 32) {
        throw const FormatException('Connector returned an invalid device credential.');
      }
      return token;
    } on HandshakeException catch (error) {
      throw Exception(
        'TLS certificate verification failed. Confirm the SHA-256 fingerprint shown by Windows setup ($error).',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<FilePairRedeemResult> redeemSecureFileQr(
    String host,
    int port, {
    required String qrToken,
    required String deviceId,
    required String deviceName,
    required String certificateSha256,
    String authToken = '',
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (qrToken.trim().isEmpty) {
      throw const FormatException('Missing Secure File Access QR token.');
    }
    final client = _createClient(
      connectionTimeout: timeout,
      secure: true,
      certificateSha256: certificateSha256,
    );
    try {
      final uri =
          Uri(scheme: 'https', host: host, port: port, path: '/files/pair');
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers
        ..set('Accept', 'application/json')
        ..set('Content-Length', '0')
        ..set('X-Secure-Qr-Token', qrToken.trim())
        ..set('X-Device-Id', deviceId)
        ..set('X-Device-Name', deviceName);
      if (authToken.isNotEmpty) {
        request.headers
          ..set('X-Print-Auth-Token', authToken)
          ..set('Authorization', 'Bearer $authToken');
      }
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw HttpException('Invalid host response (HTTP ${response.statusCode}).');
      }
      final result = FilePairRedeemResult.fromJson(decoded);
      if (response.statusCode != 200 || !result.success) {
        throw FileAccessSecurityException(
          result.error ?? 'Secure File Access QR authorization failed.',
          statusCode: response.statusCode,
          code: result.code ?? 'QR_FAILED',
        );
      }
      return result;
    } on HandshakeException catch (error) {
      throw Exception(
        'TLS certificate verification failed. Confirm the SHA-256 fingerprint shown by Windows setup ($error).',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> registerFilePin(
    PrintHost host, {
    required String filePin,
    String? currentPin,
    String? biometricKey,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/pin/setup',
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.headers.set('Content-Type', 'application/json; charset=utf-8');
      if (host.authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', host.authToken);
        req.headers.set('Authorization', 'Bearer ${host.authToken}');
      }
      final effectiveDevId = deviceId ?? host.deviceId;
      if (effectiveDevId != null && effectiveDevId.isNotEmpty) {
        req.headers.set('X-Device-Id', effectiveDevId);
      }
      if (sessionToken != null && sessionToken.isNotEmpty) {
        req.headers.set('X-File-Session-Token', sessionToken);
      }
      final payloadBytes = utf8.encode(jsonEncode({
        'filePin': filePin.trim(),
        if (currentPin != null && currentPin.isNotEmpty)
          'currentPin': currentPin.trim(),
        if (biometricKey != null && biometricKey.isNotEmpty)
          'biometricKey': biometricKey.trim(),
      }));
      req.contentLength = payloadBytes.length;
      req.add(payloadBytes);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (resp.statusCode != 200 ||
          (decoded is Map<String, dynamic> && decoded['success'] != true)) {
        final map = decoded is Map<String, dynamic>
            ? decoded
            : const <String, dynamic>{};
        throw FileAccessSecurityException(
          map['error']?.toString() ??
              _extractErrorMessage(body, resp.statusCode),
          statusCode: resp.statusCode,
          code: map['code']?.toString() ?? 'FILE_PIN_SETUP_FAILED',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<FileSessionUnlockResult> unlockFileSession(
    PrintHost host, {
    String? deviceId,
    String? filePin,
    String? biometricKey,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/session/unlock',
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = 0;
      if (host.authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', host.authToken);
        req.headers.set('Authorization', 'Bearer ${host.authToken}');
      }
      final effectiveDevId = deviceId ?? host.deviceId;
      if (effectiveDevId != null && effectiveDevId.isNotEmpty) {
        req.headers.set('X-Device-Id', effectiveDevId);
      }
      if (filePin != null && filePin.isNotEmpty) {
        req.headers.set('X-File-Pin', filePin.trim());
      }
      if (biometricKey != null && biometricKey.isNotEmpty) {
        req.headers.set('X-File-Bio-Key', biometricKey.trim());
      }
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw HttpException('Unexpected host response (${resp.statusCode}).');
      }
      final res = FileSessionUnlockResult.fromJson(decoded);
      if (resp.statusCode != 200 || !res.success) {
        throw FileAccessSecurityException(
          res.error ?? _extractErrorMessage(body, resp.statusCode),
          statusCode: resp.statusCode,
          code: decoded['code']?.toString() ?? 'FILE_ACCESS_DENIED',
        );
      }
      return res;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> lockFileSession(
    PrintHost host, {
    String? deviceId,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/session/lock',
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.contentLength = 0;
      if (host.authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', host.authToken);
        req.headers.set('Authorization', 'Bearer ${host.authToken}');
      }
      final effectiveDevId = deviceId ?? host.deviceId;
      if (effectiveDevId != null && effectiveDevId.isNotEmpty) {
        req.headers.set('X-Device-Id', effectiveDevId);
      }
      await req.close().timeout(timeout);
    } catch (_) {
      // Best-effort server lock notification; local token is also cleared immediately.
    } finally {
      client.close(force: true);
    }
  }

  Future<ConnectorStatusResult> checkStatus(
    String host,
    int port, {
    String? printerName,
    String? authToken,
    String? deviceId,
    bool? secure,
    String certificateSha256 = '',
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final isSecure = secure ??
        (certificateSha256.isNotEmpty ||
            (host != '127.0.0.1' && host != 'localhost'));
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: isSecure,
      certificateSha256: certificateSha256,
    );
    final sw = Stopwatch()..start();
    try {
      final uri = Uri(
        scheme: isSecure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/health',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', authToken);
        req.headers.set('Authorization', 'Bearer $authToken');
      }
      if (deviceId != null && deviceId.isNotEmpty) {
        req.headers.set('X-Device-Id', deviceId);
      }
      final resp = await req.close().timeout(timeout);
      sw.stop();

      if (resp.statusCode == 401) {
        return ConnectorStatusResult(
          isOnline: false,
          isUnauthorized: true,
          latencyMs: sw.elapsedMilliseconds,
          message:
              'Authentication failed. Please verify the Auth Token configured for this host.',
        );
      }

      if (resp.statusCode == 403) {
        final body = await resp.transform(utf8.decoder).join();
        return ConnectorStatusResult(
          isOnline: false,
          isUnauthorized: true,
          isBlocked: true,
          latencyMs: sw.elapsedMilliseconds,
          message: _extractErrorMessage(body, resp.statusCode),
        );
      }

      if (resp.statusCode != 200) {
        return ConnectorStatusResult(
          isOnline: false,
          latencyMs: sw.elapsedMilliseconds,
          message: 'Windows Connector returned HTTP status ${resp.statusCode}',
        );
      }

      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;

      String printerState = 'Ready';
      int printerActiveJobs = (data['activeJobs'] as num?)?.toInt() ?? 0;
      PrinterLiveHealth? liveHealth;
      if (printerName != null && printerName.isNotEmpty) {
        try {
          final pUri = Uri(
            scheme: isSecure ? 'https' : 'http',
            host: host,
            port: port,
            path: '/status',
            queryParameters: {'printer': printerName},
          );
          final pReq = await client.getUrl(pUri).timeout(timeout);
          if (authToken != null && authToken.isNotEmpty) {
            pReq.headers.set('X-Print-Auth-Token', authToken);
          }
          final pResp = await pReq.close().timeout(timeout);
          if (pResp.statusCode == 200) {
            final pBody = await pResp.transform(utf8.decoder).join();
            final pData = jsonDecode(pBody) as Map<String, dynamic>;
            printerState = (pData['status'] as String?) ??
                (pData['printerStatus'] as String?) ??
                'Ready';
            printerActiveJobs = (pData['activeJobs'] as num?)?.toInt() ?? 0;
            final hasJam = pData['hasPaperJam'] == true ||
                printerState.toLowerCase().contains('paper jam');
            final isOut = pData['isPaperOut'] == true ||
                printerState.toLowerCase().contains('paper out');
            final isDoor = pData['isDoorOpen'] == true ||
                printerState.toLowerCase().contains('door open');
            final isTonerLow = pData['isTonerLow'] == true ||
                printerState.toLowerCase().contains('toner low');
            final isNoToner = pData['isNoToner'] == true ||
                printerState.toLowerCase().contains('no toner');
            final inkStatus = pData['inkTonerStatus'] as String?;
            final faultReasons = (pData['faultReasons'] as List?)
                    ?.whereType<String>()
                    .toList() ??
                const <String>[];
            final supplies = <SupplyLevel>[
              if (isNoToner || isTonerLow || inkStatus != null)
                SupplyLevel(
                  name: 'Black Toner / Ink',
                  type: 'toner',
                  levelPercent: null,
                  stateNote: inkStatus ?? (isNoToner ? 'Empty' : 'Low'),
                ),
            ];
            final caps = PrinterCapabilities(
              supportsColor: pData['supportsColor'] as bool?,
              supportsDuplex: pData['supportsDuplex'] as bool?,
              supportedPaperSizes: (pData['supportedPaperSizes'] as List?)
                      ?.whereType<String>()
                      .toList() ??
                  const [],
              acceptsPdf: true,
              canPauseJob: true,
              canResumeJob: true,
              canCancelJob: true,
              detectedAt: DateTime.now(),
            );
            final pOnline = (pData['isOnline'] as bool? ?? true) &&
                !hasJam &&
                !isOut &&
                !printerState.toLowerCase().contains('offline');
            liveHealth = PrinterLiveHealth(
              isOnline: pOnline,
              statusLabel: printerState,
              activeJobs: printerActiveJobs,
              hasPaperJam: hasJam,
              isPaperOut: isOut,
              isDoorOpen: isDoor,
              isTonerLow: isTonerLow,
              isNoToner: isNoToner,
              supplies: supplies,
              faultMessages: faultReasons,
              capabilities: caps,
              lastChecked: DateTime.now(),
            );
          }
        } catch (_) {}
      }

      return ConnectorStatusResult(
        isOnline: true,
        message:
            'Connected to Windows Print Connector on ${(data['hostname'] as String?) ?? (data['machineName'] as String?) ?? host} (${sw.elapsedMilliseconds}ms)',
        printerStatus: printerState,
        hostname: (data['hostname'] as String?) ?? (data['machineName'] as String?),
        version: data['version'] as String?,
        osInfo: data['os'] as String?,
        latencyMs: sw.elapsedMilliseconds,
        activeJobs: printerActiveJobs,
        liveHealth: liveHealth,
        deviceId: data['deviceId'] as String?,
        permissionLevel: data['permissionLevel'] as String? ?? 'PrintOnly',
        fileSharingEnabled: data['fileSharingEnabled'] == true,
        isBlocked: data['isBlocked'] == true,
        fileAccessExpiresAtUtc: data['fileAccessExpiresAtUtc'] != null
            ? DateTime.tryParse(data['fileAccessExpiresAtUtc'].toString())
            : null,
        fileSessionActive: data['fileSessionActive'] == true,
        sessionTimeoutMinutes:
            (data['sessionTimeoutMinutes'] as num?)?.toInt() ?? 15,
        officeConversionAvailable: data['officeConversionAvailable'] == true,
      );
    } on HandshakeException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message:
            'TLS certificate verification failed: Certificate presented by $host does not match pinned SHA-256 fingerprint ($e).',
      );
    } on FormatException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message: e.message,
      );
    } on SocketException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message:
            'Cannot reach Windows Connector at $host:$port (${e.osError?.message ?? e.message}). '
            'Ensure NitroQ Windows Agent is running, PC Wi-Fi is set to Private (or port $port is allowed in Windows Firewall), and both devices are on the same network.',
      );
    } on TimeoutException {
      return ConnectorStatusResult(
        isOnline: false,
        message: 'Connection to Windows Connector at $host:$port timed out.',
      );
    } catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message: 'Connector check error: $e',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Sends an Office document (`.doc`, `.docx`, `.rtf`, `.xls`, `.xlsx`, `.xlsm`)
  /// to a paired Windows Agent's `/convert` endpoint to obtain an exact
  /// native-layout PDF via headless LibreOffice when installed on that PC.
  ///
  /// Returns `null` cleanly if conversion is unavailable (HTTP 501 / offline /
  /// network failure) so callers can seamlessly fall back to offline rendering.
  Future<Uint8List?> convertDocumentToPdf(
    String host,
    int port, {
    required Uint8List documentBytes,
    required String fileName,
    String? authToken,
    String? deviceId,
    bool? secure,
    String certificateSha256 = '',
    Duration timeout = const Duration(seconds: 28),
  }) async {
    if (documentBytes.isEmpty) return null;
    final isSecure = secure ??
        (certificateSha256.isNotEmpty ||
            (host != '127.0.0.1' && host != 'localhost'));
    HttpClient? client;
    try {
      await _networkStatus.ensureSuitableForLocalConnector();
      client = _createClient(
        connectionTimeout: const Duration(seconds: 8),
        secure: isSecure,
        certificateSha256: certificateSha256,
      );
      final uri = Uri(
        scheme: isSecure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/convert',
        queryParameters: {'filename': fileName},
      );
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 8));
      req.headers.set('Content-Type', 'application/octet-stream');
      req.headers.set('Accept', 'application/pdf');
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', authToken);
        req.headers.set('Authorization', 'Bearer $authToken');
      }
      if (deviceId != null && deviceId.isNotEmpty) {
        req.headers.set('X-Device-Id', deviceId);
      }
      req.contentLength = documentBytes.length;
      req.add(documentBytes);

      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) {
        await resp.drain<void>().catchError((_) {});
        return null;
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp.timeout(timeout)) {
        builder.add(chunk);
      }
      final pdfBytes = builder.takeBytes();
      if (pdfBytes.length < 5 ||
          ascii.decode(pdfBytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
        return null;
      }
      return pdfBytes;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  Future<List<WindowsPrinterInfo>> listPrinters(
    String host,
    int port, {
    String? authToken,
    bool? secure,
    String certificateSha256 = '',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final isSecure = secure ??
        (certificateSha256.isNotEmpty ||
            (host != '127.0.0.1' && host != 'localhost'));
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: isSecure,
      certificateSha256: certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: isSecure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/printers',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', authToken);
        req.headers.set('Authorization', 'Bearer $authToken');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode == 401) {
        throw const HttpException(
            'Unauthorized: Invalid or missing Windows host auth token.');
      }
      if (resp.statusCode != 200) {
        throw HttpException('Connector returned HTTP ${resp.statusCode}');
      }
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      return parsePrintersResponse(data);
    } on HandshakeException catch (e) {
      throw Exception(
        'TLS certificate verification failed for $host:$port. '
        'The host certificate does not match the pinned SHA-256 fingerprint ($e).',
      );
    } on SocketException catch (e) {
      throw Exception(
        'Cannot reach Windows Connector at $host:$port (${e.osError?.message ?? e.message}). '
        'Verify that NitroQ Windows Agent is running and port $port is open in Windows Firewall.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Parses printer list payloads from either C# Agent (`{"printers": [...]}`)
  /// or PowerShell connector (`[...]` or single-object map).
  static List<WindowsPrinterInfo> parsePrintersResponse(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(WindowsPrinterInfo.fromJson)
          .toList();
    }
    if (data is Map<String, dynamic>) {
      final list = data['printers'];
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(WindowsPrinterInfo.fromJson)
            .toList();
      }
      if (data.containsKey('name')) {
        return [WindowsPrinterInfo.fromJson(data)];
      }
    }
    return [];
  }

  /// Inspects a Windows Agent's TLS certificate and `/discover` metadata so the
  /// user can explicitly verify and pin its SHA-256 fingerprint before pairing.
  Future<({String fingerprintSha256, String? machineName, String? os})>
      inspectHostCertificate(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    String? capturedSha256;
    final client = HttpClient()..connectionTimeout = timeout;
    client.badCertificateCallback = (certificate, _, __) {
      final rawHex =
          sha256.convert(certificate.der).toString().toUpperCase();
      final pairs = <String>[];
      for (var i = 0; i < rawHex.length; i += 2) {
        pairs.add(rawHex.substring(i, i + 2));
      }
      capturedSha256 = pairs.join(':');
      return true;
    };

    try {
      final uri = Uri(scheme: 'https', host: host, port: port, path: '/discover');
      final req = await client.getUrl(uri).timeout(timeout);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      String? machineName;
      String? osInfo;
      String? reportedSha;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          machineName = (decoded['machineName'] as String?) ??
              (decoded['hostname'] as String?);
          osInfo = decoded['os'] as String?;
          reportedSha = decoded['certificateSha256'] as String?;
        }
      } catch (_) {}

      final fp = capturedSha256 ?? reportedSha ?? '';
      if (normalizeCertificateFingerprint(fp).length != 64) {
        throw const FormatException(
          'Host did not present a valid SHA-256 TLS certificate.',
        );
      }
      return (fingerprintSha256: fp, machineName: machineName, os: osInfo);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> printPdf(
    PrinterDevice printer,
    Uint8List pdfBytes,
    String jobName, {
    String? authToken,
    PrintJobOptions options = const PrintJobOptions(),
    String? clientJobId,
    int maxRetries = 0,
    int retryIntervalSec = 15,
    int totalPages = 0,
    bool asyncQueue = false,
    Duration timeout = const Duration(seconds: 75),
  }) async {
    if (pdfBytes.isEmpty) throw ArgumentError('PDF data cannot be empty');
    await _networkStatus.ensureSuitableForLocalConnector();

    final targetPrinter =
        printer.shareName.isNotEmpty ? printer.shareName : printer.name;

    final token = authToken ?? printer.authToken ?? '';

    final client = _createClient(
      connectionTimeout: const Duration(seconds: 10),
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    var waitingForConnectorResponse = false;
    try {
      final queryParams = <String, String>{
        'printer': targetPrinter,
        'jobName': jobName,
        'paperSize': options.paperSize.apiValue,
        'orientation': options.landscape ? 'landscape' : 'portrait',
        'fitToPage':
            options.scaleMode == PrintScaleMode.fit ? 'true' : 'false',
        'priority': options.priority.apiValue,
      };
      if (options.copies > 1) {
        queryParams['copies'] = options.copies.toString();
      }
      if (!options.isAllPages && options.normalizedPageRange.isNotEmpty) {
        queryParams['pageRange'] = options.normalizedPageRange;
      }
      if (options.scheduledAt != null) {
        queryParams['scheduledAt'] =
            options.scheduledAt!.toUtc().toIso8601String();
      }
      if (clientJobId != null && clientJobId.isNotEmpty) {
        queryParams['clientJobId'] = clientJobId;
      }
      if (maxRetries > 0) {
        queryParams['maxRetries'] = maxRetries.toString();
        queryParams['retryIntervalSec'] = retryIntervalSec.toString();
      }
      if (totalPages > 0) {
        queryParams['totalPages'] = totalPages.toString();
      }
      if (asyncQueue) {
        queryParams['asyncQueue'] = 'true';
      }

      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/print',
        queryParameters: queryParams,
      );

      final req =
          await client.postUrl(uri).timeout(const Duration(seconds: 10));
      req.headers.set('Content-Type', 'application/pdf');
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      req.contentLength = pdfBytes.length;
      req.add(pdfBytes);

      waitingForConnectorResponse = true;
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();

      if (resp.statusCode == 401) {
        throw const HttpException(
            'Authentication failed: Windows host rejected print token.');
      }

      if (resp.statusCode != 200) {
        String errMsg =
            'Windows Print Connector failed (HTTP ${resp.statusCode})';
        try {
          final errData = jsonDecode(body) as Map<String, dynamic>;
          if (errData.containsKey('error')) errMsg = errData['error'] as String;
        } catch (_) {}
        throw Exception(errMsg);
      }

      final resData = jsonDecode(body) as Map<String, dynamic>;
      if (resData['success'] != true) {
        throw Exception(resData['error'] ??
            resData['message'] ??
            'Print job was rejected by Windows spooler.');
      }
      return resData;
    } on HandshakeException catch (e) {
      throw Exception(
        'TLS handshake failed with Windows Print Connector on ${printer.host}:${printer.connectorPort}. '
        'The host certificate does not match the pinned SHA-256 fingerprint ($e).',
      );
    } on FormatException catch (e) {
      throw Exception('Connector security error: ${e.message}');
    } on SocketException catch (e) {
      throw Exception(
        'Cannot reach Windows Print Connector on ${printer.host}:${printer.connectorPort}. '
        'Verify host IP address, port, and that the connector service is active (${e.message}).',
      );
    } on TimeoutException {
      if (waitingForConnectorResponse) {
        throw Exception(
          'Connector accepted the print request but did not finish processing it within '
          '${timeout.inSeconds} seconds on ${printer.host}:${printer.connectorPort}. '
          'Check the Windows connector window for a PDF renderer or spooler error.',
        );
      }
      throw Exception(
        'Connection to the Windows Print Connector timed out at '
        '${printer.host}:${printer.connectorPort}. Start start_connector.bat, verify the PC address, '
        'and allow TCP port ${printer.connectorPort} through Windows Firewall.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Queries live Windows Print Spooler status for a submitted job ID.
  /// Returns `null` if the host does not implement `/jobs/{jobId}` (e.g. legacy connector)
  /// or cannot be reached cleanly.
  Future<ConnectorJobStatus?> getJobStatus(
    PrinterDevice printer,
    int jobId, {
    String? authToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (jobId <= 0) return null;
    return getJobStatusById(
      printer,
      jobId.toString(),
      authToken: authToken,
      timeout: timeout,
    );
  }

  /// Queries live queue & spooler status for either a UUID or numeric spooler job ID.
  Future<ConnectorJobStatus?> getJobStatusById(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (jobIdentifier.trim().isEmpty) return null;
    final targetPrinter =
        printer.shareName.isNotEmpty ? printer.shareName : printer.name;
    final token = authToken ?? printer.authToken ?? '';
    final client = _createClient(
      connectionTimeout: timeout,
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    try {
      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/jobs/${Uri.encodeComponent(jobIdentifier.trim())}',
        queryParameters: {'printer': targetPrinter},
      );
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic>) return null;
      return ConnectorJobStatus.fromJson(data);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> getHostJobs(
    PrinterDevice printer, {
    String? authToken,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final token = authToken ?? printer.authToken ?? '';
    final client = _createClient(
      connectionTimeout: timeout,
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    try {
      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/jobs',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) return const [];
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (data is Map<String, dynamic> && data['jobs'] is List) {
        return (data['jobs'] as List).whereType<Map<String, dynamic>>().toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<ConnectorJobControlResult> _controlJob(
    PrinterDevice printer,
    String jobIdentifier,
    String action, {
    Map<String, String>? query,
    String? authToken,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final token = authToken ?? printer.authToken ?? '';
    final client = _createClient(
      connectionTimeout: timeout,
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    try {
      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/jobs/${Uri.encodeComponent(jobIdentifier.trim())}/$action',
        queryParameters: query,
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) {
        return ConnectorJobControlResult.fromJson(data);
      }
      return ConnectorJobControlResult(
        success: resp.statusCode == 200,
        jobUuid: jobIdentifier,
        error: resp.statusCode == 200 ? null : 'Host HTTP ${resp.statusCode}',
      );
    } catch (e) {
      return ConnectorJobControlResult(
        success: false,
        jobUuid: jobIdentifier,
        error: e.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<ConnectorJobControlResult> pauseJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) =>
      _controlJob(printer, jobIdentifier, 'pause', authToken: authToken);

  Future<ConnectorJobControlResult> resumeJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) =>
      _controlJob(printer, jobIdentifier, 'resume', authToken: authToken);

  Future<ConnectorJobControlResult> cancelJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) =>
      _controlJob(printer, jobIdentifier, 'cancel', authToken: authToken);

  Future<ConnectorJobControlResult> updateJobPriority(
    PrinterDevice printer,
    String jobIdentifier,
    PrintJobPriority priority, {
    String? authToken,
  }) =>
      _controlJob(
        printer,
        jobIdentifier,
        'priority',
        query: {'priority': priority.apiValue},
        authToken: authToken,
      );

  // ==========================================
  // AUTHORIZED SHARED FOLDER FILE ACCESS
  // ==========================================

  void _attachFileHeaders(
    HttpClientRequest req,
    PrintHost host, {
    String? sessionToken,
    String? deviceId,
  }) {
    if (host.authToken.isNotEmpty) {
      req.headers.set('X-Print-Auth-Token', host.authToken);
      req.headers.set('Authorization', 'Bearer ${host.authToken}');
    }
    final devId = deviceId ?? host.deviceId;
    if (devId != null && devId.isNotEmpty) {
      req.headers.set('X-Device-Id', devId);
    }
    if (sessionToken != null && sessionToken.isNotEmpty) {
      req.headers.set('X-File-Session-Token', sessionToken);
    }
  }

  Never _throwFileHttpError(String body, int statusCode) {
    final msg = _extractErrorMessage(body, statusCode);
    String errCode = 'FORBIDDEN';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['code'] != null) {
        errCode = decoded['code'].toString();
      }
    } catch (_) {}
    if (statusCode == 403 || statusCode == 401) {
      throw FileAccessSecurityException(
        msg,
        statusCode: statusCode,
        code: statusCode == 401 ? 'UNAUTHORIZED' : errCode,
      );
    }
    throw HttpException(msg);
  }

  Future<List<AgentShareFolder>> fetchSharedFolders(
    PrintHost host, {
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/shares',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final raw = (decoded['shares'] as List?) ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AgentShareFolder.fromJson)
          .toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<List<AgentFileItem>> listSharedFiles(
    PrintHost host, {
    required String share,
    String path = '',
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/list',
        queryParameters: {
          'share': share,
          if (path.isNotEmpty) 'path': path,
        },
      );
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final raw = (decoded['entries'] as List?) ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AgentFileItem.fromJson)
          .toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> downloadSharedFile(
    PrintHost host, {
    required String share,
    required String path,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/download',
        queryParameters: {'share': share, 'path': path},
      );
      final req = await client.getUrl(uri).timeout(timeout);
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final bytesBuilder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        bytesBuilder.add(chunk);
      }
      final bytes = bytesBuilder.takeBytes();
      if (resp.statusCode != 200) {
        final msg = utf8.decode(bytes, allowMalformed: true);
        _throwFileHttpError(msg, resp.statusCode);
      }
      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  Future<AgentFileItem> uploadSharedFile(
    PrintHost host, {
    required String share,
    String path = '',
    required String fileName,
    required Uint8List bytes,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/upload',
        queryParameters: {
          'share': share,
          if (path.isNotEmpty) 'path': path,
          'fileName': fileName,
        },
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = bytes.length;
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      req.add(bytes);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      return AgentFileItem.fromJson(jsonDecode(body) as Map<String, dynamic>);
    } finally {
      client.close(force: true);
    }
  }

  Future<AgentFileItem> createSharedFolder(
    PrintHost host, {
    required String share,
    String path = '',
    required String folderName,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/mkdir',
        queryParameters: {
          'share': share,
          if (path.isNotEmpty) 'path': path,
          'name': folderName,
        },
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = 0;
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      return AgentFileItem.fromJson(jsonDecode(body) as Map<String, dynamic>);
    } finally {
      client.close(force: true);
    }
  }

  Future<AgentFileItem> renameSharedEntry(
    PrintHost host, {
    required String share,
    required String path,
    required String newName,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/rename',
        queryParameters: {
          'share': share,
          'path': path,
          'newName': newName,
        },
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = 0;
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      return AgentFileItem.fromJson(jsonDecode(body) as Map<String, dynamic>);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> deleteSharedEntry(
    PrintHost host, {
    required String share,
    required String path,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/delete',
        queryParameters: {
          'share': share,
          'path': path,
        },
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = 0;
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> printSharedFile(
    PrintHost host, {
    required String share,
    required String path,
    required String printerName,
    PrintJobOptions options = const PrintJobOptions(),
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: host.secure,
      certificateSha256: host.certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: host.secure ? 'https' : 'http',
        host: host.host,
        port: host.port,
        path: '/files/print',
        queryParameters: {
          'share': share,
          'path': path,
          'printer': printerName,
          'copies': options.copies.toString(),
          'orientation': options.landscape ? 'landscape' : 'portrait',
          'paperSize': options.paperSize.apiValue,
          'fitToPage':
              options.scaleMode == PrintScaleMode.fit ? 'true' : 'false',
        },
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.contentLength = 0;
      _attachFileHeaders(req, host,
          sessionToken: sessionToken, deviceId: deviceId);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        _throwFileHttpError(body, resp.statusCode);
      }
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  static String _extractErrorMessage(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return 'Host returned HTTP $statusCode';
  }

  /// Parses a UDP discovery datagram from either the JSON `UP_DISCOVER_V1`
  /// responder (`{"service":"UniversalPrintConnector",...}`) or the legacy
  /// pipe-delimited `UPD-V2|<machineName>|<os>|<port>|<certSha256>` beacon.
  static PrintHost? parseDiscoveryDatagram(
    Uint8List bytes,
    String senderAddress,
  ) {
    try {
      final rawText = utf8.decode(bytes).trim();
      if (rawText.isEmpty) return null;

      if (rawText.startsWith('UPD-V2|')) {
        final parts = rawText.split('|');
        if (parts.length < 5) return null;
        final machineName = parts[1].trim();
        final osInfo = parts[2].trim();
        final port = int.tryParse(parts[3].trim()) ?? 9123;
        final fingerprint = parts[4].trim();
        if (normalizeCertificateFingerprint(fingerprint).length != 64) {
          return null;
        }
        return PrintHost(
          id: 'discovered_${senderAddress.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}_$port',
          name: machineName.isNotEmpty ? machineName : senderAddress,
          host: senderAddress,
          port: port,
          siteLabel: 'Discovered on current network',
          secure: true,
          certificateSha256: fingerprint,
          isDiscovered: true,
          status: HostHealthStatus.unauthorized,
          statusMessage: 'Discovered; secure pairing required',
          osInfo: osInfo.isNotEmpty ? osInfo : null,
          lastChecked: DateTime.now(),
        );
      }

      final data = jsonDecode(rawText);
      if (data is! Map<String, dynamic> ||
          data['service'] != 'UniversalPrintConnector') {
        return null;
      }
      final port = (data['port'] as num?)?.toInt() ?? 9123;
      final secure = data['secure'] as bool? ?? true;
      final fingerprint = data['certificateSha256'] as String? ?? '';
      if (secure && normalizeCertificateFingerprint(fingerprint).length != 64) {
        return null;
      }
      final name = (data['hostname'] as String?) ??
          (data['machineName'] as String?) ??
          senderAddress;
      final ipsRaw = (data['ipAddresses'] as List<dynamic>?) ?? const [];
      final alternateIps = ipsRaw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return PrintHost(
        id: 'discovered_${senderAddress.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}_$port',
        name: name.isNotEmpty ? name : senderAddress,
        host: senderAddress,
        port: port,
        siteLabel: 'Discovered on current network',
        secure: secure,
        certificateSha256: fingerprint,
        isDiscovered: true,
        status: HostHealthStatus.unauthorized,
        statusMessage: 'Discovered; secure pairing required',
        version: data['version'] as String?,
        osInfo: data['os'] as String?,
        lastChecked: DateTime.now(),
        alternateHosts: alternateIps,
      );
    } catch (_) {
      return null;
    }
  }

  /// Discovers connectors through bounded multicast/broadcast queries without
  /// enumerating or probing subnet addresses.
  Future<List<PrintHost>> discoverLocalConnectors({
    InternetAddress? discoveryAddress,
    int discoveryPort = 9124,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final target = discoveryAddress ?? InternetAddress('239.255.91.23');
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    )..broadcastEnabled = true;

    RawDatagramSocket? passiveListener;
    if (discoveryAddress == null) {
      try {
        passiveListener = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        )..broadcastEnabled = true;
      } catch (_) {
        // Port 9124 may be bound by a local agent on desktop; active query still works.
      }
    }

    final found = <String, PrintHost>{};
    final done = Completer<void>();

    void handleSocket(RawDatagramSocket sock) {
      Datagram? datagram;
      while ((datagram = sock.receive()) != null) {
        final parsed = parseDiscoveryDatagram(
          datagram!.data,
          datagram.address.address,
        );
        if (parsed != null) {
          final fpNorm = normalizeCertificateFingerprint(parsed.certificateSha256);
          found['${parsed.host}:${parsed.port}:$fpNorm'] = parsed;
        }
      }
    }

    final subscriptions = <StreamSubscription<RawSocketEvent>>[
      socket.listen((event) {
        if (event == RawSocketEvent.read) handleSocket(socket);
      }),
    ];
    if (passiveListener != null) {
      final listenerRef = passiveListener;
      subscriptions.add(
        listenerRef.listen((event) {
          if (event == RawSocketEvent.read) handleSocket(listenerRef);
        }),
      );
    }

    final extraBroadcasts = <InternetAddress>[];
    if (discoveryAddress == null) {
      try {
        final nics = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLoopback: false,
        );
        for (final nic in nics) {
          for (final addr in nic.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4 &&
                !(parts[0] == '169' && parts[1] == '254')) {
              final bcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
              final parsed = InternetAddress.tryParse(bcast);
              if (parsed != null &&
                  !extraBroadcasts.any((e) => e.address == parsed.address)) {
                extraBroadcasts.add(parsed);
              }
            }
          }
        }
      } catch (_) {
        // Ignore network enumeration issues on unsupported platforms.
      }
    }

    void sendDiscoveryPacket() {
      final query = utf8.encode('UP_DISCOVER_V1');
      try {
        socket.send(query, target, discoveryPort);
      } catch (_) {}
      if (discoveryAddress == null) {
        try {
          socket.send(query, InternetAddress('255.255.255.255'), discoveryPort);
        } catch (_) {}
        for (final bcast in extraBroadcasts) {
          try {
            socket.send(query, bcast, discoveryPort);
          } catch (_) {}
        }
      }
    }

    sendDiscoveryPacket();
    Timer? retryTimer;
    if (timeout > const Duration(milliseconds: 900)) {
      retryTimer = Timer(const Duration(milliseconds: 700), () {
        if (!done.isCompleted) sendDiscoveryPacket();
      });
    }
    Timer(timeout, () {
      if (!done.isCompleted) done.complete();
    });
    try {
      await done.future;
      return found.values.toList();
    } finally {
      retryTimer?.cancel();
      for (final sub in subscriptions) {
        await sub.cancel();
      }
      socket.close();
      passiveListener?.close();
    }
  }

  Future<Uint8List> generateTestPage({
    required String printerName,
    required String host,
    required String connectionType,
    String? siteLabel,
  }) async {
    final pdf = pw.Document(compress: true);
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: const pw.BoxDecoration(
                color: PdfColors.indigo900,
                borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'NITROQ v2.0',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'TEST PAGE',
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 24),
            pw.Text(
              'Multi-Host Printer Configuration & Status Verification',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'This test page confirms that your Android mobile device has successfully '
              'communicated with this Windows print host and printer queue.',
              style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 20),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 1),
              children: [
                _tableRow('Printer Name', printerName),
                _tableRow('Host Address', host),
                if (siteLabel != null && siteLabel.isNotEmpty)
                  _tableRow('Network / Site', siteLabel),
                _tableRow('Connection Type', connectionType),
                _tableRow('Timestamp', dateStr),
                _tableRow('Document Format', 'application/pdf (A4 Vector)'),
                _tableRow(
                    'Application', 'NitroQ v2.0 (Flutter / Android)'),
                _tableRow('Spooler Status', 'ACCEPTED & RENDERED'),
              ],
            ),
            pw.SizedBox(height: 24),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Host Driver Architecture & Multi-Queue Management:',
                    style: pw.TextStyle(
                        fontSize: 10, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'For host-based printers such as the HP LaserJet Pro M12a, the NitroQ Connector '
                    'invokes the native Windows driver to rasterize vector pages into printer-specific commands. '
                    'Multiple Windows hosts and multiple queues are supported simultaneously across different subnets and VPNs.',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey800),
                  ),
                ],
              ),
            ),
            pw.Spacer(),
            pw.Divider(color: PdfColors.grey400),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('NitroQ - Multi-Host Network Printing',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey600)),
                pw.Text('Page 1 of 1',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey600)),
              ],
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  static pw.TableRow _tableRow(String label, String value) {
    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.all(7),
          child: pw.Text(label,
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(7),
          child: pw.Text(value, style: const pw.TextStyle(fontSize: 9)),
        ),
      ],
    );
  }
}
