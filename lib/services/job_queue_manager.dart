import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import '../models/print_job_options.dart';
import '../models/print_record.dart';
import '../models/printer_device.dart';
import '../utils/user_friendly_error.dart';
import 'app_controller.dart';
import 'ipp_service.dart';
import 'smb_service.dart';

class JobControlActionResult {
  const JobControlActionResult({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;
}

class ReprintPayload {
  const ReprintPayload({
    required this.record,
    required this.pdfBytes,
    required this.options,
  });

  final PrintRecord record;
  final Uint8List pdfBytes;
  final PrintJobOptions options;
}

/// Orchestrates persistent print job tracking, live progress polling, offline
/// queuing, priority draining, safe retries, and printer-synchronized controls.
class JobQueueManager {
  JobQueueManager({
    required this.controller,
    required this.smb,
    required this.ipp,
    this.onNotice,
  });

  final AppController controller;
  final SmbService smb;
  final IppService ipp;
  final void Function(String message)? onNotice;

  final Map<String, PrinterCapability> _ippCapabilities = {};
  final Set<String> _inFlightSubmits = {};
  Timer? _pollTimer;
  bool _tickRunning = false;
  bool _disposed = false;

  static String generateJobUuid() {
    final rng = Random.secure();
    String hex(int count) => List<String>.generate(
          count,
          (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    return '${hex(4)}-${hex(2)}-${hex(2)}-${hex(2)}-${hex(6)}';
  }

  /// Determines whether an exception occurred safely BEFORE the printer or
  /// Windows Agent accepted responsibility for rendering physical pages.
  static bool isSafeOfflineQueueError(Object error) {
    if (error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    if (msg.contains('handshake') ||
        msg.contains('certificate') ||
        msg.contains('authentication failed') ||
        msg.contains('unauthorized') ||
        msg.contains('401') ||
        msg.contains('does not advertise application/pdf') ||
        msg.contains('connector accepted the print request')) {
      return false;
    }
    return msg.contains('cannot reach') ||
        msg.contains('connection timed out') ||
        msg.contains('socketexception') ||
        msg.contains('network is unreachable') ||
        msg.contains('no route to host') ||
        msg.contains('connection refused') ||
        msg.contains('connect to your local wi-fi') ||
        msg.contains('mobile data only');
  }

  void ensurePollingActive() {
    if (_disposed || controller.storage.isInMemory) {
      return;
    }
    if (controller.activeJobsCount > 0) {
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 2500),
        (_) => unawaited(tick()),
      );
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<PrintRecord> submitJob({
    required PrinterDevice device,
    required Uint8List pdfBytes,
    required String fileName,
    required PrintJobOptions options,
    PrintJobOptions? wireOptions,
    int pageCount = 0,
  }) async {
    final jobUuid = generateJobUuid();
    final cachedFile = await controller.vault.storePdf(jobUuid, pdfBytes);
    final isScheduled = options.isScheduledInFuture;

    // Scheduled jobs on direct IPP are not supported persistently once app closes
    if (isScheduled && device.isIpp) {
      final failed = PrintRecord(
        id: jobUuid,
        jobUuid: jobUuid,
        printerId: device.id,
        fileName: fileName,
        destination: device.name,
        date: DateTime.now(),
        status: 'Failed',
        details: 'Scheduled printing requires a Windows Host printer.',
        errorMessage: 'Scheduled printing requires a Windows Host printer (direct IPP printers cannot run unattended when closed).',
        pageCount: pageCount,
        copies: options.copies,
        options: options,
        priority: options.priority,
        scheduledAt: options.scheduledAt,
        cachedPdfFileName: cachedFile,
        fileSizeBytes: pdfBytes.length,
        isIppJob: true,
      );
      await controller.upsertRecord(failed);
      await controller.emitNotificationForRecord(failed);
      return failed;
    }

    final initialRecord = PrintRecord(
      id: jobUuid,
      jobUuid: jobUuid,
      printerId: device.id,
      fileName: fileName,
      destination: device.name,
      date: DateTime.now(),
      status: isScheduled ? 'Scheduled' : 'Queued',
      details: 'Submitting "$fileName" (${options.summary})...',
      pageCount: pageCount,
      copies: options.copies,
      options: options,
      priority: options.priority,
      scheduledAt: options.scheduledAt,
      maxRetries: controller.effectiveMaxRetries,
      canPause: true,
      canCancel: true,
      isIppJob: device.isIpp,
      cachedPdfFileName: cachedFile,
      fileSizeBytes: pdfBytes.length,
    );
    await controller.upsertRecord(initialRecord);

    final updated = await _dispatchRecordWithBytes(
      initialRecord,
      device,
      pdfBytes,
      wireOptions: wireOptions,
      forceAsyncQueue: isScheduled ||
          controller.history.any((r) =>
              r.id != initialRecord.id &&
              r.printerId == device.id &&
              (r.status == 'Printing' || r.status == 'Processing' || r.status == 'Spooling')),
    );
    ensurePollingActive();
    return updated;
  }

  Future<PrintRecord> _dispatchRecordWithBytes(
    PrintRecord record,
    PrinterDevice device,
    Uint8List pdfBytes, {
    PrintJobOptions? wireOptions,
    bool forceAsyncQueue = false,
  }) async {
    final effective = await _resolveEffectivePrinter(device);

    if (effective.isIpp) {
      return _submitIpp(record, effective, pdfBytes, wireOptions: wireOptions);
    }

    if (!effective.useConnector) {
      // Legacy SMB check returns honest unsupported result without faking success
      try {
        final password = await controller.getPrinterPassword(effective.id);
        final res = await smb.printPdf(
          effective,
          pdfBytes,
          record.fileName,
          password: password,
          options: record.options,
        );
        final err = res['error'] as String? ?? 'SMB direct printing unsupported.';
        final failed = record.copyWith(
          status: 'Failed',
          details: err,
          errorMessage: err,
          canPause: false,
          canResume: false,
          canCancel: false,
          isOfflineQueued: false,
        );
        await controller.upsertRecord(failed);
        await controller.emitNotificationForRecord(failed);
        return failed;
      } catch (e) {
        return _handleSubmissionError(record, effective, e);
      }
    }

    try {
      final password = await controller.getPrinterPassword(effective.id);
      final result = await smb.printPdf(
        effective,
        pdfBytes,
        record.fileName,
        password: password,
        options: record.options,
        clientJobId: record.effectiveJobId,
        maxRetries: controller.effectiveMaxRetries,
        retryIntervalSec: controller.retryIntervalSeconds,
        totalPages: record.pageCount,
        asyncQueue: forceAsyncQueue,
      );

      if (result['success'] != true) {
        throw Exception(
          result['error'] as String? ?? 'Windows Agent rejected print job.',
        );
      }

      final agentUuid = (result['jobUuid'] as String?) ?? record.effectiveJobId;
      final spoolerId = (result['jobId'] as num?)?.toInt();
      final verified = result['verified'] == true;
      final queuedOnHost = result['queued'] == true;
      final rawStatus = result['status'] as String?;

      final String nextStatus;
      final bool uncertain;
      if (record.options.isScheduledInFuture || rawStatus == 'Scheduled') {
        nextStatus = 'Scheduled';
        uncertain = false;
      } else if (queuedOnHost && spoolerId == null) {
        nextStatus = rawStatus ?? 'Queued';
        uncertain = false;
      } else if (verified) {
        nextStatus = (rawStatus != null && rawStatus.isNotEmpty)
            ? rawStatus
            : 'Printing';
        uncertain = false;
      } else {
        nextStatus = 'Sent to printer';
        uncertain = true;
      }

      final isTerminatedImmediately = nextStatus == 'Sent to printer';
      final nextRecord = record.copyWith(
        jobUuid: agentUuid,
        printerId: effective.id,
        spoolerJobId: spoolerId,
        status: nextStatus,
        details: result['message'] as String? ??
            '${record.options.summary} • $nextStatus',
        outcomeUncertain: uncertain,
        confirmedPrinted: false,
        isOfflineQueued: false,
        clearNextRetryAt: true,
        canPause: !isTerminatedImmediately,
        canResume: false,
        canCancel: !isTerminatedImmediately,
      );
      await controller.upsertRecord(nextRecord);
      if (isTerminatedImmediately) {
        await controller.emitNotificationForRecord(nextRecord);
      }
      return nextRecord;
    } catch (e) {
      return _handleSubmissionError(record, effective, e);
    }
  }

  Future<PrintRecord> _submitIpp(
    PrintRecord record,
    PrinterDevice device,
    Uint8List pdfBytes, {
    PrintJobOptions? wireOptions,
  }) async {
    try {
      final cap = await ipp.probe(device);
      _ippCapabilities[device.id] = cap;
      final reply = await ipp.printPdf(
        device,
        pdfBytes,
        record.fileName,
        options: wireOptions ?? record.options,
      );
      final parsedJobId = int.tryParse(reply.jobId ?? '');
      final supportsTracking = parsedJobId != null && cap.canQueryJob;
      final nextStatus = supportsTracking ? 'Processing' : 'Accepted by printer';

      final next = record.copyWith(
        printerId: device.id,
        spoolerJobId: parsedJobId,
        status: nextStatus,
        details: 'IPP Job #${parsedJobId ?? '—'} • ${record.options.summary}',
        isOfflineQueued: false,
        clearNextRetryAt: true,
        canPause: parsedJobId != null && cap.canHoldJob && supportsTracking,
        canResume: false,
        canCancel: parsedJobId != null && cap.canCancelJob && supportsTracking,
      );
      await controller.upsertRecord(next);
      if (!supportsTracking) {
        await controller.emitNotificationForRecord(next);
      }
      return next;
    } catch (e) {
      return _handleSubmissionError(record, device, e);
    }
  }

  Future<PrintRecord> _handleSubmissionError(
    PrintRecord record,
    PrinterDevice device,
    Object error,
  ) async {
    final rawMsg = _cleanError(error);
    final friendlyMsg = UserFriendlyMessage.formatError(rawMsg);
    final isOfflineSafe = isSafeOfflineQueueError(error);
    final uncertain =
        rawMsg.toLowerCase().contains('connector accepted the print request');

    if (isOfflineSafe && !uncertain && !record.outcomeUncertain) {
      final nextRetry = DateTime.now().add(
        Duration(seconds: controller.retryIntervalSeconds),
      );
      final queued = record.copyWith(
        status: 'Waiting Offline',
        isOfflineQueued: true,
        outcomeUncertain: false,
        errorMessage: friendlyMsg,
        nextRetryAt: nextRetry,
        details: 'Waiting to connect to ${device.name}. Will print automatically once online.',
        canPause: true,
        canResume: false,
        canCancel: true,
      );
      await controller.upsertRecord(queued);
      onNotice?.call('Printer is unreachable. "${record.fileName}" will print when connected.');
      return queued;
    }

    final failed = record.copyWith(
      status: 'Failed',
      isOfflineQueued: false,
      outcomeUncertain: uncertain || record.outcomeUncertain,
      errorMessage: friendlyMsg,
      details: uncertain
          ? 'Sent to your PC, but confirmation timed out. Check the printer tray before reprinting.'
          : friendlyMsg,
      canPause: false,
      canResume: false,
      canCancel: false,
    );
    await controller.upsertRecord(failed);
    await controller.emitNotificationForRecord(failed);
    return failed;
  }

  Future<void> tick() async {
    if (_disposed || _tickRunning) return;
    _tickRunning = true;
    try {
      await _pollActiveJobs();
      await _drainOfflineQueue();
    } finally {
      _tickRunning = false;
      ensurePollingActive();
    }
  }

  Future<void> _drainOfflineQueue() async {
    final now = DateTime.now();
    final offlineJobs = controller.history
        .where((r) =>
            r.isOfflineQueued &&
            !r.isPaused &&
            !r.isCancelled &&
            !r.outcomeUncertain &&
            (r.nextRetryAt == null || !r.nextRetryAt!.isAfter(now)))
        .toList();

    if (offlineJobs.isEmpty) return;

    offlineJobs.sort((a, b) {
      final pCmp = b.priority.weight.compareTo(a.priority.weight);
      if (pCmp != 0) return pCmp;
      return a.date.compareTo(b.date);
    });

    final busyPrinterIds = controller.history
        .where((r) =>
            !r.isOfflineQueued &&
            !r.isPaused &&
            (r.status == 'Printing' ||
                r.status == 'Processing' ||
                r.status == 'Spooling'))
        .map((r) => r.printerId ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();

    for (final job in offlineJobs) {
      if (_disposed) break;
      if (_inFlightSubmits.contains(job.id)) continue;
      final pid = job.printerId;
      if (pid != null && busyPrinterIds.contains(pid)) {
        continue; // Non-interruption guarantee: let active job complete first
      }

      final printer = controller.getPrinterById(pid);
      if (printer == null) {
        await controller.patchRecord(
          job.id,
          (r) => r.copyWith(
            status: 'Failed',
            isOfflineQueued: false,
            errorMessage: 'Saved printer no longer exists.',
            canPause: false,
            canResume: false,
            canCancel: false,
          ),
        );
        continue;
      }

      final bytes = await controller.vault.loadPdf(job.cachedPdfFileName);
      if (bytes == null || bytes.isEmpty) {
        await controller.patchRecord(
          job.id,
          (r) => r.copyWith(
            status: 'Failed',
            isOfflineQueued: false,
            errorMessage: 'Cached document file missing or expired.',
            canPause: false,
            canResume: false,
            canCancel: false,
          ),
        );
        continue;
      }

      _inFlightSubmits.add(job.id);
      if (pid != null) busyPrinterIds.add(pid);
      try {
        final nextRetryCount = job.retryCount + 1;
        final updatedAttempt = job.copyWith(
          retryCount: nextRetryCount,
          status: 'Queued',
          details: 'Connecting to ${printer.name}...',
        );
        final offlineWireOpts = (printer.isIpp &&
                job.pageCount > 0 &&
                (job.options.landscape || !job.options.isAllPages))
            ? job.options.copyWith(landscape: false, pageRange: '')
            : null;
        final result = await _dispatchRecordWithBytes(
          updatedAttempt,
          printer,
          bytes,
          wireOptions: offlineWireOpts,
        );
        // Stop auto-retry if user set retry limit and exceeded retries while offline?
        // Note: Offline wait keeps retrying connectivity cleanly until printed OR cancelled by user,
        // UNLESS maxRetries > 0 and it isn't offline (pure non-network failure failed immediately above).
        if (!result.isOfflineQueued && !result.isFailed) {
          onNotice?.call('Offline job "${job.fileName}" sent to ${printer.name}.');
        }
      } finally {
        _inFlightSubmits.remove(job.id);
      }
    }
  }

  Future<void> _pollActiveJobs() async {
    final activeJobs = controller.history
        .where((r) =>
            r.isActiveQueueItem &&
            !r.isOfflineQueued &&
            !_inFlightSubmits.contains(r.id))
        .toList();

    for (final job in activeJobs) {
      if (_disposed) break;
      final printer = controller.getPrinterById(job.printerId);
      if (printer == null) continue;
      final effective = await _resolveEffectivePrinter(printer);

      if (effective.isIpp && job.spoolerJobId != null) {
        final cap = _ippCapabilities[effective.id];
        final ippStatus = await ipp.getJobStatus(
          effective,
          job.spoolerJobId!,
          capability: cap,
        );
        if (ippStatus == null) continue;
        final updated = job.copyWith(
          status: ippStatus.status,
          pagesPrinted: ippStatus.pagesPrinted > 0
              ? ippStatus.pagesPrinted
              : job.pagesPrinted,
          pageCount: ippStatus.totalPages > 0 ? ippStatus.totalPages : job.pageCount,
          confirmedPrinted: ippStatus.confirmedPrinted,
          errorMessage: ippStatus.hasError ? ippStatus.reasons : null,
          clearErrorMessage: !ippStatus.hasError,
          details: ippStatus.totalPages > 0
              ? 'IPP #${job.spoolerJobId}: ${ippStatus.pagesPrinted}/${ippStatus.totalPages} pages'
              : 'IPP #${job.spoolerJobId}: ${ippStatus.status}',
          canPause: ippStatus.canPause,
          canResume: ippStatus.canResume,
          canCancel: ippStatus.canCancel,
        );
        await controller.upsertRecord(updated);
        if (updated.isTerminal || updated.isPaused) {
          await controller.emitNotificationForRecord(updated);
        }
      } else if (!effective.isIpp && effective.useConnector) {
        final live = await smb.connector.getJobStatusById(
          effective,
          job.effectiveJobId,
          authToken: effective.authToken,
        );
        if (live == null) continue;
        final updated = job.copyWith(
          spoolerJobId: live.jobId > 0 ? live.jobId : job.spoolerJobId,
          status: live.status,
          pagesPrinted:
              live.pagesPrinted > 0 ? live.pagesPrinted : job.pagesPrinted,
          pageCount: live.totalPages > 0 ? live.totalPages : job.pageCount,
          progressPercent: live.progressPercent,
          confirmedPrinted: live.confirmedPrinted,
          outcomeUncertain: live.outcomeUncertain,
          retryCount: live.retryCount,
          maxRetries: live.maxRetries,
          nextRetryAt: live.nextRetryAt,
          errorMessage: live.error,
          clearErrorMessage: live.error == null,
          details: live.message.isNotEmpty ? live.message : job.details,
          canPause: live.canPause,
          canResume: live.canResume,
          canCancel: live.canCancel,
        );
        await controller.upsertRecord(updated);
        if (updated.isTerminal || updated.isPaused) {
          await controller.emitNotificationForRecord(updated);
        }
      }
    }
  }

  Future<JobControlActionResult> pauseJob(PrintRecord record) async {
    if (!record.canPause) {
      return const JobControlActionResult(
        success: false,
        message: 'This printer or job state does not support pausing.',
      );
    }

    if (record.isOfflineQueued) {
      final paused = record.copyWith(
        status: 'Paused',
        canPause: false,
        canResume: true,
        canCancel: true,
        details: 'Paused in mobile offline queue.',
      );
      await controller.upsertRecord(paused);
      await controller.emitNotificationForRecord(paused);
      return const JobControlActionResult(success: true, message: 'Offline job paused.');
    }

    final printer = controller.getPrinterById(record.printerId);
    if (printer == null) {
      return const JobControlActionResult(success: false, message: 'Printer configuration missing.');
    }
    final effective = await _resolveEffectivePrinter(printer);

    if (effective.isIpp && record.spoolerJobId != null) {
      try {
        final ok = await ipp.holdJob(effective, record.spoolerJobId!);
        if (!ok) {
          return const JobControlActionResult(success: false, message: 'Printer rejected IPP Hold-Job.');
        }
        final paused = record.copyWith(
          status: 'Paused',
          canPause: false,
          canResume: _ippCapabilities[effective.id]?.canReleaseJob ?? false,
          canCancel: _ippCapabilities[effective.id]?.canCancelJob ?? false,
          details: 'Paused on IPP printer.',
        );
        await controller.upsertRecord(paused);
        await controller.emitNotificationForRecord(paused);
        return const JobControlActionResult(success: true, message: 'Print job paused.');
      } catch (e) {
        return JobControlActionResult(success: false, message: _cleanError(e));
      }
    }

    final res = await smb.connector.pauseJob(
      effective,
      record.effectiveJobId,
      authToken: effective.authToken,
    );
    await controller.patchRecord(
      record.id,
      (curr) => curr.copyWith(
        status: res.status.isNotEmpty ? res.status : curr.status,
        canPause: res.canPause,
        canResume: res.canResume,
        canCancel: res.canCancel,
        details: res.message.isNotEmpty ? res.message : curr.details,
      ),
    );
    if (res.success) {
      final latest = controller.history.firstWhere((r) => r.id == record.id, orElse: () => record);
      await controller.emitNotificationForRecord(latest);
    }
    return JobControlActionResult(
      success: res.success,
      message: res.success ? res.message : (res.error ?? 'Could not pause print job.'),
    );
  }

  Future<JobControlActionResult> resumeJob(PrintRecord record) async {
    if (!record.canResume) {
      return const JobControlActionResult(
        success: false,
        message: 'This job cannot be resumed.',
      );
    }

    if (record.isOfflineQueued) {
      final resumed = record.copyWith(
        status: 'Waiting Offline',
        canPause: true,
        canResume: false,
        canCancel: true,
        clearNextRetryAt: true,
        details: 'Resumed in offline queue.',
      );
      await controller.upsertRecord(resumed);
      ensurePollingActive();
      unawaited(tick());
      return const JobControlActionResult(success: true, message: 'Offline job resumed.');
    }

    final printer = controller.getPrinterById(record.printerId);
    if (printer == null) {
      return const JobControlActionResult(success: false, message: 'Printer configuration missing.');
    }
    final effective = await _resolveEffectivePrinter(printer);

    if (effective.isIpp && record.spoolerJobId != null) {
      try {
        final ok = await ipp.releaseJob(effective, record.spoolerJobId!);
        if (!ok) {
          return const JobControlActionResult(success: false, message: 'Printer rejected IPP Release-Job.');
        }
        final resumed = record.copyWith(
          status: 'Printing',
          canPause: _ippCapabilities[effective.id]?.canHoldJob ?? false,
          canResume: false,
          canCancel: _ippCapabilities[effective.id]?.canCancelJob ?? false,
          details: 'Resumed on IPP printer.',
        );
        await controller.upsertRecord(resumed);
        ensurePollingActive();
        return const JobControlActionResult(success: true, message: 'Print job resumed.');
      } catch (e) {
        return JobControlActionResult(success: false, message: _cleanError(e));
      }
    }

    final res = await smb.connector.resumeJob(
      effective,
      record.effectiveJobId,
      authToken: effective.authToken,
    );
    await controller.patchRecord(
      record.id,
      (curr) => curr.copyWith(
        status: res.status.isNotEmpty ? res.status : curr.status,
        canPause: res.canPause,
        canResume: res.canResume,
        canCancel: res.canCancel,
        details: res.message.isNotEmpty ? res.message : curr.details,
      ),
    );
    ensurePollingActive();
    return JobControlActionResult(
      success: res.success,
      message: res.success ? res.message : (res.error ?? 'Could not resume print job.'),
    );
  }

  Future<JobControlActionResult> cancelJob(PrintRecord record) async {
    if (!record.canCancel) {
      return const JobControlActionResult(
        success: false,
        message: 'This printer or job state does not support cancellation.',
      );
    }

    if (record.isOfflineQueued) {
      final cancelled = record.copyWith(
        status: 'Cancelled',
        isOfflineQueued: false,
        canPause: false,
        canResume: false,
        canCancel: false,
        details: 'Cancelled in offline queue.',
      );
      await controller.upsertRecord(cancelled);
      await controller.emitNotificationForRecord(cancelled);
      return const JobControlActionResult(success: true, message: 'Offline job cancelled.');
    }

    final printer = controller.getPrinterById(record.printerId);
    if (printer == null) {
      return const JobControlActionResult(success: false, message: 'Printer configuration missing.');
    }
    final effective = await _resolveEffectivePrinter(printer);

    if (effective.isIpp && record.spoolerJobId != null) {
      try {
        final ok = await ipp.cancelJob(effective, record.spoolerJobId!);
        if (!ok) {
          return const JobControlActionResult(success: false, message: 'Printer rejected IPP Cancel-Job.');
        }
        final cancelled = record.copyWith(
          status: 'Cancelled',
          canPause: false,
          canResume: false,
          canCancel: false,
          details: 'Cancelled on IPP printer.',
        );
        await controller.upsertRecord(cancelled);
        await controller.emitNotificationForRecord(cancelled);
        return const JobControlActionResult(success: true, message: 'Print job cancelled.');
      } catch (e) {
        return JobControlActionResult(success: false, message: _cleanError(e));
      }
    }

    final res = await smb.connector.cancelJob(
      effective,
      record.effectiveJobId,
      authToken: effective.authToken,
    );
    await controller.patchRecord(
      record.id,
      (curr) => curr.copyWith(
        status: res.success ? 'Cancelled' : (res.status.isNotEmpty ? res.status : curr.status),
        canPause: res.canPause,
        canResume: res.canResume,
        canCancel: res.canCancel,
        details: res.message.isNotEmpty ? res.message : curr.details,
      ),
    );
    if (res.success) {
      final latest = controller.history.firstWhere((r) => r.id == record.id, orElse: () => record);
      await controller.emitNotificationForRecord(latest);
    }
    return JobControlActionResult(
      success: res.success,
      message: res.success ? res.message : (res.error ?? 'Could not cancel print job.'),
    );
  }

  Future<ReprintPayload?> prepareReprint(PrintRecord record) async {
    final bytes = await controller.vault.loadPdf(record.cachedPdfFileName);
    if (bytes == null || bytes.isEmpty) return null;
    return ReprintPayload(
      record: record,
      pdfBytes: bytes,
      options: record.options.copyWith(clearScheduledAt: true),
    );
  }

  /// Reconciles active or scheduled Windows Agent jobs after reconnect or resume.
  Future<void> syncHostJobs() async {
    final checkedHosts = <String>{};
    for (final p in controller.printers) {
      if (_disposed || p.isIpp || !p.useConnector) continue;
      final effective = await _resolveEffectivePrinter(p);
      final hostKey = '${effective.host}:${effective.connectorPort}';
      if (!checkedHosts.add(hostKey)) continue;

      final hostJobs = await smb.connector.getHostJobs(
        effective,
        authToken: effective.authToken,
      );
      for (final raw in hostJobs) {
        final remoteId = raw['id'] as String?;
        final remoteStatus = raw['status'] as String?;
        if (remoteId == null || remoteStatus == null) continue;
        final existingIdx = controller.history.indexWhere(
          (r) => r.jobUuid == remoteId || r.id == remoteId,
        );
        if (existingIdx < 0) continue;

        final existing = controller.history[existingIdx];
        final pagesPrinted = (raw['pagesPrinted'] as num?)?.toInt() ?? existing.pagesPrinted;
        final totalPages = (raw['totalPages'] as num?)?.toInt() ?? existing.pageCount;
        final confirmed = raw['confirmedPrinted'] == true;
        final uncertain = raw['outcomeUncertain'] == true;
        final errMsg = raw['errorMessage'] as String?;
        final statusMsg = raw['statusMessage'] as String?;

        final updated = existing.copyWith(
          spoolerJobId: (raw['jobId'] as num?)?.toInt() ?? existing.spoolerJobId,
          status: remoteStatus,
          pagesPrinted: pagesPrinted,
          pageCount: totalPages,
          confirmedPrinted: confirmed,
          outcomeUncertain: uncertain,
          errorMessage: errMsg,
          clearErrorMessage: errMsg == null,
          details: (statusMsg != null && statusMsg.isNotEmpty)
              ? statusMsg
              : existing.details,
          canPause: raw['canPause'] == true,
          canResume: raw['canResume'] == true,
          canCancel: raw['canCancel'] == true,
        );
        await controller.upsertRecord(updated);
        if (updated.isTerminal || updated.isPaused) {
          await controller.emitNotificationForRecord(updated);
        }
      }
    }
    ensurePollingActive();
  }

  Future<PrinterDevice> _resolveEffectivePrinter(PrinterDevice printer) async {
    if (printer.isIpp || !printer.useConnector) return printer;
    final host = controller.getHostForPrinter(printer);
    if (host == null) return printer;
    final token = (await controller.getHostAuthToken(host.id)) ?? host.authToken;
    return printer.copyWith(
      host: host.host,
      connectorPort: host.port,
      connectorSecure: host.secure,
      connectorCertificateSha256: host.certificateSha256,
      authToken: token.isNotEmpty ? token : printer.authToken,
    );
  }

  static String _cleanError(Object error) {
    final raw = error.toString().trim();
    if (raw.startsWith('Exception: ')) return raw.substring('Exception: '.length);
    if (raw.startsWith('UnsupportedError: ')) {
      return raw.substring('UnsupportedError: '.length);
    }
    if (raw.startsWith('FormatException: ')) {
      return raw.substring('FormatException: '.length);
    }
    return raw;
  }
}
