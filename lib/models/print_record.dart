import 'dart:convert';
import 'print_job_options.dart';

class PrintRecord {
  const PrintRecord({
    required this.id,
    required this.fileName,
    required this.destination,
    required this.date,
    required this.status,
    this.details = '',
    this.jobUuid,
    this.printerId,
    this.spoolerJobId,
    this.pageCount = 0,
    this.pagesPrinted = 0,
    this.progressPercent,
    this.copies = 1,
    this.options = const PrintJobOptions(),
    this.priority = PrintJobPriority.normal,
    this.scheduledAt,
    this.errorMessage,
    this.confirmedPrinted = false,
    this.outcomeUncertain = false,
    this.retryCount = 0,
    this.maxRetries = 0,
    this.nextRetryAt,
    this.canPause = false,
    this.canResume = false,
    this.canCancel = false,
    this.isOfflineQueued = false,
    this.isIppJob = false,
    this.cachedPdfFileName,
    this.fileSizeBytes = 0,
    this.notificationEmittedStatus,
  });

  final String id;
  final String fileName;
  final String destination;
  final DateTime date;
  final String status;
  final String details;

  /// Unique backend/client identifier for end-to-end job correlation & idempotency.
  final String? jobUuid;
  final String? printerId;
  final int? spoolerJobId;
  final int pageCount;
  final int pagesPrinted;
  final int? progressPercent;
  final int copies;
  final PrintJobOptions options;
  final PrintJobPriority priority;
  final DateTime? scheduledAt;
  final String? errorMessage;
  final bool confirmedPrinted;
  final bool outcomeUncertain;
  final int retryCount;
  final int maxRetries;
  final DateTime? nextRetryAt;
  final bool canPause;
  final bool canResume;
  final bool canCancel;
  final bool isOfflineQueued;
  final bool isIppJob;
  final String? cachedPdfFileName;
  final int fileSizeBytes;
  final String? notificationEmittedStatus;

  String get effectiveJobId => jobUuid ?? id;

  String get _lowerStatus => status.trim().toLowerCase();

  bool get isFailed =>
      _lowerStatus == 'failed' ||
      _lowerStatus.contains('error') ||
      _lowerStatus.contains('paper') ||
      _lowerStatus.contains('aborted');

  bool get isCancelled => _lowerStatus == 'cancelled' || _lowerStatus == 'canceled';

  bool get isPaused => _lowerStatus == 'paused';

  bool get isScheduled => _lowerStatus == 'scheduled';

  bool get isOffline =>
      isOfflineQueued ||
      _lowerStatus == 'waiting offline' ||
      _lowerStatus == 'offline queued';

  bool get isCompleted =>
      _lowerStatus == 'completed' ||
      _lowerStatus == 'printed' ||
      _lowerStatus == 'sent to printer' ||
      _lowerStatus == 'senttoprinter' ||
      _lowerStatus == 'accepted by printer' ||
      _lowerStatus == 'accepted by spooler' ||
      _lowerStatus == 'submitted (unverified)';

  bool get isTerminal =>
      _lowerStatus == 'completed' ||
      _lowerStatus == 'printed' ||
      _lowerStatus == 'sent to printer' ||
      _lowerStatus == 'senttoprinter' ||
      _lowerStatus == 'failed' ||
      _lowerStatus == 'cancelled' ||
      _lowerStatus == 'canceled';

  bool get isActiveQueueItem => !isTerminal && !isFailed && !isCancelled;

  int? get effectiveProgressPercent {
    if (progressPercent != null) return progressPercent!.clamp(0, 100);
    if (pageCount > 0 && pagesPrinted > 0) {
      return ((pagesPrinted * 100) / pageCount).round().clamp(0, 100);
    }
    if (confirmedPrinted || _lowerStatus == 'completed' || _lowerStatus == 'printed') {
      return 100;
    }
    return null;
  }

  String get normalizedStatusLabel {
    if (_lowerStatus == 'waiting offline' || _lowerStatus == 'offline queued') {
      return 'Waiting for Printer';
    }
    if (_lowerStatus == 'spooling' || _lowerStatus == 'processing') {
      return 'Preparing';
    }
    if (_lowerStatus == 'queued' || _lowerStatus == 'accepted by spooler') {
      return 'Waiting in Queue';
    }
    if (_lowerStatus == 'senttoprinter' ||
        _lowerStatus == 'sent to printer' ||
        _lowerStatus == 'accepted by printer' ||
        _lowerStatus == 'submitted (unverified)') {
      return confirmedPrinted ? 'Completed' : 'Sent to Printer';
    }
    return status;
  }

  PrintRecord copyWith({
    String? status,
    String? details,
    String? jobUuid,
    String? printerId,
    int? spoolerJobId,
    bool clearSpoolerJobId = false,
    int? pageCount,
    int? pagesPrinted,
    int? progressPercent,
    bool clearProgressPercent = false,
    int? copies,
    PrintJobOptions? options,
    PrintJobPriority? priority,
    DateTime? scheduledAt,
    bool clearScheduledAt = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? confirmedPrinted,
    bool? outcomeUncertain,
    int? retryCount,
    int? maxRetries,
    DateTime? nextRetryAt,
    bool clearNextRetryAt = false,
    bool? canPause,
    bool? canResume,
    bool? canCancel,
    bool? isOfflineQueued,
    bool? isIppJob,
    String? cachedPdfFileName,
    bool clearCachedPdfFileName = false,
    int? fileSizeBytes,
    String? notificationEmittedStatus,
  }) =>
      PrintRecord(
        id: id,
        fileName: fileName,
        destination: destination,
        date: date,
        status: status ?? this.status,
        details: details ?? this.details,
        jobUuid: jobUuid ?? this.jobUuid,
        printerId: printerId ?? this.printerId,
        spoolerJobId: clearSpoolerJobId ? null : (spoolerJobId ?? this.spoolerJobId),
        pageCount: pageCount ?? this.pageCount,
        pagesPrinted: pagesPrinted ?? this.pagesPrinted,
        progressPercent:
            clearProgressPercent ? null : (progressPercent ?? this.progressPercent),
        copies: copies ?? this.copies,
        options: options ?? this.options,
        priority: priority ?? this.priority,
        scheduledAt: clearScheduledAt ? null : (scheduledAt ?? this.scheduledAt),
        errorMessage:
            clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
        confirmedPrinted: confirmedPrinted ?? this.confirmedPrinted,
        outcomeUncertain: outcomeUncertain ?? this.outcomeUncertain,
        retryCount: retryCount ?? this.retryCount,
        maxRetries: maxRetries ?? this.maxRetries,
        nextRetryAt: clearNextRetryAt ? null : (nextRetryAt ?? this.nextRetryAt),
        canPause: canPause ?? this.canPause,
        canResume: canResume ?? this.canResume,
        canCancel: canCancel ?? this.canCancel,
        isOfflineQueued: isOfflineQueued ?? this.isOfflineQueued,
        isIppJob: isIppJob ?? this.isIppJob,
        cachedPdfFileName: clearCachedPdfFileName
            ? null
            : (cachedPdfFileName ?? this.cachedPdfFileName),
        fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
        notificationEmittedStatus:
            notificationEmittedStatus ?? this.notificationEmittedStatus,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'destination': destination,
        'date': date.toIso8601String(),
        'status': status,
        'details': details,
        if (jobUuid != null) 'jobUuid': jobUuid,
        if (printerId != null) 'printerId': printerId,
        if (spoolerJobId != null) 'spoolerJobId': spoolerJobId,
        if (pageCount > 0) 'pageCount': pageCount,
        if (pagesPrinted > 0) 'pagesPrinted': pagesPrinted,
        if (progressPercent != null) 'progressPercent': progressPercent,
        if (copies != 1) 'copies': copies,
        'options': options.toJson(),
        'priority': priority.apiValue,
        if (scheduledAt != null) 'scheduledAt': scheduledAt!.toUtc().toIso8601String(),
        if (errorMessage != null) 'errorMessage': errorMessage,
        if (confirmedPrinted) 'confirmedPrinted': true,
        if (outcomeUncertain) 'outcomeUncertain': true,
        if (retryCount > 0) 'retryCount': retryCount,
        if (maxRetries > 0) 'maxRetries': maxRetries,
        if (nextRetryAt != null) 'nextRetryAt': nextRetryAt!.toUtc().toIso8601String(),
        if (canPause) 'canPause': true,
        if (canResume) 'canResume': true,
        if (canCancel) 'canCancel': true,
        if (isOfflineQueued) 'isOfflineQueued': true,
        if (isIppJob) 'isIppJob': true,
        if (cachedPdfFileName != null) 'cachedPdfFileName': cachedPdfFileName,
        if (fileSizeBytes > 0) 'fileSizeBytes': fileSizeBytes,
        if (notificationEmittedStatus != null)
          'notificationEmittedStatus': notificationEmittedStatus,
      };

  factory PrintRecord.fromJson(Map<String, dynamic> m) {
    final opts = PrintJobOptions.fromJson(m['options'] as Map<String, dynamic>?);
    final prio = m['priority'] is String
        ? PrintJobPriority.fromString(m['priority'] as String?)
        : opts.priority;
    return PrintRecord(
      id: m['id'] as String,
      fileName: m['fileName'] as String,
      destination: m['destination'] as String,
      date: DateTime.parse(m['date'] as String),
      status: m['status'] as String,
      details: m['details'] as String? ?? '',
      jobUuid: m['jobUuid'] as String?,
      printerId: m['printerId'] as String?,
      spoolerJobId: (m['spoolerJobId'] as num?)?.toInt(),
      pageCount: (m['pageCount'] as num?)?.toInt() ?? 0,
      pagesPrinted: (m['pagesPrinted'] as num?)?.toInt() ?? 0,
      progressPercent: (m['progressPercent'] as num?)?.toInt(),
      copies: (m['copies'] as num?)?.toInt() ?? opts.copies,
      options: opts,
      priority: prio,
      scheduledAt: m['scheduledAt'] is String
          ? DateTime.tryParse(m['scheduledAt'] as String)?.toLocal()
          : opts.scheduledAt,
      errorMessage: m['errorMessage'] as String?,
      confirmedPrinted: m['confirmedPrinted'] == true,
      outcomeUncertain: m['outcomeUncertain'] == true,
      retryCount: (m['retryCount'] as num?)?.toInt() ?? 0,
      maxRetries: (m['maxRetries'] as num?)?.toInt() ?? 0,
      nextRetryAt: m['nextRetryAt'] is String
          ? DateTime.tryParse(m['nextRetryAt'] as String)?.toLocal()
          : null,
      canPause: m['canPause'] == true,
      canResume: m['canResume'] == true,
      canCancel: m['canCancel'] == true,
      isOfflineQueued: m['isOfflineQueued'] == true,
      isIppJob: m['isIppJob'] == true,
      cachedPdfFileName: m['cachedPdfFileName'] as String?,
      fileSizeBytes: (m['fileSizeBytes'] as num?)?.toInt() ?? 0,
      notificationEmittedStatus: m['notificationEmittedStatus'] as String?,
    );
  }

  static List<PrintRecord> decodeAll(String? raw) {
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((item) => PrintRecord.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String encodeAll(List<PrintRecord> records) =>
      jsonEncode(records.map((e) => e.toJson()).toList());
}
