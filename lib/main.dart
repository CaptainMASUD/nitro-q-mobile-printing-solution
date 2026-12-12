import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'models/print_host.dart';
import 'models/print_job_options.dart';
import 'models/printer_device.dart';
import 'models/print_record.dart';
import 'screens/print_hosts_screen.dart';
import 'screens/edit_windows_printer_screen.dart';
import 'screens/edit_ipp_printer_screen.dart';
import 'screens/tabs/history_tab.dart';
import 'screens/tabs/home_tab.dart';
import 'screens/tabs/printers_tab.dart';
import 'screens/tabs/settings_tab.dart';
import 'services/app_storage.dart';
import 'services/app_controller.dart';
import 'services/document_service.dart';
import 'services/discovery_service.dart';
import 'services/ipp_service.dart';
import 'services/shared_intent_service.dart';
import 'services/smb_service.dart';
import 'theme/app_theme.dart';
import 'utils/host_pairing_helper.dart';
import 'widgets/app_loaders.dart';
import 'widgets/app_transitions.dart';
import 'widgets/app_ui_kit.dart';
import 'widgets/print_options_sheet.dart';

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
          title: 'Universal Print',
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

class _PrintShellState extends State<PrintShell> {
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
    final recentFailed = widget.controller.history.isNotEmpty &&
        widget.controller.history.first.status == 'Failed';
    return hasHostIssue || recentFailed;
  }
  List<PrinterDevice> discovered = [];
  List<PrintHost> discoveredHosts = [];
  StreamSubscription<dynamic>? _deepLinkSub;
  StreamSubscription<List<SharedFilePayload>>? _shareSub;
  List<SharedFilePayload>? _pendingSharedPayloads;
  bool _disposed = false;
  bool _didInitialStatusProbe = false;
  final DocumentService documents = DocumentService();
  final IppService ipp = IppService();
  final DiscoveryService discovery = DiscoveryService();
  final SmbService smb = SmbService();
  final SharedIntentService shareIntents = const SharedIntentService();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerUpdate);
    _initDeepLinks();
    _initShareIntents();
    _maybeScheduleInitialStatusRefresh();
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

  Future<void> _refreshPrintersStatus() async {
    await widget.controller.refreshPrinterStatuses(
      connector: smb.connector,
      ipp: ipp,
      smb: smb,
    );
  }

  Future<void> _trackWindowsJob(
    String recordId,
    PrinterDevice printer,
    int jobId,
  ) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (_disposed || !mounted) return;
      final status = await smb.connector.getJobStatus(
        printer,
        jobId,
        authToken: printer.authToken,
      );
      if (status == null || _disposed || !mounted) return;
      await widget.controller.updateRecord(
        recordId,
        status: status.status,
        details: status.message.isNotEmpty ? status.message : null,
      );
      if (status.hasError) {
        _notice('${printer.name}: ${status.message}');
      }
      if (status.isTerminal) break;
    }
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
          final pdfBytes = await documents.imagesToPdf(
            docs.map((d) => d.bytes).toList(growable: false),
          );
          incoming = SelectedDocument(
            name: 'Shared_Photos_${docs.length}.pdf',
            bytes: pdfBytes,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        selected = incoming;
        tab = 0;
      });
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

  Future<void> _handleIncomingPairingLink(String rawLink) async {
    final paired = await HostPairingHelper.handlePairingLink(
      context,
      controller: widget.controller,
      rawLink: rawLink,
      connector: smb.connector,
    );
    if (paired == null || !mounted) return;

    // Auto-add discovered printer queues if none saved for this host yet
    var autoAdded = 0;
    for (final q in paired.discoveredPrinters) {
      final exists = widget.controller.printers.any(
        (saved) =>
            saved.host.toLowerCase() == paired.host.toLowerCase() &&
            (saved.shareName.toLowerCase() == (q.shareName ?? q.name).toLowerCase() ||
                saved.name.toLowerCase() == q.name.toLowerCase()),
      );
      if (!exists && q.isDefault) {
        await widget.controller.savePrinter(PrinterDevice(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: q.name,
          host: paired.host,
          port: 445,
          type: PrinterType.smb,
          shareName: (q.shareName?.isNotEmpty == true) ? q.shareName! : q.name,
          useConnector: true,
          connectorPort: paired.port,
          connectorSecure: paired.secure,
          connectorCertificateSha256: paired.certificateSha256,
          hostId: paired.id,
          authToken: paired.authToken,
        ));
        autoAdded++;
      }
    }
    _notice(
      autoAdded > 0
          ? 'Paired with ${paired.name} and added default printer!'
          : 'Paired securely with ${paired.name}. Found ${paired.discoveredPrinters.length} queue(s).',
    );
    _openPrintHosts();
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    setState(() {});
    _maybeScheduleInitialStatusRefresh();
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
    _notice(
      'Connected to ${paired.name}! Found ${paired.discoveredPrinters.length} printer queue(s).',
    );
    _openPrintHosts(initialBrowseHost: paired);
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
        _notice('Loaded ${document.photoBatch.length} photos — pick 1, 2, or 4 per page in Print.');
      }
    } catch (e) {
      _notice(_errorText(e));
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final msgLower = message.toLowerCase();

    final (icon, iconColor, bgColor, borderColor) = () {
      if (msgLower.contains('success') ||
          msgLower.contains('accepted') ||
          msgLower.contains('verified') ||
          msgLower.contains('online') ||
          msgLower.contains('saved') ||
          msgLower.contains('paired')) {
        return (
          Icons.check_circle_rounded,
          const Color(0xFF10B981),
          isDark ? const Color(0xFF0E2A1E) : const Color(0xFFE6F7F0),
          const Color(0xFF10B981).withValues(alpha: 0.35),
        );
      } else if (msgLower.contains('unverified') ||
          msgLower.contains('time') ||
          msgLower.contains('wait') ||
          msgLower.contains('warning')) {
        return (
          Icons.warning_amber_rounded,
          const Color(0xFFF59E0B),
          isDark ? const Color(0xFF2F2107) : const Color(0xFFFEF3C7),
          const Color(0xFFF59E0B).withValues(alpha: 0.35),
        );
      } else if (msgLower.contains('fail') ||
          msgLower.contains('error') ||
          msgLower.contains('refused') ||
          msgLower.contains('denied') ||
          msgLower.contains('unreachable') ||
          msgLower.contains('offline')) {
        return (
          Icons.error_outline_rounded,
          const Color(0xFFEF4444),
          isDark ? const Color(0xFF321315) : const Color(0xFFFEE2E2),
          const Color(0xFFEF4444).withValues(alpha: 0.35),
        );
      } else {
        return (
          Icons.info_outline_rounded,
          const Color(0xFF3843D0),
          isDark ? const Color(0xFF181F38) : const Color(0xFFEEF2FF),
          const Color(0xFF3843D0).withValues(alpha: 0.35),
        );
      }
    }();

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        backgroundColor: bgColor,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor, width: 1.2),
        ),
        duration: const Duration(seconds: 4),
        content: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _errorText(Object e) =>
      e.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '');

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
    final colors = Theme.of(context).colorScheme;
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);

    await AppRoute.push<void>(
      context,
      Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                doc.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              Text(
                options.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        body: PdfPreview(
          build: (PdfPageFormat format) async => prepared.bytes,
          initialPageFormat: pageFormat,
          canChangeOrientation: false,
          canChangePageFormat: false,
          allowPrinting: true,
          allowSharing: true,
          pdfFileName:
              doc.name.endsWith('.pdf') ? doc.name : '${doc.name}.pdf',
        ),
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
    try {
      _setBusy(
        true,
        title: 'Sending to Printer...',
        subtitle: 'Submitting "${doc.name}" to ${device.name} over Wi-Fi IPP.',
      );
      final result = await ipp.printPdf(
        device,
        prepared.bytes,
        doc.name,
        options: ippOptions,
      );
      await _history(
        doc.name,
        device.name,
        'Accepted by printer',
        'IPP job ID: ${result.jobId ?? 'not provided'} • ${options.summary}.',
      );
      _notice('IPP print job accepted by ${device.name}.');
    } catch (e) {
      await _history(doc.name, device.name, 'Failed', _errorText(e));
      _notice(_errorText(e));
    } finally {
      if (mounted) _setBusy(false);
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
    try {
      _setBusy(
        true,
        title: 'Sending to Windows PC...',
        subtitle: 'Spooling "${doc.name}" to ${device.name}.',
      );
      final effective = await _resolveEffectivePrinter(device);
      final password = await widget.controller.getPrinterPassword(effective.id);
      final result = await smb.printPdf(
        effective,
        prepared.bytes,
        doc.name,
        password: password,
        options: connectorOptions,
      );
      if (result['success'] != true) {
        throw Exception(result['error'] as String? ?? 'SMB print job failed.');
      }
      final bool verified = result['verified'] == true;
      final jobId = result['jobId'];
      final recordId = await _history(
        doc.name,
        effective.name,
        verified ? 'Accepted by spooler' : 'Submitted (Unverified)',
        result['message'] as String? ??
            (verified
                ? 'Job #$jobId accepted (${options.summary}); printing in progress.'
                : 'Submitted to Windows (${options.summary}); spooler job unverified.'),
      );
      if (verified && jobId is int && jobId > 0 && effective.useConnector) {
        unawaited(_trackWindowsJob(recordId, effective, jobId));
      }
      _notice(verified
          ? 'Print job accepted by ${effective.name}.'
          : 'Print submitted to ${effective.name} (spooler unverified).');
    } catch (e) {
      await _history(doc.name, device.name, 'Failed', _errorText(e));
      _notice(_errorText(e));
    } finally {
      if (mounted) _setBusy(false);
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
    try {
      _setBusy(
        true,
        title: 'Sending Test Page...',
        subtitle: 'Generating test sheet for ${device.name}.',
      );
      if (device.isIpp) {
        final docBytes = await smb.connector.generateTestPage(
          printerName: device.name,
          host: device.host,
          connectionType: 'Direct IPP Network',
        );
        final result = await ipp.printPdf(device, docBytes, 'Test Page');
        await _history(
          'Test Page',
          device.name,
          'Accepted by printer',
          'IPP job ID: ${result.jobId ?? 'not provided'}',
        );
      } else {
        final effective = await _resolveEffectivePrinter(device);
        final password = await widget.controller.getPrinterPassword(effective.id);
        final result = await smb.printTestPage(effective, password: password);
        if (result['success'] != true) {
          throw Exception(result['error'] as String? ?? 'Test page print failed.');
        }
        final bool verified = result['verified'] == true;
        final jobId = result['jobId'];
        final recordId = await _history(
          'Test Page',
          effective.name,
          verified ? 'Accepted by spooler' : 'Submitted (Unverified)',
          result['message'] as String? ??
              (verified
                  ? 'Job #$jobId accepted by Windows spooler for ${effective.name}.'
                  : 'Test page rendered and submitted via Windows driver; spooler unverified.'),
        );
        if (verified && jobId is int && jobId > 0 && effective.useConnector) {
          unawaited(_trackWindowsJob(recordId, effective, jobId));
        }
        _notice(verified
            ? 'Test page accepted by ${device.name}.'
            : 'Test page submitted to ${device.name} (spooler unverified).');
      }
    } catch (e) {
      await _history('Test Page', device.name, 'Failed', _errorText(e));
      _notice('Test print failed: ${_errorText(e)}');
    } finally {
      if (mounted) _setBusy(false);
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

  void _showPrintOptions() {
    if (selected == null) {
      _notice('Choose a document first.');
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: AppModal.sheetAnimationStyle,
      builder: (_) => PrintOptionsSheet(
        document: selected!,
        printers: widget.controller.printers,
        onPreview: (options) => _preview(options: options, showOverlay: false),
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
      ),
    );
  }

  Future<void> _scan() async {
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

      if (!mounted) return;
      setState(() {
        discovered = ippResult;
        discoveredHosts = winResult;
      });
      if (winResult.isEmpty && ippResult.isEmpty) {
        _notice(connectorError ??
            'No Wi-Fi printers or Windows PCs found. Ensure both devices are on the same Wi-Fi, or tap Add Windows to pair by IP.');
      } else {
        _notice(
          'Found ${winResult.length} Windows PC(s) and ${ippResult.length} IPP printer(s).',
        );
      }
    } catch (e) {
      _notice('Discovery failed: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => discovering = false);
    }
  }

  Future<void> _checkPrinter(PrinterDevice device) async {
    _notice('Checking connection to ${device.name}...');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    try {
      if (device.isIpp) {
        final capability = await ipp.probe(device);
        if (!mounted) return;
        await AppModal.showSmoothDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        capability.displayName.isNotEmpty ? capability.displayName : device.name,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Text(
                        'IPP Network Diagnostics',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _diagRow('Protocol', 'IPP/1.1'),
                  _diagRow('Status', capability.state),
                  _diagRow('PDF Support', capability.acceptsPdf ? 'Supported (Direct)' : 'Not Advertised'),
                  const SizedBox(height: 8),
                  Text(
                    'Formats: ${capability.supportedFormats.join(', ')}',
                    style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 12),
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
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('Print Test Page', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      } else {
        final effective = await _resolveEffectivePrinter(device);
        final result = await smb.testConnection(effective);
        if (!mounted) return;

        final lines = result.statusMessage.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
        final headline = lines.isNotEmpty ? lines[0] : (result.isReachable ? 'Connection Verified' : 'Connection Failed');
        final note = lines.firstWhere((l) => l.startsWith('Note:'), orElse: () => '');

        await AppModal.showSmoothDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (result.isReachable ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    result.isReachable ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                    color: result.isReachable ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        effective.name,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        result.isReachable ? 'Connection Verified' : 'Connection Failed',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: result.isReachable ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _diagRow('Host PC', device.host),
                        _diagRow('Share Name', device.shareName.isNotEmpty ? device.shareName : device.name),
                        _diagRow('Mode', device.useConnector ? 'Windows Print Connector' : 'Direct SMB2/3 Spooler'),
                        if (result.dialect != null) _diagRow('Dialect', result.dialect!),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: result.isReachable
                          ? (isDark ? const Color(0xFF0E2A1E) : const Color(0xFFE6F7F0))
                          : (isDark ? const Color(0xFF321315) : const Color(0xFFFEE2E2)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (result.isReachable ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          result.isReachable ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded,
                          color: result.isReachable ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            headline,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                              color: result.isReachable
                                  ? (isDark ? const Color(0xFF34D399) : const Color(0xFF065F46))
                                  : (isDark ? const Color(0xFFF87171) : const Color(0xFF991B1B)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF261E0A) : const Color(0xFFFEF9C3),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFFF59E0B), size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              note.replaceFirst('Note: ', ''),
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.35,
                                color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF854D0E),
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
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  if (result.isReachable) ...[
                    const SizedBox(width: 12),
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
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Print Test Page', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      }
    } catch (e) {
      _notice('Connection test failed: ${_errorText(e)}');
    }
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
    final colors = Theme.of(context).colorScheme;
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.delete_outline_rounded, color: colors.error, size: 22),
            ),
            const SizedBox(width: 12),
            const Text('Remove printer?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ],
        ),
        content: Text(
          'Remove "${p.name}" from your saved printers list?',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Remove', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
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
              const PrinterPulseLoader(size: 86),
              const SizedBox(height: 18),
              const Text(
                'Universal Print',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: -0.3),
              ),
              const SizedBox(height: 4),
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
          appBar: AppBar(
        toolbarHeight: 70,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_brand, Color(0xFF5B73FF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: _brand.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(Icons.print_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Universal Print v2.0',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: -0.3),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1D2640) : const Color(0xFFEFF4FE),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'IPP • Wi-Fi • Windows SMB',
                        style: TextStyle(fontSize: 10, letterSpacing: 0.2, fontWeight: FontWeight.w800, color: _brand),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _showNotifications,
            tooltip: 'Notifications',
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF182030) : const Color(0xFFF1F4F9),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.notifications_none_rounded, size: 20),
                ),
                if (_hasAttentionAlert)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.warning,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _switchTab(3),
            tooltip: 'Settings',
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182030) : const Color(0xFFF1F4F9),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.settings_outlined, size: 20),
            ),
          ),
          const SizedBox(width: 8),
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
                      _notice(
                        'Paired with ${paired.name}! Select a printer to add.',
                      );
                      _openPrintHosts(initialBrowseHost: paired);
                    }
                  },
                  onSaveDiscoveredIpp: (printer) => _editPrinter(
                    current: printer.copyWith(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                    ),
                  ),
                ),
              2 => HistoryTab(controller: widget.controller),
              _ => SettingsTab(
                  controller: widget.controller,
                  onOpenPrintHosts: _openPrintHosts,
                ),
            },
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: _switchTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: _brand),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.print_outlined),
            selectedIcon: Icon(Icons.print_rounded, color: _brand),
            label: 'Printers',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_rounded),
            selectedIcon: Icon(Icons.history_toggle_off_rounded, color: _brand),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            selectedIcon: Icon(Icons.tune_rounded, color: _brand),
            label: 'Settings',
          ),
        ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final printers = widget.controller.printers;
    final hosts = widget.controller.hosts;
    final onlineHosts = hosts.where((h) => h.status == HostHealthStatus.online).length;
    final authIssues = hosts.where((h) => h.status == HostHealthStatus.unauthorized).toList();
    final errorHosts = hosts.where((h) => h.status == HostHealthStatus.error).toList();
    final defaultPrinter = widget.controller.defaultPrinter;
    final lastRecord = widget.controller.history.firstOrNull;

    showModalBottomSheet(
      context: context,
      sheetAnimationStyle: AppModal.sheetAnimationStyle,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                HeroIconBadge(
                  icon: Icons.notifications_active_rounded,
                  size: 46,
                  color: _hasAttentionAlert ? AppColors.warning : _brand,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'System & Printer Status',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _notificationTile(
              icon: printers.isNotEmpty
                  ? Icons.print_rounded
                  : Icons.add_circle_outline_rounded,
              iconColor: printers.isNotEmpty ? AppColors.success : _brand,
              title: printers.isNotEmpty
                  ? '${printers.length} Saved Printer${printers.length == 1 ? '' : 's'} Ready'
                  : 'No Saved Printers Yet',
              subtitle: defaultPrinter != null
                  ? 'Default printer: ${defaultPrinter.name}'
                  : 'Scan a PC QR code or Wi-Fi network to add your first printer.',
              time: printers.isNotEmpty ? 'Ready' : 'Setup',
              isDark: isDark,
              colors: colors,
            ),
            const SizedBox(height: 10),
            _notificationTile(
              icon: authIssues.isNotEmpty || errorHosts.isNotEmpty
                  ? Icons.warning_amber_rounded
                  : Icons.desktop_windows_rounded,
              iconColor: authIssues.isNotEmpty || errorHosts.isNotEmpty
                  ? AppColors.warning
                  : (hosts.isNotEmpty ? AppColors.windowsBlue : colors.outline),
              title: hosts.isEmpty
                  ? 'No Windows Host Paired'
                  : '${hosts.length} Paired Windows PC${hosts.length == 1 ? '' : 's'}',
              subtitle: authIssues.isNotEmpty
                  ? '${authIssues.first.name} needs re-pairing (token expired or revoked).'
                  : (errorHosts.isNotEmpty
                      ? '${errorHosts.first.name} was unreachable on last check.'
                      : (hosts.isEmpty
                          ? 'Pair your printer-sharing PC via QR code or 8-digit PIN.'
                          : '$onlineHosts confirmed online • TLS fingerprint pinned.')),
              time: authIssues.isNotEmpty
                  ? 'Action needed'
                  : (hosts.isEmpty ? 'Optional' : '$onlineHosts online'),
              isDark: isDark,
              colors: colors,
            ),
            if (lastRecord != null) ...[
              const SizedBox(height: 10),
              _notificationTile(
                icon: lastRecord.status == 'Failed'
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_rounded,
                iconColor: lastRecord.status == 'Failed'
                    ? AppColors.danger
                    : AppColors.success,
                title: 'Last Print: ${lastRecord.fileName}',
                subtitle: '${lastRecord.destination} • ${lastRecord.status}',
                time: _formatDate(lastRecord.date),
                isDark: isDark,
                colors: colors,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openPrintHosts();
                    },
                    icon: const Icon(Icons.dns_rounded, size: 18),
                    label: const Text('Print Hosts'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _scanHostQrCode();
                    },
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                    label: const Text('Scan QR'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _notificationTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String time,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A2338) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(time, style: TextStyle(fontSize: 10.5, color: colors.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant, height: 1.3)),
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
