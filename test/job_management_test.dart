import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/models/print_record.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/tabs/history_tab.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/document_vault_service.dart';
import 'package:universal_print/services/ipp_service.dart';
import 'package:universal_print/services/job_queue_manager.dart';
import 'package:universal_print/services/local_notification_service.dart';
import 'package:universal_print/services/smb_service.dart';
import 'package:universal_print/services/windows_connector_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/print_options_sheet.dart';

class _MockConnectorService extends WindowsConnectorService {
  _MockConnectorService();

  bool throwOffline = false;
  bool throwUncertainTimeout = false;
  final List<(String jobName, String? clientJobId, PrintJobOptions options)> submitted = [];
  final List<(String jobId, String action)> controls = [];
  final Map<String, ConnectorJobStatus> liveStatuses = {};
  int nextSpoolerId = 10;

  @override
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
    if (throwOffline) {
      throw const SocketException('Host unreachable');
    }
    if (throwUncertainTimeout) {
      throw Exception(
        'Connector accepted the print request but did not finish processing it within 75 seconds.',
      );
    }
    submitted.add((jobName, clientJobId, options));
    final sid = nextSpoolerId++;
    return {
      'success': true,
      'verified': true,
      'jobUuid': clientJobId ?? 'agent-$sid',
      'jobId': sid,
      'status': options.isScheduledInFuture ? 'Scheduled' : 'Printing',
      'message': 'Job #$sid accepted.',
    };
  }

  @override
  Future<ConnectorJobStatus?> getJobStatusById(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return liveStatuses[jobIdentifier];
  }

  @override
  Future<ConnectorJobControlResult> pauseJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) async {
    controls.add((jobIdentifier, 'pause'));
    return ConnectorJobControlResult(
      success: true,
      jobUuid: jobIdentifier,
      status: 'Paused',
      canPause: false,
      canResume: true,
      canCancel: true,
      message: 'Paused in spooler.',
    );
  }

  @override
  Future<ConnectorJobControlResult> resumeJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) async {
    controls.add((jobIdentifier, 'resume'));
    return ConnectorJobControlResult(
      success: true,
      jobUuid: jobIdentifier,
      status: 'Printing',
      canPause: true,
      canResume: false,
      canCancel: true,
      message: 'Resumed in spooler.',
    );
  }

  @override
  Future<ConnectorJobControlResult> cancelJob(
    PrinterDevice printer,
    String jobIdentifier, {
    String? authToken,
  }) async {
    controls.add((jobIdentifier, 'cancel'));
    return ConnectorJobControlResult(
      success: true,
      jobUuid: jobIdentifier,
      status: 'Cancelled',
      canPause: false,
      canResume: false,
      canCancel: false,
      message: 'Cancelled in spooler.',
    );
  }
}

void main() {
  final samplePdf = Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits);

  const winPrinter = PrinterDevice(
    id: 'win_1',
    name: 'HP LaserJet Pro M12a',
    type: PrinterType.smb,
    host: '192.168.15.12',
    port: 445,
    shareName: 'HPLaserJet',
    useConnector: true,
    connectorPort: 9123,
  );

  const ippPrinter = PrinterDevice(
    id: 'ipp_1',
    name: 'Office IPP Printer',
    type: PrinterType.ipp,
    host: '192.168.15.50',
    port: 631,
  );

  test('PrintRecord & PrintJobOptions roundtrip serialization preserves metadata', () {
    final futureTime = DateTime(2026, 12, 14, 9, 30);
    final options = PrintJobOptions(
      copies: 2,
      pageRange: '1-3, 5',
      paperSize: PrintPaperSize.letter,
      landscape: true,
      scaleMode: PrintScaleMode.actual,
      priority: PrintJobPriority.high,
      scheduledAt: futureTime,
    );

    final record = PrintRecord(
      id: 'rec-1',
      jobUuid: 'uuid-1',
      printerId: 'win_1',
      spoolerJobId: 44,
      fileName: 'Contract.pdf',
      destination: 'HP LaserJet Pro M12a',
      date: DateTime(2026, 12, 13, 10, 0),
      status: 'Printing',
      details: 'Page 2/5',
      pageCount: 5,
      pagesPrinted: 2,
      progressPercent: 40,
      copies: 2,
      options: options,
      priority: PrintJobPriority.high,
      scheduledAt: futureTime,
      confirmedPrinted: false,
      canPause: true,
      canCancel: true,
      cachedPdfFileName: 'uuid-1.pdf',
    );

    final decoded = PrintRecord.decodeAll(PrintRecord.encodeAll([record]));
    expect(decoded, hasLength(1));
    final back = decoded.single;
    expect(back.jobUuid, 'uuid-1');
    expect(back.spoolerJobId, 44);
    expect(back.pageCount, 5);
    expect(back.pagesPrinted, 2);
    expect(back.effectiveProgressPercent, 40);
    expect(back.priority, PrintJobPriority.high);
    expect(back.options.copies, 2);
    expect(back.options.landscape, true);
    expect(back.canPause, true);
    expect(back.cachedPdfFileName, 'uuid-1.pdf');

    // Backwards compatible decoding of legacy history JSON
    final legacyDecoded = PrintRecord.decodeAll(
      '[{"id":"1","fileName":"Old.pdf","destination":"Printer","date":"2026-01-01T10:00:00.000","status":"Completed","details":"OK"}]',
    );
    expect(legacyDecoded.single.priority, PrintJobPriority.normal);
    expect(legacyDecoded.single.fileName, 'Old.pdf');
  });

  test('DocumentVaultService preserves pinned offline payloads and cleans expired files', () async {
    final vault = DocumentVaultService(
      inMemory: true,
      retention: const Duration(hours: 24),
    );
    await vault.storePdf('active-offline', samplePdf);
    await vault.storePdf('old-completed', samplePdf);

    // Advance clock past TTL while pinning active-offline
    final removed = await vault.purgeExpired(
      pinnedFileNames: {'active-offline.pdf'},
      now: DateTime.now().add(const Duration(hours: 25)),
    );

    expect(removed, contains('old-completed.pdf'));
    expect(removed, isNot(contains('active-offline.pdf')));
    expect(await vault.hasPdf('active-offline.pdf'), true);
    expect(await vault.hasPdf('old-completed.pdf'), false);
  });

  test('IppService parses enum attributes and builds Hold/Release/Cancel requests', () {
    final replyBytes = Uint8List.fromList([
      1, 1, 0, 0, 0, 0, 0, 10,
      4, // printer-attributes-tag
      0x23, 0, 13, ...'printer-state'.codeUnits, 0, 4, 0, 0, 0, 3,
      0x23, 0, 20, ...'operations-supported'.codeUnits, 0, 4, 0, 0, 0, 0x08,
      0x23, 0, 0, 0, 4, 0, 0, 0, 0x09,
      0x23, 0, 0, 0, 4, 0, 0, 0, 0x0C,
      3,
    ]);
    final reply = IppService.parseReply(replyBytes);
    expect(reply.attributes['printer-state']?.first, '3');
    expect(reply.attributes['operations-supported'], ['8', '9', '12']);

    final holdReq = IppService.buildRequest(
      operation: 0x000C,
      printerUri: Uri.parse('ipp://192.168.1.50:631/ipp/print'),
      requestId: 9,
      jobId: 42,
    );
    expect(holdReq.sublist(2, 4), [0, 0x0C]);
    expect(String.fromCharCodes(holdReq), contains('job-id'));
  });

  test('Offline Queue persists jobs, prevents uncertain duplicates, and drains by priority', () async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.savePrinter(winPrinter);

    final mockConn = _MockConnectorService()..throwOffline = true;
    final queue = JobQueueManager(
      controller: controller,
      smb: SmbService(connectorService: mockConn),
      ipp: IppService(),
    );
    addTearDown(queue.dispose);

    // 1. Submit Low, Urgent, Normal while offline -> all saved in Waiting Offline
    final lowRec = await queue.submitJob(
      device: winPrinter,
      pdfBytes: samplePdf,
      fileName: 'LowJob.pdf',
      options: const PrintJobOptions(priority: PrintJobPriority.low),
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final normalRec = await queue.submitJob(
      device: winPrinter,
      pdfBytes: samplePdf,
      fileName: 'NormalJob.pdf',
      options: const PrintJobOptions(priority: PrintJobPriority.normal),
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final urgentRec = await queue.submitJob(
      device: winPrinter,
      pdfBytes: samplePdf,
      fileName: 'UrgentJob.pdf',
      options: const PrintJobOptions(priority: PrintJobPriority.urgent),
    );

    expect(lowRec.isOfflineQueued, true);
    expect(normalRec.isOfflineQueued, true);
    expect(urgentRec.isOfflineQueued, true);

    // Make retry timestamps immediately eligible and restore connectivity
    for (final rec in [lowRec, normalRec, urgentRec]) {
      await controller.patchRecord(
        rec.id,
        (r) => r.copyWith(clearNextRetryAt: true),
      );
    }
    mockConn.throwOffline = false;

    // Drain 1 tick -> ONLY highest priority job drains first while active Printing blocks same-printer interruption!
    await queue.tick();
    expect(mockConn.submitted.length, 1);
    expect(mockConn.submitted.first.$1, 'UrgentJob.pdf');
    expect(mockConn.submitted.first.$2, urgentRec.effectiveJobId);

    // While UrgentJob is still Printing, tick() MUST NOT interrupt it with NormalJob
    await queue.tick();
    expect(mockConn.submitted.length, 1);

    // Mark UrgentJob Completed on Host -> next tick drains NormalJob, then LowJob!
    mockConn.liveStatuses[urgentRec.effectiveJobId] = ConnectorJobStatus(
      jobId: 10,
      jobUuid: urgentRec.effectiveJobId,
      printer: winPrinter.name,
      status: 'Completed',
      confirmedPrinted: true,
      isTerminal: true,
      pagesPrinted: 1,
      totalPages: 1,
      progressPercent: 100,
    );
    await queue.tick();
    expect(mockConn.submitted.length, 2);
    expect(mockConn.submitted[1].$1, 'NormalJob.pdf');

    // Notification emitted cleanly distinguishing confirmed printed
    expect(controller.notifications, isNotEmpty);
    expect(controller.notifications.first.confirmedPrinted, true);
    expect(controller.notifications.first.title, 'Print Completed');

    // Duplicate-prevention guard blocks uncertain post-accept timeouts from queuing offline
    expect(
      JobQueueManager.isSafeOfflineQueueError(
        Exception('Connector accepted the print request but did not finish processing it within 75s'),
      ),
      false,
    );
    expect(
      JobQueueManager.isSafeOfflineQueueError(const SocketException('No route to host')),
      true,
    );
  });

  test('Pause, Resume, Cancel, Scheduled guard, One-Tap Reprint, and Alerts work accurately', () async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.savePrinter(winPrinter);
    await controller.savePrinter(ippPrinter);

    final mockConn = _MockConnectorService();
    final queue = JobQueueManager(
      controller: controller,
      smb: SmbService(connectorService: mockConn),
      ipp: IppService(),
    );
    addTearDown(queue.dispose);

    // Direct IPP rejects background scheduling honestly
    final badSched = await queue.submitJob(
      device: ippPrinter,
      pdfBytes: samplePdf,
      fileName: 'ScheduledIpp.pdf',
      options: PrintJobOptions(
        scheduledAt: DateTime.now().add(const Duration(hours: 2)),
      ),
    );
    expect(badSched.isFailed, true);
    expect(badSched.errorMessage, contains('Windows Host'));

    // Submit Windows job and test Pause -> Resume -> Cancel
    final active = await queue.submitJob(
      device: winPrinter,
      pdfBytes: samplePdf,
      fileName: 'Quarterly.pdf',
      options: const PrintJobOptions(copies: 3, priority: PrintJobPriority.high),
    );
    expect(active.canPause, true);

    final pauseRes = await queue.pauseJob(active);
    expect(pauseRes.success, true);
    final afterPause = controller.history.firstWhere((r) => r.id == active.id);
    expect(afterPause.isPaused, true);
    expect(afterPause.canResume, true);

    final resumeRes = await queue.resumeJob(afterPause);
    expect(resumeRes.success, true);

    final afterResume = controller.history.firstWhere((r) => r.id == active.id);
    final cancelRes = await queue.cancelJob(afterResume);
    expect(cancelRes.success, true);
    final afterCancel = controller.history.firstWhere((r) => r.id == active.id);
    expect(afterCancel.isCancelled, true);

    // Notification emitted for Cancelled includes doc name & printer name
    final cancelAlert = controller.notifications
        .where((n) => n.status == 'Cancelled' && n.documentName == 'Quarterly.pdf')
        .firstOrNull;
    expect(cancelAlert, isNotNull);
    expect(cancelAlert!.body, contains('HP LaserJet Pro M12a'));

    // One-Tap Reprint returns cached PDF & original settings (without schedule)
    final reprint = await queue.prepareReprint(afterCancel);
    expect(reprint, isNotNull);
    expect(reprint!.pdfBytes, samplePdf);
    expect(reprint.options.copies, 3);
    expect(reprint.options.priority, PrintJobPriority.high);

    // Unverified notification explicitly distinguishes from confirmed printed
    final unverified = LocalNotificationService.buildTransitionAlert(
      jobId: 'u1',
      documentName: 'Draft.pdf',
      printerName: 'HP M12a',
      status: 'Sent to printer',
      confirmedPrinted: false,
    );
    expect(unverified.confirmedPrinted, false);
    expect(unverified.body, contains('Check the printer tray'));
  });

  testWidgets('HistoryTab renders progress, filters, search, disabled unsupported actions, and reprint',
      (tester) async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();

    await controller.addRecord(PrintRecord(
      id: 'job_active',
      jobUuid: '11112222-3333',
      spoolerJobId: 88,
      fileName: 'BoardDeck.pdf',
      destination: 'HP LaserJet Pro M12a',
      date: DateTime(2026, 12, 13, 12, 0),
      status: 'Printing',
      pageCount: 5,
      pagesPrinted: 2,
      progressPercent: 40,
      priority: PrintJobPriority.urgent,
      canPause: true,
      canCancel: false, // Test disabled unsupported Cancel button
    ));

    await controller.addRecord(PrintRecord(
      id: 'job_done',
      jobUuid: '44445555-6666',
      fileName: 'Receipt.pdf',
      destination: 'Office IPP Printer',
      date: DateTime(2026, 12, 12, 9, 0),
      status: 'Completed',
      pageCount: 1,
      confirmedPrinted: true,
    ));

    PrintRecord? pausedClicked;
    PrintRecord? reprintedClicked;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AnimatedBuilder(
            animation: controller,
            builder: (_, __) => HistoryTab(
              controller: controller,
              onPauseJob: (r) async => pausedClicked = r,
              onCancelJob: (r) async {},
              onReprintJob: (r, {bool editSettings = false}) async =>
                  reprintedClicked = r,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 active'), findsOneWidget);
    expect(find.text('BoardDeck.pdf'), findsOneWidget);
    expect(find.text('Page 2 of 5 • 40%'), findsOneWidget);
    expect(find.text('Urgent'), findsOneWidget);
    expect(find.text('Verified Printed'), findsOneWidget);

    // Tapping disabled Cancel does nothing; Pause fires cleanly
    final cancelBtn = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Cancel'),
    );
    expect(cancelBtn.onPressed, isNull);

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(pausedClicked?.id, 'job_active');

    await tester.tap(find.text('Reprint'));
    await tester.pumpAndSettle();
    expect(reprintedClicked?.id, 'job_done');

    // Search filters to Receipt.pdf cleanly
    await tester.enterText(find.byType(TextField), 'Receipt');
    await tester.pumpAndSettle();
    expect(find.text('Receipt.pdf'), findsOneWidget);
    expect(find.text('BoardDeck.pdf'), findsNothing);
  });

  testWidgets('PrintOptionsSheet selects priority and rejects scheduling onto IPP printer',
      (tester) async {
    final doc = SelectedDocument(name: 'Flyer.pdf', bytes: samplePdf);
    PrintJobOptions? submittedOpts;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: PrintOptionsSheet(
            document: doc,
            printers: const [winPrinter, ippPrinter],
            initialOptions: PrintJobOptions(
              priority: PrintJobPriority.urgent,
              scheduledAt: DateTime.now().add(const Duration(hours: 1)),
            ),
            onSelectSystem: (_) {},
            onSelectPrinter: (_, opts) => submittedOpts = opts,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch dropdown to IPP while scheduled and tap Schedule Print -> shows clear error instead of faking
    await tester.tap(find.text('HP LaserJet Pro M12a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Office IPP Printer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schedule Print'));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled printing is supported on Windows Agent printers only.'), findsOneWidget);
    expect(submittedOpts, isNull);

    // Switch dropdown back to Windows Host and tap Schedule Print -> submits with Urgent priority + scheduledAt
    await tester.tap(find.text('Office IPP Printer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HP LaserJet Pro M12a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schedule Print'));
    await tester.pumpAndSettle();
    expect(submittedOpts, isNotNull);
    expect(submittedOpts!.priority, PrintJobPriority.urgent);
    expect(submittedOpts!.scheduledAt, isNotNull);
  });

  test('JobQueueManager.submitJob preserves landscape option in history when wireOptions clears duplicate orientation', () async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.savePrinter(ippPrinter);

    final mockIpp = _RecordingIppService();
    final manager = JobQueueManager(
      controller: controller,
      smb: SmbService(connectorService: _MockConnectorService()),
      ipp: mockIpp,
    );

    const userOpts = PrintJobOptions(
      copies: 2,
      landscape: true,
      paperSize: PrintPaperSize.a4,
    );
    final wireOpts = userOpts.copyWith(landscape: false);

    final rec = await manager.submitJob(
      device: ippPrinter,
      pdfBytes: samplePdf,
      fileName: 'Wide_Chart.pdf',
      options: userOpts,
      wireOptions: wireOpts,
      pageCount: 1,
    );

    expect(mockIpp.lastPrintOptions?.landscape, isFalse);
    expect(rec.options.landscape, isTrue);
    expect(controller.history.first.options.landscape, isTrue);
    manager.dispose();
  });
}

class _RecordingIppService extends IppService {
  PrintJobOptions? lastPrintOptions;

  @override
  Future<PrinterCapability> probe(PrinterDevice printer) async =>
      const PrinterCapability(
        displayName: 'Office IPP Printer',
        acceptsPdf: true,
        supportedFormats: ['application/pdf'],
        state: 'idle',
      );

  @override
  Future<IppReply> printPdf(
    PrinterDevice printer,
    Uint8List pdfBytes,
    String jobName, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    lastPrintOptions = options;
    return const IppReply(
      status: 0,
      requestId: 1,
      attributes: {'job-id': ['77']},
    );
  }
}
