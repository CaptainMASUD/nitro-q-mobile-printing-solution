import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'models/print_host.dart';
import 'models/print_job_options.dart';
import 'models/printer_device.dart';
import 'models/printer_health.dart';
import 'models/print_record.dart';
import 'screens/print_hosts_screen.dart';
import 'screens/print_preview_screen.dart';
import 'screens/host_files_screen.dart';
import 'screens/edit_windows_printer_screen.dart';
import 'screens/edit_ipp_printer_screen.dart';
import 'screens/tabs/history_tab.dart';
import 'screens/tabs/home_tab.dart';
import 'screens/tabs/printers_tab.dart';
import 'screens/tabs/settings_tab.dart';
import 'services/app_storage.dart';
import 'services/app_controller.dart';
import 'services/app_update_service.dart';
import 'services/document_service.dart';
import 'services/discovery_service.dart';
import 'services/ipp_service.dart';
import 'services/job_queue_manager.dart';
import 'services/local_notification_service.dart';
import 'services/network_status_service.dart';
import 'services/shared_intent_service.dart';
import 'services/smb_service.dart';
import 'utils/user_friendly_error.dart';
import 'theme/app_theme.dart';
import 'utils/host_pairing_helper.dart';
import 'widgets/app_glass_popup.dart';
import 'widgets/app_loaders.dart';
import 'widgets/app_transitions.dart';
import 'widgets/app_ui_kit.dart';
import 'widgets/app_update_dialog.dart';
import 'widgets/live_print_sheet.dart';
import 'widgets/nitro_mobile_artwork.dart';
import 'widgets/print_options_sheet.dart';
import 'widgets/shadcn_controls.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const UniversalPrintApp());
}

const _brand = AppColors.brand;

class UniversalPrintApp extends StatefulWidget {
  const UniversalPrintApp({super.key});
  @override
  State<UniversalPrintApp> createState() => _UniversalPrintAppState();
}

class _UniversalPrintAppState extends State<UniversalPrintApp> {
  late final AppController controller = AppController(AppStorage());

  @override
  void initState() {
    super.initState();
    controller.initialize();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: controller.darkModeNotifier,
      builder: (context, isDark, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'NitroQ',
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: PrintShell(controller: controller),
        );
      },
    );
  }
}

class PrintShell extends StatefulWidget {
  const PrintShell({super.key, required this.controller});
  final AppController controller;
  @override
  State<PrintShell> createState() => _PrintShellState();
}

class _PrintShellState extends State<PrintShell> with WidgetsBindingObserver {
  static const _deepLinkMethodChannel = MethodChannel('universal_print/deeplink');
  static const _deepLinkEventChannel = EventChannel('universal_print/deeplink_events');

  int tab = 0;
  SelectedDocument? selected;
  bool busy = false;
  String _busyTitle = 'Working...';
  String _busySubtitle = 'Please wait a moment.';
  bool discovering = false;

  void _setBusy(
    bool value, {
    String title = 'Working...',
    String subtitle = 'Please wait a moment.',
  }) {
    if (!mounted) return;
    setState(() {
      busy = value;
      if (value) {
        _busyTitle = title;
        _busySubtitle = subtitle;
      }
    });
  }

  bool get _hasAttentionAlert {
    final hasHostIssue = widget.controller.hosts.any(
      (h) => h.status == HostHealthStatus.unauthorized || h.status == HostHealthStatus.error,
    );
    final hasPrinterFault =
        widget.controller.printerHealth.values.any((h) => h.hasCriticalFault);
    final recentFailed = widget.controller.history.isNotEmpty &&
        widget.controller.history.first.isFailed;
    final unread = widget.controller.unreadNotificationCount > 0;
    return hasHostIssue || hasPrinterFault || recentFailed || unread;
  }
  List<PrinterDevice> discovered = [];
  List<PrintHost> discoveredHosts = [];
  StreamSubscription<dynamic>? _deepLinkSub;
  StreamSubscription<List<SharedFilePayload>>? _shareSub;
  StreamSubscription<LocalNetworkStatus>? _networkSub;
  Timer? _liveStatusTimer;
  List<SharedFilePayload>? _pendingSharedPayloads;
  bool _disposed = false;
  bool _liveSheetOpen = false;
  bool _didInitialStatusProbe = false;
  bool _didInitialAutoScan = false;
  bool _didInitialJobSync = false;
  DocumentService documents = DocumentService(enableShapedFallback: true);
  SelectedDocument? _cachedConvertedSource;
  Uint8List? _cachedConvertedPdfBytes;
  final AppUpdateService _updateService = AppUpdateService();
  final IppService ipp = IppService();
  final DiscoveryService discovery = DiscoveryService();
  final SmbService smb = SmbService();
  final SharedIntentService shareIntents = const SharedIntentService();
  late final JobQueueManager jobQueue = JobQueueManager(
    controller: widget.controller,
    smb: smb,
    ipp: ipp,
    onNotice: _notice,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerUpdate);
    _initDeepLinks();
    _initShareIntents();
    unawaited(_loadDocumentFonts());
    _initNetworkAndJobs();
    _maybeScheduleInitialStatusRefresh();
    _maybeScheduleInitialAutoDiscovery();
    unawaited(_checkUpdatesAndWhatsNew());
  }

  Future<void> _checkUpdatesAndWhatsNew() async {
    if (widget.controller.storage.isInMemory) return;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted || _disposed) return;

    final whatsNew = await _updateService.getPendingWhatsNew(isDesktop: false);
    if (whatsNew != null && mounted && !_disposed) {
      await showWhatsNewDialog(context, payload: whatsNew, isDesktop: false);
      await _updateService.markWhatsNewSeen();
      return;
    }

    final remote = await _updateService.checkForUpdate();
    if (remote != null && mounted && !_disposed) {
      await showUpdateAvailableDialog(
        context,
        release: remote,
        isDesktop: false,
        onLater: () => unawaited(_updateService.dismissRemoteVersion(remote)),
        onDownloadRequested: (_) => _notice(
          'Update link copied. Open it in your browser to install NitroQ v${remote.version}.',
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !widget.controller.storage.isInMemory &&
        mounted &&
        !_disposed) {
      if (widget.controller.printers.isNotEmpty) {
        unawaited(_refreshPrintersStatus());
      }
      unawaited(jobQueue.syncHostJobs());
      unawaited(jobQueue.tick());
    }
  }

  Future<void> _loadDocumentFonts() async {
    final loaded = await DocumentService.loadWithBundledFonts(
      enableShapedFallback: true,
    );
    if (!_disposed && mounted) {
      documents = loaded;
    }
  }

  void _initNetworkAndJobs() {
    if (widget.controller.storage.isInMemory) return;
    _liveStatusTimer?.cancel();
    _liveStatusTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted &&
          !_disposed &&
          widget.controller.loaded &&
          widget.controller.printers.isNotEmpty) {
        unawaited(_refreshPrintersStatus());
      }
    });
    if (Platform.isAndroid) {
      unawaited(widget.controller.localNotifications.requestPermission());
      try {
        _networkSub = const NetworkStatusService().changes.listen((net) {
          if (net.canReachLocalDevices && !_disposed && mounted) {
            unawaited(_refreshPrintersStatus());
            if (widget.controller.hosts.isNotEmpty) {
              unawaited(_scan(silent: true));
            }
            unawaited(jobQueue.tick());
            unawaited(jobQueue.syncHostJobs());
          }
        }, onError: (_) {});
      } catch (_) {}
    }
    if (widget.controller.loaded) {
      jobQueue.ensurePollingActive();
    }
  }

  void _maybeScheduleInitialStatusRefresh() {
    if (_didInitialStatusProbe ||
        widget.controller.storage.isInMemory ||
        !widget.controller.loaded ||
        widget.controller.printers.isEmpty) {
      return;
    }
    _didInitialStatusProbe = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        _refreshPrintersStatus();
      }
    });
  }

  void _maybeScheduleInitialAutoDiscovery() {
    if (_didInitialAutoScan ||
        widget.controller.storage.isInMemory ||
        !widget.controller.loaded) {
      return;
    }
    final needsScan = widget.controller.printers.isEmpty ||
        widget.controller.hosts.any((h) => !h.isOnline);
    if (!needsScan) return;
    _didInitialAutoScan = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        _scan(silent: true);
      }
    });
  }

  Future<void> _refreshPrintersStatus() async {
    await widget.controller.refreshPrinterStatuses(
      connector: smb.connector,
      ipp: ipp,
      smb: smb,
    );
  }

  void _initDeepLinks() {
    Future<void>.microtask(() async {
      try {
        final initial = await _deepLinkMethodChannel.invokeMethod<String>('getInitialLink');
        if (initial != null && initial.isNotEmpty && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _handleIncomingPairingLink(initial);
          });
          WidgetsBinding.instance.scheduleFrame();
        }
      } on MissingPluginException {
        // Non-Android or widget tests
      } catch (_) {}

      if (Platform.isAndroid) {
        try {
          _deepLinkSub = _deepLinkEventChannel.receiveBroadcastStream().listen((event) {
            if (event is String && event.isNotEmpty && mounted) {
              _handleIncomingPairingLink(event);
            }
          }, onError: (_) {});
        } on MissingPluginException {
          // Non-Android or widget tests
        } catch (_) {}
      }
    });
  }

  void _initShareIntents() {
    Future<void>.microtask(() async {
      final initial = await shareIntents.getInitialSharedFiles();
      if (initial.isNotEmpty && mounted) {
        await _handleSharedPayloads(initial);
      }

      _shareSub = shareIntents.sharedFilesStream().listen((payloads) {
        if (payloads.isNotEmpty && mounted) {
          _handleSharedPayloads(payloads);
        }
      }, onError: (_) {});
    });
  }

  Future<void> _handleSharedPayloads(List<SharedFilePayload> payloads) async {
    if (!widget.controller.loaded) {
      _pendingSharedPayloads = payloads;
      return;
    }
    try {
      final first = payloads.length == 1 ? payloads.first : null;
      if (first != null && first.sourceUrl != null && first.sourceUrl!.isNotEmpty) {
        _setBusy(
          true,
          title: 'Loading shared web page...',
          subtitle: first.subject ?? first.sourceUrl!,
        );
        try {
          final webDoc = await DocumentService.fetchWebPageAsDocument(
            first.sourceUrl!,
            title: first.subject,
          );
          try {
            await SharedIntentService.loadDocuments(payloads);
          } catch (_) {}
          if (!mounted) return;
          setState(() {
            selected = webDoc;
            tab = 0;
          });
          _notice('Loaded "${webDoc.name}" — choose print settings.');
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showPrintOptions();
          });
          return;
        } catch (e) {
          try {
            await SharedIntentService.loadDocuments(payloads);
          } catch (_) {}
          _notice(
            'Could not fetch page directly (${_errorText(e)}). In Chrome, tap Menu → Share → Print → NitroQ.',
          );
          return;
        } finally {
          if (mounted) _setBusy(false);
        }
      }

      final docs = await SharedIntentService.loadDocuments(payloads);
      if (docs.isEmpty || !mounted) return;

      SelectedDocument incoming;
      if (docs.length == 1) {
        incoming = docs.single;
      } else {
        final allImages = docs.every(
          (d) => d.extension == 'jpg' || d.extension == 'jpeg' || d.extension == 'png',
        );
        if (allImages) {
          incoming = SelectedDocument(
            name: '${docs.length} Shared Photos',
            bytes: docs.first.bytes,
            photoBatch: docs.map((d) => d.bytes).toList(growable: false),
          );
        } else {
          final mergedPdf = await documents.mergeDocumentsToPdf(docs);
          if (mergedPdf != null) {
            incoming = SelectedDocument(
              name: 'Shared_Documents_${docs.length}.pdf',
              bytes: mergedPdf,
            );
          } else {
            incoming = docs.first;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        selected = incoming;
        tab = 0;
      });

      if (first != null && first.isSystemPrint) {
        final paper = PrintPaperSize.values.firstWhere(
          (s) => s.apiValue == first.paperSize,
          orElse: () => PrintPaperSize.a4,
        );
        final sysOpts = PrintJobOptions(
          copies: first.copies,
          paperSize: paper,
          landscape: first.landscape,
        );
        final target = widget.controller.getPrinterById(first.targetPrinterId);
        if (target != null) {
          _notice('Printing "${incoming.name}" on ${target.name}...');
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _printToDevice(target, options: sysOpts);
          });
          return;
        }
        _notice('Loaded "${incoming.name}" — choose a printer.');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showPrintOptions(initialOptions: sysOpts);
        });
        return;
      }

      final warning = DocumentService.inspectDocumentWarning(incoming);
      if (warning != null) {
        _notice(warning);
      } else {
        _notice('Loaded "${incoming.name}" — choose print settings.');
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPrintOptions();
      });
    } catch (e) {
      _notice(_errorText(e));
    }
  }

  Future<void> _onHostPaired(PrintHost paired) async {
    final synced = await widget.controller.syncPrintersFromHost(paired);
    if (!mounted) return;
    if (synced.isNotEmpty) {
      _notice(
        synced.length == 1
            ? 'Connected to ${paired.name} • Ready: ${synced.first.name}'
            : 'Connected to ${paired.name} • Auto-added ${synced.length} printers!',
      );
      return;
    }
    _notice(
      'Paired with ${paired.name}. Found ${paired.discoveredPrinters.length} queue(s).',
    );
    _openPrintHosts(initialBrowseHost: paired);
  }

  Future<void> _handleIncomingPairingLink(String rawLink) async {
    final paired = await HostPairingHelper.handlePairingLink(
      context,
      controller: widget.controller,
      rawLink: rawLink,
      connector: smb.connector,
    );
    if (paired == null || !mounted) return;
    await _onHostPaired(paired);
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    setState(() {});
    _maybeScheduleInitialStatusRefresh();
    _maybeScheduleInitialAutoDiscovery();
    if (!_didInitialJobSync &&
        !widget.controller.storage.isInMemory &&
        widget.controller.loaded) {
      _didInitialJobSync = true;
      jobQueue.ensurePollingActive();
      unawaited(jobQueue.syncHostJobs());
      unawaited(jobQueue.tick());
    }
    final pendingShare = _pendingSharedPayloads;
    if (widget.controller.loaded && pendingShare != null) {
      _pendingSharedPayloads = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSharedPayloads(pendingShare);
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _liveStatusTimer?.cancel();
    jobQueue.dispose();
    _networkSub?.cancel();
    _deepLinkSub?.cancel();
    _shareSub?.cancel();
    widget.controller.removeListener(_onControllerUpdate);
    super.dispose();
  }

  void _switchTab(int index) {
    if (tab == index) return;
    setState(() => tab = index);
  }


  void _openPrintHosts({PrintHost? initialBrowseHost}) {
    AppRoute.push<void>(
      context,
      PrintHostsScreen(
        controller: widget.controller,
        initialBrowseHost: initialBrowseHost,
        onPrintDocument: _openSharedDocumentForPrint,
      ),
    );
  }

  Future<void> _openSharedDocumentForPrint(SelectedDocument doc) async {
    if (!mounted) return;
    setState(() => selected = doc);
    _showPrintOptions();
  }

  Future<void> _openSharedDocumentForPreview(SelectedDocument doc) async {
    if (!mounted) return;
    setState(() => selected = doc);
    await _preview();
  }

  void _openSharedFiles({PrintHost? initialHost}) {
    AppRoute.push<void>(
      context,
      HostFilesScreen(
        controller: widget.controller,
        initialHost: initialHost,
        onPrintDocument: _openSharedDocumentForPrint,
        onPreviewDocument: _openSharedDocumentForPreview,
      ),
    );
  }

  Future<void> _scanHostQrCode() async {
    final paired = await HostPairingHelper.scanAndPairWithCamera(
      context,
      controller: widget.controller,
      connector: smb.connector,
    );
    if (paired == null || !mounted) return;
    await _onHostPaired(paired);
  }

  Future<PrinterDevice> _resolveEffectivePrinter(PrinterDevice device) async {
    final host = widget.controller.getHostForPrinter(device);
    String? token = device.authToken;
    if ((token == null || token.isEmpty) && host != null) {
      token = await widget.controller.getHostAuthToken(host.id);
      if (token == null || token.isEmpty) {
        token = host.authToken;
      }
    }
    final secure = host?.secure ?? device.connectorSecure;
    final fingerprint = (host?.certificateSha256.isNotEmpty ?? false)
        ? host!.certificateSha256
        : device.connectorCertificateSha256;
    return device.copyWith(
      hostId: device.hostId ?? host?.id,
      authToken: token,
      connectorSecure: secure,
      connectorCertificateSha256: fingerprint,
    );
  }

  Future<void> _pickFile() async {
    try {
      final document = await documents.choose();
      if (document == null) return;
      setState(() => selected = document);
      final warning = DocumentService.inspectDocumentWarning(document);
      if (warning != null) {
        _notice(warning);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPrintOptions();
      });
    } catch (e) {
      _notice(_errorText(e));
    }
  }

  Future<void> _pickPhotos() async {
    try {
      final document = await documents.chooseMultiplePhotos();
      if (document == null) return;
      setState(() => selected = document);
      if (document.isPhotoBatch) {
        _notice('Loaded ${document.photoBatch.length} photos — pick 1, 2, or 4 per page.');
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPrintOptions();
      });
    } catch (e) {
      _notice(_errorText(e));
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    showNitroToast(context, message);
  }

  String _errorText(Object e) =>
      e.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '');

  Future<Uint8List?> _tryConvertOfficeViaPairedPc(SelectedDocument doc) async {
    const convertibleExts = {'doc', 'docx', 'rtf'};
    if (doc.isPhotoBatch ||
        !convertibleExts.contains(doc.extension) ||
        doc.bytes.isEmpty ||
        doc.bytes.length > 35 * 1024 * 1024) {
      return null;
    }
    if (identical(_cachedConvertedSource, doc) &&
        _cachedConvertedPdfBytes != null) {
      return _cachedConvertedPdfBytes;
    }

    final candidates = widget.controller.hosts
        .where((h) =>
            h.isOnline && h.officeConversionAvailable && !h.isBlocked)
        .toList();
    if (candidates.isEmpty) return null;

    final preferredHostId = widget.controller.defaultPrinter?.hostId;
    if (preferredHostId != null) {
      candidates.sort((a, b) {
        if (a.id == preferredHostId) return -1;
        if (b.id == preferredHostId) return 1;
        return 0;
      });
    }

    for (final host in candidates) {
      var token = await widget.controller.getHostAuthToken(host.id);
      if (token == null || token.isEmpty) token = host.authToken;
      if (token.isEmpty) continue;

      final pdf = await smb.connector.convertDocumentToPdf(
        host.host,
        host.port,
        documentBytes: doc.bytes,
        fileName: doc.name,
        authToken: token,
        deviceId: host.deviceId,
        secure: host.secure,
        certificateSha256: host.certificateSha256,
      );
      if (pdf != null && pdf.length >= 5) {
        _cachedConvertedSource = doc;
        _cachedConvertedPdfBytes = pdf;
        return pdf;
      }
    }
    return null;
  }

  Future<PreparedPdfResult?> _preparePdf({
    PrintJobOptions options = const PrintJobOptions(),
    bool forPreview = false,
    bool showOverlay = true,
    ValueChanged<String>? onError,
  }) async {
    if (selected == null) {
      const msg = 'Choose a document first.';
      if (onError != null) {
        onError(msg);
      } else {
        _notice(msg);
      }
      return null;
    }
    try {
      if (showOverlay) {
        _setBusy(
          true,
          title: 'Preparing Document...',
          subtitle: 'Applying print settings for "${selected!.name}".',
        );
      }
      // For flowable Word/RTF files printed in Landscape, use DocumentService's
      // native landscape reflow so tables and paragraphs fill the wide sheet
      // instead of shrinking a PC-converted Portrait PDF.
      if (!options.landscape) {
        final pcConverted = await _tryConvertOfficeViaPairedPc(selected!);
        if (pcConverted != null) {
          return await documents.preparePdf(
            SelectedDocument(name: '${selected!.name}.pdf', bytes: pcConverted),
            options: options,
            forPreview: forPreview,
          );
        }
      }
      return await documents.preparePdf(
        selected!,
        options: options,
        forPreview: forPreview,
      );
    } catch (e) {
      final msg = _errorText(e);
      if (onError != null) {
        onError(msg);
      } else {
        _notice(msg);
      }
      return null;
    } finally {
      if (showOverlay && mounted) _setBusy(false);
    }
  }

  Future<String?> _preview({
    PrintJobOptions options = const PrintJobOptions(),
    bool showOverlay = true,
    bool fromOptionsSheet = false,
    ValueChanged<PrintJobOptions>? onOptionsUpdated,
  }) async {
    final doc = selected;
    String? prepError;
    final prepared = await _preparePdf(
      options: options,
      forPreview: true,
      showOverlay: showOverlay,
      onError: showOverlay ? null : (msg) => prepError = msg,
    );
    if (prepared == null) {
      return prepError ?? 'Unable to prepare document preview.';
    }
    if (doc == null || !mounted) return null;
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    List<ExcelSheetData>? spreadsheetSheets;
    try {
      spreadsheetSheets = DocumentService.extractSpreadsheetSheets(doc);
    } catch (_) {
      spreadsheetSheets = null;
    }

    await AppRoute.push<void>(
      context,
      PrintPreviewScreen(
        documentName: doc.name,
        optionsSummary: options.summary,
        pdfBytes: prepared.bytes,
        pageFormat: pageFormat,
        initialOptions: options,
        spreadsheetSheets: spreadsheetSheets,
        onRebuildPdf: (nextOptions) async {
          final rebuilt = await _preparePdf(
            options: nextOptions,
            forPreview: true,
            showOverlay: false,
            onError: (msg) => throw FormatException(msg),
          );
          if (rebuilt == null) {
            throw const FormatException('Unable to rebuild preview.');
          }
          return rebuilt;
        },
        onOptionsChanged: onOptionsUpdated,
        onPrintWithNitroQ: (currentOptions) async {
          onOptionsUpdated?.call(currentOptions);
          if (!mounted) return;
          Navigator.of(context).pop();
          if (!fromOptionsSheet) {
            _showPrintOptions(initialOptions: currentOptions);
          }
        },
      ),
    );
    return null;
  }

  Future<void> _systemPrint({
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final doc = selected;
    final prepared = await _preparePdf(options: options);
    if (prepared == null || doc == null) return;
    try {
      final accepted = await Printing.layoutPdf(
        name: doc.name,
        format: options.paperSize.pdfPageFormat(landscape: options.landscape),
        onLayout: (format) async => prepared.bytes,
      );
      await _history(
        doc.name,
        'Android print service',
        accepted ? 'Handed to Android' : 'Cancelled',
        accepted
            ? 'Sent to Android (${options.summary}); paper output is not independently verified.'
            : 'User cancelled the print dialog.',
      );
      _notice(accepted ? 'Sent to Android print service.' : 'Printing cancelled.');
    } catch (e) {
      await _history(doc.name, 'Android print service', 'Failed', _errorText(e));
      _notice(_errorText(e));
    }
  }

  Future<void> _openLivePrintSheet({String? initialJobId}) async {
    if (!mounted || _liveSheetOpen) return;
    _liveSheetOpen = true;
    try {
      await AppModal.showGlassBottomSheet<void>(
        context: context,
        builder: (_) => LivePrintSheet(
          controller: widget.controller,
          initialJobId: initialJobId,
          onPauseJob: (record) async {
            final res = await jobQueue.pauseJob(record);
            _notice(res.message);
          },
          onResumeJob: (record) async {
            final res = await jobQueue.resumeJob(record);
            _notice(res.message);
          },
          onCancelJob: (record) async {
            final res = await jobQueue.cancelJob(record);
            _notice(res.message);
          },
          onOpenHistory: () => _switchTab(2),
        ),
      );
    } finally {
      _liveSheetOpen = false;
    }
  }

  Future<void> _ippPrint(
    PrinterDevice device, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final doc = selected;
    final prepared = await _preparePdf(options: options);
    if (prepared == null || doc == null) return;
    final ippOptions =
        (prepared.pageRangeAppliedInPdf || prepared.layoutAppliedInPdf)
            ? options.copyWith(
                pageRange: prepared.pageRangeAppliedInPdf ? '' : options.pageRange,
                landscape:
                    prepared.layoutAppliedInPdf ? false : options.landscape,
              )
            : options;
    PrintRecord? record;
    try {
      _setBusy(
        true,
        title: 'Sending to Printer...',
        subtitle: 'Submitting "${doc.name}" to ${device.name} over Wi-Fi IPP.',
      );
      record = await jobQueue.submitJob(
        device: device,
        pdfBytes: prepared.bytes,
        fileName: doc.name,
        options: options,
        wireOptions: ippOptions,
        pageCount: prepared.pageCount,
      );
    } finally {
      if (mounted) _setBusy(false);
    }
    if (!mounted) return;
    if (record.isFailed) {
      _notice(UserFriendlyMessage.formatError(record.errorMessage));
    } else {
      unawaited(_openLivePrintSheet(initialJobId: record.id));
    }
  }

  Future<void> _smbPrint(
    PrinterDevice device, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final doc = selected;
    final prepared = await _preparePdf(options: options);
    if (prepared == null || doc == null) return;
    final connectorOptions = prepared.pageRangeAppliedInPdf
        ? options.copyWith(pageRange: '')
        : options;
    PrintRecord? record;
    try {
      _setBusy(
        true,
        title: options.isScheduledInFuture
            ? 'Scheduling on Windows...'
            : 'Sending to Windows PC...',
        subtitle: options.isScheduledInFuture
            ? 'Saving "${doc.name}" to ${device.name} schedule.'
            : 'Spooling "${doc.name}" to ${device.name}.',
      );
      record = await jobQueue.submitJob(
        device: device,
        pdfBytes: prepared.bytes,
        fileName: doc.name,
        options: connectorOptions,
        pageCount: prepared.pageCount,
      );
    } finally {
      if (mounted) _setBusy(false);
    }
    if (!mounted) return;
    if (record.isFailed) {
      _notice(UserFriendlyMessage.formatError(record.errorMessage));
    } else {
      unawaited(_openLivePrintSheet(initialJobId: record.id));
    }
  }

  Future<void> _printToDevice(
    PrinterDevice device, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (device.isIpp) {
      await _ippPrint(device, options: options);
    } else {
      await _smbPrint(device, options: options);
    }
  }

  Future<void> _printTestPage(PrinterDevice device) async {
    PrintRecord? record;
    try {
      _setBusy(
        true,
        title: 'Sending Test Page...',
        subtitle: 'Generating test sheet for ${device.name}.',
      );
      final docBytes = await smb.connector.generateTestPage(
        printerName: device.name,
        host: device.host,
        connectionType: device.isIpp
            ? 'Direct IPP Network'
            : (device.useConnector
                ? 'Windows Print Connector (Host Driver)'
                : 'Windows Shared Printer (SMB 2/3)'),
      );
      record = await jobQueue.submitJob(
        device: device,
        pdfBytes: docBytes,
        fileName: 'Test Page',
        options: const PrintJobOptions(),
        pageCount: 1,
      );
    } catch (e) {
      final friendly = UserFriendlyMessage.formatError(_errorText(e));
      await _history('Test Page', device.name, 'Failed', friendly);
      _notice('Test print failed: $friendly');
    } finally {
      if (mounted) _setBusy(false);
    }
    if (!mounted || record == null) return;
    if (record.isFailed) {
      _notice(UserFriendlyMessage.formatError(record.errorMessage));
    } else {
      unawaited(_openLivePrintSheet(initialJobId: record.id));
    }
  }

  Future<String> _history(
    String file,
    String destination,
    String status,
    String details,
  ) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    await widget.controller.addRecord(PrintRecord(
      id: id,
      fileName: file,
      destination: destination,
      date: DateTime.now(),
      status: status,
      details: details,
    ));
    return id;
  }

  void _showPrintOptions({PrintJobOptions? initialOptions}) {
    if (selected == null) {
      _notice('Choose a document first.');
      return;
    }

    final syncNotifier = ValueNotifier<PrintJobOptions?>(null);
    AppModal.showGlassBottomSheet<void>(
      context: context,
      builder: (_) => AnimatedBuilder(
        animation: widget.controller,
        builder: (_, __) {
          final ranking = widget.controller.rankPrintersForDocument(
            options: initialOptions ?? const PrintJobOptions(),
          );
          return PrintOptionsSheet(
            document: selected!,
            printers: widget.controller.printers,
            defaultPrinterId: widget.controller.defaultPrinterId,
            initialOptions: initialOptions,
            presets: widget.controller.presets,
            printerHealth: widget.controller.printerHealth,
            printerOnlineStatus: widget.controller.printerOnlineStatus,
            recommendedPrinterId: ranking.recommendedId,
            onSavePreset: widget.controller.savePreset,
            onDeletePreset: widget.controller.deletePreset,
            externalOptionsSync: syncNotifier,
            onPreview: (options) => _preview(
              options: options,
              showOverlay: false,
              fromOptionsSheet: true,
              onOptionsUpdated: (next) => syncNotifier.value = next,
            ),
            onSelectSystem: (options) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _systemPrint(options: options);
              });
            },
            onSelectPrinter: (printer, options) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _printToDevice(printer, options: options);
              });
            },
          );
        },
      ),
    ).whenComplete(syncNotifier.dispose);
  }

  Future<void> _handleReprintJob(
    PrintRecord record, {
    bool editSettings = false,
  }) async {
    final payload = await jobQueue.prepareReprint(record);
    if (!mounted) return;

    if (payload == null) {
      final pickAgain = await AppModal.showSmoothDialog<bool>(
        context: context,
        builder: (_) => AppConfirmDialog(
          title: 'File not cached',
          message:
              '"${record.fileName}" is no longer stored on this phone. Would you like to pick the file again using the same settings?',
          confirmLabel: 'Pick File',
        ),
      );
      if (pickAgain == true && mounted) {
        try {
          final document = await documents.choose();
          if (document == null || !mounted) return;
          setState(() => selected = document);
          _showPrintOptions(
            initialOptions: record.options.copyWith(clearScheduledAt: true),
          );
        } catch (e) {
          _notice(UserFriendlyMessage.formatError(_errorText(e)));
        }
      }
      return;
    }

    if (editSettings) {
      setState(() {
        selected = SelectedDocument(
          name: record.fileName,
          bytes: payload.pdfBytes,
        );
      });
      _showPrintOptions(initialOptions: payload.options);
      return;
    }

    final targetPrinter = widget.controller.getPrinterById(record.printerId) ??
        widget.controller.printers
            .where((p) => p.name == record.destination)
            .firstOrNull;
    if (targetPrinter == null) {
      setState(() {
        selected = SelectedDocument(
          name: record.fileName,
          bytes: payload.pdfBytes,
        );
      });
      _notice('Previous printer is no longer saved. Pick a printer to continue.');
      _showPrintOptions(initialOptions: payload.options);
      return;
    }

    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Reprint document?',
        message:
            'Print "${record.fileName}" on "${targetPrinter.name}"?\n\n${payload.options.summary}',
        confirmLabel: 'Reprint',
      ),
    );
    if (confirmed != true || !mounted) return;

    PrintRecord? updated;
    _setBusy(
      true,
      title: 'Reprinting...',
      subtitle: 'Sending "${record.fileName}" to ${targetPrinter.name}.',
    );
    try {
      final wireOpts = (targetPrinter.isIpp &&
              record.pageCount > 0 &&
              (payload.options.landscape || !payload.options.isAllPages))
          ? payload.options.copyWith(landscape: false, pageRange: '')
          : null;
      updated = await jobQueue.submitJob(
        device: targetPrinter,
        pdfBytes: payload.pdfBytes,
        fileName: record.fileName,
        options: payload.options,
        wireOptions: wireOpts,
        pageCount: record.pageCount,
      );
    } finally {
      if (mounted) _setBusy(false);
    }
    if (!mounted) return;
    if (updated.isFailed) {
      _notice(UserFriendlyMessage.formatError(updated.errorMessage));
    } else {
      unawaited(_openLivePrintSheet(initialJobId: updated.id));
    }
  }

  Future<void> _scan({bool silent = false}) async {
    if (discovering) return;
    setState(() => discovering = true);
    try {
      List<PrinterDevice> ippResult = [];
      List<PrintHost> winResult = [];
      String? connectorError;

      await Future.wait([
        discovery.scan().then((value) {
          ippResult = value;
        }).catchError((_) {}),
        smb.connector.discoverLocalConnectors().then((value) {
          winResult = value;
        }).catchError((Object e) {
          connectorError = _errorText(e);
        }),
      ]);

      final winHealed = winResult.isNotEmpty
          ? await widget.controller.reconcileDiscoveredHosts(winResult)
          : 0;
      final ippHealed = ippResult.isNotEmpty
          ? await widget.controller.reconcileDiscoveredIppPrinters(ippResult)
          : 0;
      final healed = winHealed + ippHealed;
      if (healed > 0 && mounted) {
        unawaited(_refreshPrintersStatus());
      }

      if (!mounted) return;
      setState(() {
        discovered = ippResult;
        discoveredHosts = winResult;
      });
      if (healed > 0) {
        _notice('Updated network address for $healed connection(s) automatically.');
      } else if (!silent) {
        if (winResult.isEmpty && ippResult.isEmpty) {
          _notice(connectorError ??
              'No Wi-Fi printers or Windows PCs found. Make sure both devices are on the same Wi-Fi.');
        } else {
          _notice(
            'Found ${winResult.length} Windows PC(s) and ${ippResult.length} IPP printer(s).',
          );
        }
      }
    } catch (e) {
      if (!silent) _notice('Discovery failed: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => discovering = false);
    }
  }

  Future<void> _quickSaveDiscoveredIpp(PrinterDevice printer) async {
    final saved = printer.copyWith(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
    );
    await widget.controller.savePrinter(saved);
    if (!mounted) return;
    unawaited(_refreshPrintersStatus());
    _notice('Saved ${saved.name} • Ready to print.');
  }

  Future<void> _checkPrinter(PrinterDevice device) async {
    _notice('Checking connection to ${device.name}...');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    try {
      if (device.isIpp) {
        final capability = await ipp.probe(device);
        final health = capability.toLiveHealth();
        final capsSummary = capability.toPrinterCapabilities().summaryLine;
        if (!mounted) return;
        await AppModal.showSmoothDialog<void>(
          context: context,
          builder: (ctx) => AppGlassDialog(
            title: capability.displayName.isNotEmpty
                ? capability.displayName
                : device.name,
            subtitle: health.hasCriticalFault
                ? health.primaryAlertMessage
                : 'IPP Network Diagnostics',
            icon: health.hasCriticalFault
                ? Icons.warning_amber_rounded
                : Icons.check_circle_rounded,
            iconWidget: MobileHostClayIcon(
              kind: health.hasCriticalFault
                  ? MobileHostIconKind.toastWarning
                  : MobileHostIconKind.toastSuccess,
              size: 26,
            ),
            accentColor:
                health.hasCriticalFault ? AppColors.warning : AppColors.success,
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlassTile(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _diagRow('Protocol', 'IPP/1.1'),
                        _diagRow('Status', '${health.statusLabel}${health.activeJobs > 0 ? ' • ${health.activeJobs} active' : ''}'),
                        if (capsSummary.isNotEmpty)
                          _diagRow('Capabilities', capsSummary),
                        _diagRow(
                          'PDF Support',
                          capability.acceptsPdf ? 'Supported (Direct)' : 'Not Advertised',
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Formats: ${capability.supportedFormats.join(', ')}',
                          style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (health.supplies.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildSupplyDiagTile(health.supplies, colors),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text(
                      'Ink & toner levels: Not reported by printer.',
                      style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                    ),
                  ],
                  if (health.faultMessages.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildFaultBannerTile(health.faultMessages.join(' • '), isDark),
                  ],
                ],
              ),
            ),
            actions: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _printTestPage(device);
                      });
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    icon: const MobileButtonClayBadge(
                      child: MobilePrinterClayIcon(
                        kind: MobilePrinterIconKind.printerDeviceIpp,
                        size: 14,
                      ),
                    ),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Print Test Page',
                        maxLines: 1,
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        final effective = await _resolveEffectivePrinter(device);
        final result = await smb.testConnection(effective);
        final liveStatus = effective.useConnector
            ? await smb.connector.checkStatus(
                effective.host,
                effective.connectorPort,
                printerName: effective.shareName.isNotEmpty
                    ? effective.shareName
                    : effective.name,
                authToken: effective.authToken,
                secure: effective.connectorSecure,
                certificateSha256: effective.connectorCertificateSha256,
              )
            : null;
        final health = liveStatus?.liveHealth ??
            widget.controller.printerHealth[device.id];
        final caps = health?.capabilities ?? device.capabilities;
        if (!mounted) return;

        final lines = result.statusMessage.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
        final headline = lines.isNotEmpty ? lines[0] : (result.isReachable ? 'Connection Verified' : 'Connection Failed');
        final note = lines.firstWhere((l) => l.startsWith('Note:'), orElse: () => '');

        await AppModal.showSmoothDialog<void>(
          context: context,
          builder: (ctx) => AppGlassDialog(
            title: effective.name,
            subtitle: result.isReachable
                ? (health?.hasCriticalFault == true
                    ? health!.primaryAlertMessage!
                    : 'Connection Verified')
                : 'Connection Failed',
            icon: !result.isReachable
                ? Icons.error_outline_rounded
                : (health?.hasCriticalFault == true
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_rounded),
            iconWidget: MobileHostClayIcon(
              kind: !result.isReachable
                  ? MobileHostIconKind.toastError
                  : (health?.hasCriticalFault == true
                      ? MobileHostIconKind.toastWarning
                      : MobileHostIconKind.toastSuccess),
              size: 26,
            ),
            accentColor: !result.isReachable
                ? AppColors.danger
                : (health?.hasCriticalFault == true
                    ? AppColors.warning
                    : AppColors.success),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlassTile(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _diagRow('Host PC', device.host),
                        _diagRow(
                          'Share Name',
                          device.shareName.isNotEmpty
                              ? device.shareName
                              : device.name,
                        ),
                        _diagRow(
                          'Mode',
                          device.useConnector
                              ? 'Windows Print Connector'
                              : 'Direct SMB2/3 Spooler',
                        ),
                        if (health != null)
                          _diagRow(
                            'Status',
                            '${health.statusLabel}${health.activeJobs > 0 ? ' • ${health.activeJobs} active' : ''}',
                          ),
                        if (caps != null && caps.summaryLine.isNotEmpty)
                          _diagRow('Capabilities', caps.summaryLine),
                        if (result.dialect != null)
                          _diagRow('Dialect', result.dialect!),
                      ],
                    ),
                  ),
                  if (health != null && health.supplies.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildSupplyDiagTile(health.supplies, colors),
                  ] else if (device.useConnector) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Ink & toner: ${health?.isNoToner == true ? 'Empty' : (health?.isTonerLow == true ? 'Low' : 'Exact % not reported by USB/GDI driver')}',
                      style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                    ),
                  ],
                  if (health?.hasCriticalFault == true) ...[
                    const SizedBox(height: 8),
                    _buildFaultBannerTile(health!.primaryAlertMessage!, isDark),
                  ],
                  const SizedBox(height: 10),
                  AppGlassTile(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    borderRadius: 14,
                    tintColor: (result.isReachable
                            ? AppColors.success
                            : AppColors.danger)
                        .withValues(alpha: isDark ? 0.14 : 0.08),
                    borderColor: (result.isReachable
                            ? AppColors.success
                            : AppColors.danger)
                        .withValues(alpha: 0.30),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          result.isReachable
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          color: result.isReachable
                              ? AppColors.success
                              : AppColors.danger,
                          size: 17,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            headline,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                              color: result.isReachable
                                  ? (isDark
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF065F46))
                                  : (isDark
                                      ? const Color(0xFFF87171)
                                      : const Color(0xFF991B1B)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    AppGlassTile(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      borderRadius: 14,
                      tintColor: AppColors.warning
                          .withValues(alpha: isDark ? 0.14 : 0.10),
                      borderColor: AppColors.warning.withValues(alpha: 0.30),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.lightbulb_outline_rounded,
                            color: AppColors.warning,
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              note.replaceFirst('Note: ', ''),
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.35,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF854D0E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                if (result.isReachable) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _printTestPage(device);
                        });
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      icon: const MobileButtonClayBadge(
                        child: MobilePrinterClayIcon(
                          kind: MobilePrinterIconKind.printerDeviceWindows,
                          size: 14,
                        ),
                      ),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Print Test Page',
                          maxLines: 1,
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }
    } catch (e) {
      _notice('Connection test failed: ${_errorText(e)}');
    }
  }

  static Widget _buildSupplyDiagTile(
    List<SupplyLevel> supplies,
    ColorScheme colors,
  ) {
    return AppGlassTile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INK & TONER LEVELS',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          for (final s in supplies) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  s.levelPercent != null
                      ? '${s.levelPercent}%'
                      : (s.stateNote ?? 'Status unknown'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: s.isEmpty
                        ? AppColors.danger
                        : (s.isLow ? AppColors.warning : colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            if (s.levelPercent != null) ...[
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  value: (s.levelPercent!.clamp(0, 100)) / 100.0,
                  color: s.isEmpty
                      ? AppColors.danger
                      : (s.isLow ? AppColors.warning : AppColors.brand),
                  backgroundColor: colors.outlineVariant.withValues(alpha: 0.25),
                ),
              ),
            ],
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  static Widget _buildFaultBannerTile(String message, bool isDark) {
    return AppGlassTile(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      borderRadius: 14,
      tintColor: AppColors.warning.withValues(alpha: isDark ? 0.16 : 0.10),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editPrinter({PrinterDevice? current}) async {
    final saved = await AppRoute.push<bool>(
      context,
      EditIppPrinterScreen(
        controller: widget.controller,
        current: current,
      ),
    );
    if (saved == true && mounted) {
      _notice(current == null
          ? 'IPP printer added. Tap Test connection to verify.'
          : 'IPP printer updated successfully.');
    }
  }

  Future<void> _editWindowsPrinter({PrinterDevice? current}) async {
    final saved = await AppRoute.push<bool>(
      context,
      EditWindowsPrinterScreen(
        controller: widget.controller,
        current: current,
      ),
    );
    if (saved == true && mounted) {
      _notice(current == null
          ? 'Windows printer added successfully.'
          : 'Windows printer updated successfully.');
    }
  }

  Future<void> _deletePrinter(PrinterDevice p) async {
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Remove printer?',
        message: 'Remove "${p.name}" from saved printers?',
        confirmLabel: 'Remove',
        isDestructive: true,
      ),
    );
    if (confirmed == true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await widget.controller.removePrinter(p.id);
        _notice('Removed "${p.name}".');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.loaded) {
      final colors = Theme.of(context).colorScheme;
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/logos/nitroq_logo_starting.png',
                  width: 108,
                  height: 108,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 16),
              const PrinterPulseLoader(size: 40),
              const SizedBox(height: 12),
              Text(
                'Loading saved printers & hosts...',
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        Scaffold(
          extendBody: true,
          appBar: AppBar(
            toolbarHeight: 68,
            backgroundColor: Colors.transparent,
            titleSpacing: 18,
            title: Container(
              padding: isDark
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
                  : EdgeInsets.zero,
              decoration: isDark
                  ? BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(12),
                    )
                  : null,
              child: Image.asset(
                'assets/logos/nitroq_logo_inside.png',
                height: isDark ? 24 : 30,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                semanticLabel: 'NitroQ',
                errorBuilder: (_, __, ___) => const Text(
                  'NitroQ',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: 'Notifications',
                  child: _MobileCircleHeaderButton(
                    isDark: isDark,
                    onTap: _showNotifications,
                    child: MobileHeaderClayIcon(
                      kind: MobileHeaderIconKind.notifications,
                      size: 24,
                      hasAlert: _hasAttentionAlert,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Tooltip(
                  message: 'Settings',
                  child: _MobileCircleHeaderButton(
                    isDark: isDark,
                    onTap: () => _switchTab(3),
                    child: const MobileHeaderClayIcon(
                      kind: MobileHeaderIconKind.settings,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ],
          ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 165),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: RepaintBoundary(
            key: ValueKey<int>(tab),
            child: switch (tab) {
              0 => HomeTab(
                  controller: widget.controller,
                  selected: selected,
                  busy: busy,
                  onRefreshStatuses: _refreshPrintersStatus,
                  onPickFile: _pickFile,
                  onPickPhotos: _pickPhotos,
                  onClearSelected: () => setState(() => selected = null),
                  onPreview: _preview,
                  onShowPrintOptions: _showPrintOptions,
                  onSwitchTab: _switchTab,
                  onDiscoverScan: _scan,
                  onAddWindowsPrinter: () => _editWindowsPrinter(),
                  onEditPrinter: (p) => p.isIpp
                      ? _editPrinter(current: p)
                      : _editWindowsPrinter(current: p),
                  onPrintTestPage: _printTestPage,
                  onDeletePrinter: _deletePrinter,
                  onOpenSharedFiles: _openSharedFiles,
                  onScanQr: _scanHostQrCode,
                  onPauseJob: (record) async {
                    final res = await jobQueue.pauseJob(record);
                    _notice(res.message);
                  },
                  onResumeJob: (record) async {
                    final res = await jobQueue.resumeJob(record);
                    _notice(res.message);
                  },
                  onOpenLiveSheet: (jobId) =>
                      _openLivePrintSheet(initialJobId: jobId),
                ),
              1 => PrintersTab(
                  controller: widget.controller,
                  selected: selected,
                  discovering: discovering,
                  discoveredHosts: discoveredHosts,
                  discoveredPrinters: discovered,
                  onRefreshStatuses: _refreshPrintersStatus,
                  onScanQr: _scanHostQrCode,
                  onScanNetwork: _scan,
                  onOpenPrintHosts: _openPrintHosts,
                  onAddWindowsPrinter: () => _editWindowsPrinter(),
                  onAddIppPrinter: () => _editPrinter(),
                  onEditPrinter: (p) => p.isIpp
                      ? _editPrinter(current: p)
                      : _editWindowsPrinter(current: p),
                  onCheckPrinter: _checkPrinter,
                  onPrintTestPage: _printTestPage,
                  onPrintToDevice: _printToDevice,
                  onDeletePrinter: _deletePrinter,
                  onPairDiscoveredHost: (h) async {
                    final paired = await HostPairingHelper.showPairDialog(
                      context,
                      controller: widget.controller,
                      initialHost: h,
                      connector: smb.connector,
                    );
                    if (paired != null && mounted) {
                      await _onHostPaired(paired);
                    }
                  },
                  onSaveDiscoveredIpp: _quickSaveDiscoveredIpp,
                ),
              2 => HistoryTab(
                  controller: widget.controller,
                  onRefreshJobs: () async {
                    await jobQueue.syncHostJobs();
                    await jobQueue.tick();
                  },
                  onPauseJob: (record) async {
                    final res = await jobQueue.pauseJob(record);
                    _notice(res.message);
                  },
                  onResumeJob: (record) async {
                    final res = await jobQueue.resumeJob(record);
                    _notice(res.message);
                  },
                  onCancelJob: (record) async {
                    final res = await jobQueue.cancelJob(record);
                    _notice(res.message);
                  },
                  onReprintJob: _handleReprintJob,
                ),
              _ => SettingsTab(
                  controller: widget.controller,
                  onOpenPrintHosts: _openPrintHosts,
                ),
            },
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiveQueueMiniBar(
              controller: widget.controller,
              onTap: () => _openLivePrintSheet(),
            ),
            _NitroFloatingBottomNav(
              selectedIndex: tab,
              isDark: isDark,
              onSelectTab: _switchTab,
              onCenterAddTap: () {
                if (busy) return;
                if (selected != null) {
                  _showPrintOptions();
                } else {
                  _pickFile();
                }
              },
            ),
          ],
        ),
      ),
    ),
        PrintingProgressOverlay(
          visible: busy,
          title: _busyTitle,
          subtitle: _busySubtitle,
        ),
      ],
    );
  }

  void _showNotifications() {
    final colors = Theme.of(context).colorScheme;
    final printers = widget.controller.printers;
    final hosts = widget.controller.hosts;
    final onlineHosts = hosts.where((h) => h.status == HostHealthStatus.online).length;
    final authIssues = hosts.where((h) => h.status == HostHealthStatus.unauthorized).toList();
    final errorHosts = hosts.where((h) => h.status == HostHealthStatus.error).toList();
    final defaultPrinter = widget.controller.defaultPrinter;
    final printerFaults = <({PrinterDevice printer, PrinterLiveHealth health})>[
      for (final p in printers)
        if (widget.controller.printerHealth[p.id]?.hasWarning == true)
          (printer: p, health: widget.controller.printerHealth[p.id]!),
    ];
    final alerts = widget.controller.notifications.take(10).toList();
    unawaited(widget.controller.markAllNotificationsRead());

    AppModal.showGlassBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: AppColors.cardBorder(
                          Theme.of(ctx).brightness == Brightness.dark,
                        ),
                        width: 0.85,
                      ),
                    ),
                    child: const Center(
                      child: MobileHostClayIcon(
                        kind: MobileHostIconKind.notificationBell,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'System & Printer Status',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (alerts.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        widget.controller.clearNotifications();
                        Navigator.pop(ctx);
                      },
                      child: const Text('Clear'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (printerFaults.isNotEmpty) ...[
                for (final entry in printerFaults) ...[
                  _notificationTile(
                    ctx,
                    iconWidget: MobileHostClayIcon(
                      kind: entry.health.hasCriticalFault
                          ? MobileHostIconKind.toastError
                          : MobileHostIconKind.toastWarning,
                      size: 26,
                    ),
                    accentColor: entry.health.hasCriticalFault
                        ? AppColors.danger
                        : AppColors.warning,
                    title: entry.printer.name,
                    subtitle: entry.health.primaryAlertMessage ??
                        entry.health.statusLabel,
                    badge: 'Alert',
                    colors: colors,
                  ),
                  const SizedBox(height: 9),
                ],
              ],
              if (alerts.isNotEmpty) ...[
                for (final alert in alerts) ...[
                  _notificationTile(
                    ctx,
                    iconWidget: MobileHostClayIcon(
                      kind: switch (alert.severity) {
                        JobAlertSeverity.success =>
                          MobileHostIconKind.toastSuccess,
                        JobAlertSeverity.warning =>
                          MobileHostIconKind.toastWarning,
                        JobAlertSeverity.error => MobileHostIconKind.toastError,
                        JobAlertSeverity.info => MobileHostIconKind.toastInfo,
                      },
                      size: 26,
                    ),
                    accentColor: switch (alert.severity) {
                      JobAlertSeverity.success => AppColors.success,
                      JobAlertSeverity.warning => AppColors.warning,
                      JobAlertSeverity.error => AppColors.danger,
                      JobAlertSeverity.info => _brand,
                    },
                    title: alert.title,
                    subtitle: alert.body,
                    badge: _formatDate(alert.timestamp),
                    colors: colors,
                  ),
                  const SizedBox(height: 9),
                ],
              ],
              _notificationTile(
                ctx,
                iconWidget: MobilePrinterClayIcon(
                  kind: MobilePrinterIconKind.printerDeviceIpp,
                  size: 26,
                  online: printers.isNotEmpty,
                ),
                accentColor: printers.isNotEmpty ? AppColors.success : _brand,
                title: printers.isNotEmpty
                    ? '${printers.length} Saved Printer${printers.length == 1 ? '' : 's'} Ready'
                    : 'No Saved Printers Yet',
                subtitle: defaultPrinter != null
                    ? 'Default printer: ${defaultPrinter.name}'
                    : 'Scan QR or Wi-Fi to add',
                badge: printers.isNotEmpty ? 'Ready' : 'Setup',
                colors: colors,
              ),
              const SizedBox(height: 9),
              _notificationTile(
                ctx,
                iconWidget: MobileHostClayIcon(
                  kind: authIssues.isNotEmpty || errorHosts.isNotEmpty
                      ? MobileHostIconKind.pcPending
                      : (hosts.isNotEmpty
                          ? MobileHostIconKind.pcOnline
                          : MobileHostIconKind.pcOffline),
                  size: 26,
                ),
                accentColor: authIssues.isNotEmpty || errorHosts.isNotEmpty
                    ? AppColors.warning
                    : (hosts.isNotEmpty ? AppColors.windowsBlue : colors.outline),
                title: hosts.isEmpty
                    ? 'No Windows Host Paired'
                    : '${hosts.length} Paired Windows PC${hosts.length == 1 ? '' : 's'}',
                subtitle: authIssues.isNotEmpty
                    ? '${authIssues.first.name} needs pairing'
                    : (errorHosts.isNotEmpty
                        ? '${errorHosts.first.name} offline'
                        : (hosts.isEmpty
                            ? 'Pair via QR or PIN'
                            : '$onlineHosts online • TLS')),
                badge: authIssues.isNotEmpty
                    ? 'Action'
                    : (hosts.isEmpty ? 'Optional' : '$onlineHosts online'),
                colors: colors,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openPrintHosts();
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: const StadiumBorder(),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const MobilePrinterClayIcon(
                            kind: MobilePrinterIconKind.hosts,
                            size: 20,
                          ),
                          const SizedBox(width: 7),
                          const Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Print Hosts',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF0D56DF), Color(0xFF003EB8)],
                        ),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF0040C0).withValues(alpha: 0.22),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            Navigator.pop(ctx);
                            _scanHostQrCode();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Center(
                                    child: MobileAnimated3dQrIcon(size: 20),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Scan QR',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notificationTile(
    BuildContext context, {
    required Widget iconWidget,
    required Color accentColor,
    required String title,
    required String subtitle,
    required String badge,
    required ColorScheme colors,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212B49), Color(0xFF19223B)]
              : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.cardBorder(isDark),
          width: 0.9,
        ),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: AppColors.cardBorder(isDark),
                width: 0.8,
              ),
            ),
            child: Center(child: iconWidget),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ShadBadge(label: badge, accent: accentColor),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(date.day)}/${p(date.month)}/${date.year}  ${p(date.hour)}:${p(date.minute)}';
  }
}

class _MobileCircleHeaderButton extends StatelessWidget {
  const _MobileCircleHeaderButton({
    required this.isDark,
    required this.onTap,
    required this.child,
  });

  final bool isDark;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TappableScale(
      scale: 0.92,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF212842), Color(0xFF1B2138)]
                : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
          ),
          border: Border.all(
            color: AppColors.cardBorder(isDark),
            width: 0.9,
          ),
          boxShadow: AppColors.subtleShadows(isDark),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _NitroFloatingBottomNav extends StatelessWidget {
  const _NitroFloatingBottomNav({
    required this.selectedIndex,
    required this.isDark,
    required this.onSelectTab,
    required this.onCenterAddTap,
  });

  final int selectedIndex;
  final bool isDark;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCenterAddTap;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final compact = screenW < 360;
    final barHeight = compact ? 64.0 : 70.0;
    final fabSize = compact ? 54.0 : 62.0;
    final gapWidth = compact ? 56.0 : 68.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 10 : 16,
        4,
        compact ? 10 : 16,
        12,
      ),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                height: barHeight,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 4 : 6,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isDark
                        ? const [Color(0xFF1E2744), Color(0xFF151C33)]
                        : const [Color(0xFFF9FAFE), Color(0xFFF1F4FC)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.white.withValues(alpha: 0.96),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (isDark
                              ? const Color(0xFF040712)
                              : const Color(0xFF7B88B8))
                          .withValues(alpha: isDark ? 0.42 : 0.16),
                      blurRadius: 18,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _FloatingNavItem(
                        key: const Key('nav_tab_0'),
                        kind: MobileNavIconKind.home,
                        label: 'Home',
                        selected: selectedIndex == 0,
                        isDark: isDark,
                        compact: compact,
                        onTap: () => onSelectTab(0),
                      ),
                    ),
                    Expanded(
                      child: _FloatingNavItem(
                        key: const Key('nav_tab_1'),
                        kind: MobileNavIconKind.printers,
                        label: 'Printers',
                        selected: selectedIndex == 1,
                        isDark: isDark,
                        compact: compact,
                        onTap: () => onSelectTab(1),
                      ),
                    ),
                    SizedBox(width: gapWidth),
                    Expanded(
                      child: _FloatingNavItem(
                        key: const Key('nav_tab_2'),
                        kind: MobileNavIconKind.history,
                        label: 'History',
                        selected: selectedIndex == 2,
                        isDark: isDark,
                        compact: compact,
                        onTap: () => onSelectTab(2),
                      ),
                    ),
                    Expanded(
                      child: _FloatingNavItem(
                        key: const Key('nav_tab_3'),
                        kind: MobileNavIconKind.settings,
                        label: 'Settings',
                        selected: selectedIndex == 3,
                        isDark: isDark,
                        compact: compact,
                        onTap: () => onSelectTab(3),
                      ),
                    ),
                  ],
                ),
              ),
              TappableScale(
                scale: 0.92,
                child: Tooltip(
                  message: 'Quick Print',
                  child: Container(
                    width: fabSize,
                    height: fabSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                        colors: [
                          Color(0xFF3E7BFF),
                          Color(0xFF1442FF),
                          Color(0xFF0632DF),
                        ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF1445FF)
                              .withValues(alpha: isDark ? 0.24 : 0.16),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onCenterAddTap,
                        child: Icon(
                          Icons.add,
                          color: Colors.white,
                          size: compact ? 27 : 30,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingNavItem extends StatelessWidget {
  const _FloatingNavItem({
    super.key,
    required this.kind,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.compact,
    required this.onTap,
  });

  final MobileNavIconKind kind;
  final String label;
  final bool selected;
  final bool isDark;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labelColor = selected
        ? (isDark ? Colors.white : const Color(0xFF0B2E9E))
        : (isDark ? const Color(0xFF98A6CE) : const Color(0xFF475272));

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [Color(0xFF283A72), Color(0xFF1D2B57)]
                        : const [Color(0xFFE6EEFF), Color(0xFFD6E4FF)],
                  )
                : null,
            borderRadius: BorderRadius.circular(999),
            border: selected
                ? Border.all(
                    color: (isDark
                            ? AppColors.brandSky
                            : const Color(0xFF1E4EEB))
                        .withValues(alpha: isDark ? 0.34 : 0.18),
                    width: 0.9,
                  )
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MobileNavClayIcon(
                kind: kind,
                size: compact ? 22 : 24,
                selected: selected,
              ),
              const SizedBox(height: 2.5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: compact ? 10.5 : 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: labelColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
