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
import 'widgets/feature_card.dart';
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

  Future<Uint8List?> _getPdf({
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (selected == null) {
      _notice('Choose a document first.');
      return null;
    }
    try {
      _setBusy(
        true,
        title: 'Preparing Document...',
        subtitle: 'Converting "${selected!.name}" into a print-ready PDF.',
      );
      return await documents.asPdf(selected!, options: options);
    } catch (e) {
      _notice(_errorText(e));
      return null;
    } finally {
      if (mounted) _setBusy(false);
    }
  }

  Future<void> _preview() async {
    final bytes = await _getPdf();
    if (bytes == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(selected!.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: PdfPreview(
            build: (PdfPageFormat format) async => bytes,
            canChangeOrientation: false,
            canChangePageFormat: false,
            allowPrinting: true,
            allowSharing: true,
            pdfFileName: selected!.name.endsWith('.pdf') ? selected!.name : '${selected!.name}.pdf',
          ),
        ),
      ),
    );
  }

  Future<void> _systemPrint({
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final doc = selected;
    final pdfBytes = await _getPdf(options: options);
    if (pdfBytes == null || doc == null) return;
    try {
      final accepted = await Printing.layoutPdf(
        name: doc.name,
        format: options.paperSize.pdfPageFormat(landscape: options.landscape),
        onLayout: (format) async => pdfBytes,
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
    final bytes = await _getPdf(options: options);
    if (bytes == null || doc == null) return;
    try {
      _setBusy(
        true,
        title: 'Sending to Printer...',
        subtitle: 'Submitting "${doc.name}" to ${device.name} over Wi-Fi IPP.',
      );
      final result = await ipp.printPdf(device, bytes, doc.name, options: options);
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
    final bytes = await _getPdf(options: options);
    if (bytes == null || doc == null) return;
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
        bytes,
        doc.name,
        password: password,
        options: options,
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
              0 => _home(),
              1 => _printers(),
              2 => _historyPage(),
              _ => _settings(),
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

  Widget _home() {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final printers = widget.controller.printers;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding = screenWidth < 360 ? 14.0 : (screenWidth < 400 ? 18.0 : 20.0);

    return RefreshIndicator(
      onRefresh: _refreshPrintersStatus,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(horizontalPadding, 10, horizontalPadding, 24),
        children: [
        // 1. Hero Card: "Print anywhere on your network"
        _buildHeroBanner(isDark),
        const SizedBox(height: 22),

        // 2. Quick Actions
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            const Text(
              'Quick Actions',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 18,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Get started quickly',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildQuickActionCard(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.desktop_windows_rounded, color: Color(0xFF1A56EE), size: 24),
                      Positioned(
                        bottom: -2,
                        right: -3,
                        child: Container(
                          padding: const EdgeInsets.all(1.5),
                          decoration: const BoxDecoration(
                            color: Color(0xFF1A56EE),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.add_rounded, size: 9, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  iconBg: const Color(0xFFE8F1FD),
                  title: 'Add Windows\nShared Printer',
                  onTap: () => _editWindowsPrinter(),
                  isDark: isDark,
                  colors: colors,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildQuickActionCard(
                  icon: const Icon(Icons.print_rounded, color: Color(0xFF7C3AED), size: 24),
                  iconBg: const Color(0xFFEDE9FE),
                  title: 'My Printers',
                  subtitle: 'Manage & view',
                  onTap: () => _switchTab(1),
                  isDark: isDark,
                  colors: colors,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildQuickActionCard(
                  icon: const Icon(Icons.search_rounded, color: Color(0xFF16A34A), size: 24),
                  iconBg: const Color(0xFFDCFCE7),
                  title: 'Find Printers\nNearby',
                  subtitle: 'Discover on Wi-Fi',
                  onTap: () {
                    _switchTab(1);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _scan();
                    });
                  },
                  isDark: isDark,
                  colors: colors,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // 3. Recent Printers
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Flexible(
              child: Text(
                'Recent Printers',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => _switchTab(1),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'View All',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _brand,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 16, color: _brand),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (printers.isNotEmpty)
          for (final p in printers.take(3)) ...[
            _buildRecentPrinterCard(p, isDark, colors),
            const SizedBox(height: 10),
          ]
        else ...[
          _buildRecentPrinterEmptyState(isDark, colors),
          const SizedBox(height: 10),
        ],

        // 4. Selected Document Card (if selected)
        if (selected != null) ...[
          const SizedBox(height: 10),
          _buildSelectedDocCard(isDark, colors),
          const SizedBox(height: 10),
        ],

        const SizedBox(height: 6),

        // 5. Print Documents Banner Card
        _buildPrintDocumentsBanner(isDark, colors),
        const SizedBox(height: 10),
        _buildMultiPhotoBanner(isDark, colors),
      ],
      ),
    );
  }

  Widget _buildHeroBanner(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF154EE5), Color(0xFF2566F8), Color(0xFF3886FB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF154EE5).withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth;
            final isCompact = maxWidth < 360;
            final illustrationWidth = isCompact ? 104.0 : 124.0;
            final textRightPadding = illustrationWidth + 6.0;

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Background organic curves
                Positioned(
                  right: -20,
                  bottom: -30,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Positioned(
                  right: 40,
                  top: -20,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                ),
                // 3D Printer illustration scaled smoothly
                Positioned(
                  right: 6,
                  top: 10,
                  bottom: 10,
                  child: Center(
                    child: SizedBox(
                      width: illustrationWidth,
                      child: const FittedBox(
                        fit: BoxFit.contain,
                        child: _HeroPrinterIllustration(),
                      ),
                    ),
                  ),
                ),
                // Content on the left
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 18, textRightPadding, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Print anywhere\non your network',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isCompact ? 19 : 21,
                          fontWeight: FontWeight.w900,
                          height: 1.18,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Seamless printing to IPP network printers, Windows SMB shares, and HP LaserJet USB printers.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: isCompact ? 10.5 : 11.5,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TappableScale(
                        scale: 0.96,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: busy ? null : _pickFile,
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: AppColors.subtleShadows(false),
                              ),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.add_rounded, size: 16, color: Color(0xFF154EE5)),
                                    SizedBox(width: 5),
                                    Text(
                                      'Choose Document',
                                      style: TextStyle(
                                        color: Color(0xFF154EE5),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF154EE5)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildQuickActionCard({
    required Widget icon,
    required Color iconBg,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return TappableScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            constraints: const BoxConstraints(minHeight: 128),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            decoration: BoxDecoration(
              color: AppColors.cardFill(isDark),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.cardBorder(isDark),
              ),
              boxShadow: AppColors.subtleShadows(isDark),
            ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Center(child: icon),
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    height: 1.2,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10,
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildRecentPrinterCard(PrinterDevice p, bool isDark, ColorScheme colors) {
    final isDefault = p.id == widget.controller.defaultPrinterId;

    final isOnline = widget.controller.printerOnlineStatus[p.id];
    final statusColor = switch (isOnline) {
      true => const Color(0xFF16A34A),
      false => colors.error,
      null => colors.outline.withValues(alpha: 0.45),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (p.isIpp) {
            _editPrinter(current: p);
          } else {
            _editWindowsPrinter(current: p);
          }
        },
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E283D) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  p.isIpp ? Icons.print_rounded : Icons.desktop_windows_rounded,
                  color: p.isIpp ? _brand : const Color(0xFF0078D4),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            p.isIpp ? 'IPP (Network)' : 'Windows SMB',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (isDefault)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_rounded, size: 12, color: Color(0xFF16A34A)),
                      SizedBox(width: 3),
                      Text(
                        'Default',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Offline',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(width: 2),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(Icons.more_vert_rounded, size: 20, color: colors.onSurfaceVariant),
                onSelected: (action) {
                  switch (action) {
                    case 'default':
                      widget.controller.setDefaultPrinter(p.id);
                      break;
                    case 'edit':
                      if (p.isIpp) {
                        _editPrinter(current: p);
                      } else {
                        _editWindowsPrinter(current: p);
                      }
                      break;
                    case 'test_page':
                      _printTestPage(p);
                      break;
                    case 'delete':
                      _deletePrinter(p);
                      break;
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'default',
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded, size: 18),
                        SizedBox(width: 10),
                        Text('Set as default'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 18),
                        SizedBox(width: 10),
                        Text('Edit settings'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'test_page',
                    child: Row(
                      children: [
                        Icon(Icons.receipt_long_outlined, size: 18),
                        SizedBox(width: 10),
                        Text('Print test page'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                        SizedBox(width: 10),
                        Text('Remove printer', style: TextStyle(color: Colors.red)),
                      ],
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

  Widget _buildRecentPrinterEmptyState(bool isDark, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F1FD),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.print_outlined, color: _brand, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No printers saved yet',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Add a Windows PC printer or search Wi-Fi',
                  style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _switchTab(1),
            child: const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDocCard(bool isDark, ColorScheme colors) {
    if (selected == null) return const SizedBox.shrink();
    final doc = selected!;
    final warning = DocumentService.inspectDocumentWarning(doc);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: doc.extension == 'pdf'
                      ? const Color(0xFFEF4444).withValues(alpha: 0.12)
                      : _brand.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  doc.isPhotoBatch
                      ? Icons.photo_library_rounded
                      : (doc.extension == 'pdf'
                          ? Icons.picture_as_pdf_rounded
                          : Icons.description_rounded),
                  color: doc.extension == 'pdf' ? const Color(0xFFEF4444) : _brand,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${doc.typeLabel} • ${(doc.sizeBytes / 1024).toStringAsFixed(1)} KB',
                      style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => setState(() => selected = null),
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Remove selection',
              ),
            ],
          ),
          if (warning != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warning,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _preview,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : _showPrintOptions,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: const Text('Print now'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrintDocumentsBanner(bool isDark, ColorScheme colors) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : _pickFile,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141F36) : const Color(0xFFEFF4FE),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFF2E4CEE).withValues(alpha: 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2E4CEE).withValues(alpha: isDark ? 0.15 : 0.05),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E2D4E) : const Color(0xFFDCE7FD),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.description_outlined, color: Color(0xFF1A56EE), size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Print Documents',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: -0.2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'PDF, DOCX, XLSX, PPTX, Images and more',
                      style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  color: Color(0xFF1A56EE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMultiPhotoBanner(bool isDark, ColorScheme colors) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : _pickPhotos,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: AppColors.cardFill(isDark),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardBorder(isDark)),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF7C3AED),
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Print Multiple Photos',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '1, 2, or 4 photos per page grid',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
                size: 22,
              ),
            ],
          ),
        ),
      ),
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

  Widget _section(String title) => SectionHeader(title);

  Widget _printers() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saved = widget.controller.printers;

    return RefreshIndicator(
      onRefresh: _refreshPrintersStatus,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
        // Clean Title Row
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Printers & devices',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _brand.withValues(alpha: isDark ? 0.25 : 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _brand.withValues(alpha: 0.25)),
                        ),
                        child: Text(
                          '${saved.length}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: _brand,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Your PC and Wi-Fi printers',
                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _scanHostQrCode,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text(
                'Scan QR',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Quick action cards row (Unified, balanced modern design)
        Row(
          children: [
            Expanded(
              child: _buildActionCard(
                icon: Icons.desktop_windows_rounded,
                iconGradient: const [AppColors.windowsBlue, AppColors.windowsSky],
                title: 'Add Windows',
                subtitle: 'PC printer',
                onTap: () => _editWindowsPrinter(),
                isDark: isDark,
                colors: colors,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildActionCard(
                icon: Icons.dns_rounded,
                iconGradient: const [AppColors.indigoAccent, Color(0xFF818CF8)],
                title: widget.controller.hosts.isEmpty ? 'Print Hosts' : 'Hosts (${widget.controller.hosts.length})',
                subtitle: 'Saved PCs',
                onTap: _openPrintHosts,
                isDark: isDark,
                colors: colors,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildActionCard(
                icon: Icons.wifi_rounded,
                iconGradient: const [_brand, AppColors.brandSky],
                title: 'Add IPP',
                subtitle: 'Wi-Fi printer',
                onTap: () => _editPrinter(),
                isDark: isDark,
                colors: colors,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Unified network scan bar
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: discovering
                    ? _brand.withValues(alpha: 0.35)
                    : AppColors.cardBorder(isDark),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.cardShadow(isDark),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: InkWell(
              onTap: discovering ? null : _scan,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    discovering
                        ? const RadarPulseLoader(size: 34)
                        : Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: _brand.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.radar_rounded, size: 19, color: _brand),
                          ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            discovering ? 'Searching your Wi-Fi...' : 'Find nearby printers',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                          ),
                          Text(
                            discovering
                                ? 'Looking for Windows PCs & Wi-Fi printers'
                                : 'Scan local network automatically',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: _brand.withValues(alpha: isDark ? 0.22 : 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        discovering ? 'Live' : 'Scan',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: _brand,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),

        _section('SAVED PRINTERS (${saved.length})'),
        if (saved.isEmpty)
          HeroEmptyState(
            icon: Icons.print_rounded,
            badgeIcon: Icons.qr_code_scanner_rounded,
            badgeColor: AppColors.windowsBlue,
            color: _brand,
            title: 'No printers added yet',
            subtitle: 'Scan your PC QR code or search Wi-Fi to add a printer.',
            action: Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _scanHostQrCode,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: const Text('Scan PC QR'),
                ),
                OutlinedButton.icon(
                  onPressed: discovering ? null : _scan,
                  icon: const Icon(Icons.radar_rounded, size: 18),
                  label: const Text('Find Nearby'),
                ),
              ],
            ),
          ),
        for (final p in saved) ...[
          _buildSavedPrinterCard(p, isDark, colors),
          const SizedBox(height: 12),
        ],
        if (discoveredHosts.isNotEmpty) ...[
          const SizedBox(height: 8),
          _section('NEARBY WINDOWS PCs (${discoveredHosts.length})'),
          for (final h in discoveredHosts) ...[
            FeatureCard(
              icon: Icons.desktop_windows_rounded,
              title: h.name,
              subtitle: '${h.host} • Tap to pair',
              onTap: () async {
                final paired = await HostPairingHelper.showPairDialog(
                  context,
                  controller: widget.controller,
                  initialHost: h,
                  connector: smb.connector,
                );
                if (paired != null && mounted) {
                  _notice('Paired with ${paired.name}! Select a printer to add.');
                  _openPrintHosts(initialBrowseHost: paired);
                }
              },
              tint: AppColors.windowsBlue,
            ),
            const SizedBox(height: 9),
          ],
        ],
        if (discovered.isNotEmpty) ...[
          const SizedBox(height: 8),
          _section('FOUND ON WI-FI (${discovered.length})'),
          for (final printer in discovered) ...[
            FeatureCard(
              icon: Icons.wifi_rounded,
              title: printer.name,
              subtitle: '${printer.host} • Tap to save',
              onTap: () => _editPrinter(current: printer.copyWith(id: DateTime.now().microsecondsSinceEpoch.toString())),
              tint: AppColors.success,
            ),
            const SizedBox(height: 9),
          ],
        ],
      ],
      ),
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required List<Color> iconGradient,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return TappableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151C2C) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: iconGradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: iconGradient.first.withValues(alpha: 0.3),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildSavedPrinterCard(PrinterDevice p, bool isDark, ColorScheme colors) {
    final isDefault = p.id == widget.controller.defaultPrinterId;
    final linkedHost = p.hostId != null ? widget.controller.getHost(p.hostId!) : null;
    final isOnline = widget.controller.printerOnlineStatus[p.id];
    final statusLabel = widget.controller.printerStatusLabel[p.id];
    final sourceLabel = p.isIpp
        ? 'Wi-Fi • ${p.host}'
        : (linkedHost != null ? '${linkedHost.name} • ${p.host}' : 'Windows PC • ${p.host}');

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardFill(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDefault
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.cardBorder(isDark),
          width: isDefault ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.cardShadow(isDark),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: InkWell(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              onTap: () {
                if (p.isIpp) {
                  _editPrinter(current: p);
                } else {
                  _editWindowsPrinter(current: p);
                }
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: p.isIpp
                              ? [_brand, AppColors.brandSky]
                              : [AppColors.windowsBlue, AppColors.windowsSky],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: (p.isIpp ? _brand : AppColors.windowsBlue).withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        p.isIpp ? Icons.print_rounded : Icons.desktop_windows_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (isDefault)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.success.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Default',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ),
                              if (isOnline != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (isOnline ? AppColors.success : colors.error)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: isOnline ? AppColors.success : colors.error,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isOnline ? (statusLabel?.isNotEmpty == true ? statusLabel! : 'Online') : 'Offline',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: isOnline ? AppColors.success : colors.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Text(
                                sourceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Favorite',
                      onPressed: () => widget.controller.toggleFavorite(p),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        p.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                        color: p.isFavorite ? AppColors.warning : colors.outline,
                        size: 22,
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More options',
                      icon: Icon(Icons.more_vert_rounded, color: colors.onSurfaceVariant, size: 20),
                      onSelected: (choice) {
                        switch (choice) {
                          case 'default':
                            widget.controller.setDefaultPrinter(p.id);
                            break;
                          case 'edit':
                            if (p.isIpp) {
                              _editPrinter(current: p);
                            } else {
                              _editWindowsPrinter(current: p);
                            }
                            break;
                          case 'test_page':
                            _printTestPage(p);
                            break;
                          case 'delete':
                            _deletePrinter(p);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'default',
                          child: Row(
                            children: [
                              Icon(Icons.check_circle_outline_rounded, size: 18),
                              SizedBox(width: 10),
                              Text('Set as default'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Edit printer'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'test_page',
                          child: Row(
                            children: [
                              Icon(Icons.print_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Print test page'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline_rounded, size: 18, color: colors.error),
                              const SizedBox(width: 10),
                              Text('Remove printer', style: TextStyle(color: colors.error)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          Divider(
            height: 1,
            thickness: 1,
            color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
          ),

          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (selected != null) ...[
                  FilledButton.icon(
                    onPressed: () => _printToDevice(p),
                    style: FilledButton.styleFrom(
                      backgroundColor: _brand,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.print_rounded, size: 18),
                    label: Text(
                      'Print "${selected!.name}"',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _checkPrinter(p),
                        icon: const Icon(Icons.network_check_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Check', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _printTestPage(p),
                        icon: const Icon(Icons.print_outlined, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Test Page', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(
    IconData icon,
    String title,
    String subtitle, {
    IconData? badgeIcon,
    Color color = _brand,
  }) {
    return HeroEmptyState(
      icon: icon,
      title: title,
      subtitle: subtitle,
      color: color,
      badgeIcon: badgeIcon,
    );
  }

  Widget _historyPage() {
    final records = widget.controller.history;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Print history',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Recent print jobs sent from this device.',
                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (records.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () async {
                  final confirm = await AppModal.showSmoothDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      title: const Text('Clear history?'),
                      content: const Text('Clear locally saved print events? This does not cancel active printer jobs.'),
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
                                  backgroundColor: Theme.of(ctx).colorScheme.error,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                child: const Text('Clear', style: TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) await widget.controller.clearHistory();
                },
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('Clear', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(80, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (records.isEmpty)
          _emptyState(
            Icons.history_rounded,
            'No print jobs yet',
            'Printed documents and job results appear here.',
            badgeIcon: Icons.print_rounded,
          ),
        for (final record in records) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF131926) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: (record.status == 'Failed'
                            ? const Color(0xFFEF4444)
                            : (record.status.contains('Unverified')
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981)))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    record.status == 'Failed'
                        ? Icons.error_outline_rounded
                        : (record.status.contains('Unverified')
                            ? Icons.hourglass_top_rounded
                            : Icons.check_circle_rounded),
                    color: record.status == 'Failed'
                        ? const Color(0xFFEF4444)
                        : (record.status.contains('Unverified')
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981)),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              record.fileName,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: (record.status == 'Failed'
                                      ? const Color(0xFFEF4444)
                                      : (record.status.contains('Unverified')
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF10B981)))
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              record.status,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: record.status == 'Failed'
                                    ? const Color(0xFFEF4444)
                                    : (record.status.contains('Unverified')
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        record.destination,
                        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDate(record.date),
                        style: TextStyle(fontSize: 11, color: colors.outline),
                      ),
                      if (record.details.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF182030) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            record.details,
                            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant, height: 1.3),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _formatDate(DateTime date) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(date.day)}/${p(date.month)}/${date.year}  ${p(date.hour)}:${p(date.minute)}';
  }

  Widget _settings() {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        Text(
          'Preferences',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5),
        ),
        const SizedBox(height: 4),
        Text(
          'Keep your printing experience simple and private.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 22),

        _section('APPEARANCE'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            secondary: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _brand.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.dark_mode_outlined, color: _brand, size: 20),
            ),
            title: const Text('Dark theme', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: const Text('Use a high-contrast dark interface', style: TextStyle(fontSize: 12)),
            value: widget.controller.darkMode,
            onChanged: widget.controller.setDarkMode,
            ),
          ),
        ),
        const SizedBox(height: 22),

        _section('SERVERS & HOSTS'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0078D4).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.dns_rounded, color: Color(0xFF0078D4), size: 20),
            ),
            title: const Text('Windows Print Hosts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(
              widget.controller.hosts.isEmpty
                  ? 'Add or pair Windows PCs on Wi-Fi'
                  : '${widget.controller.hosts.length} connected PC${widget.controller.hosts.length == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _openPrintHosts,
            ),
          ),
        ),
        const SizedBox(height: 22),

        _section('PRINTING METHODS'),
        _info(
          'Windows Shared & USB Printers',
          'Pairs securely with your Windows PC over HTTPS so USB-connected printers (including HP LaserJet Pro M12a) print reliably.',
        ),
        _info(
          'Direct Wi-Fi (IPP)',
          'Prints PDFs directly to Wi-Fi network printers with zero extra computer setup.',
        ),
        _info(
          'Android System Print',
          'Connects to built-in Android print services and vendor plugins.',
        ),
        const SizedBox(height: 18),

        _section('SUPPORTED DOCUMENTS'),
        _info('PDF • JPG • PNG', 'PDF files print at full vector quality. Photos scale cleanly to A4.'),
        _info('TXT • CSV • DOCX', 'Automatically converted to PDF. For complex layouts or Bengali text, export as PDF first.'),
        const SizedBox(height: 18),

        _section('PRIVACY & CREDENTIALS'),
        _info(
          'Encrypted On-Device Vault',
          'Pairing tokens and printer passwords stay encrypted in your phone\'s secure keystore. Zero cloud tracking.',
        ),
        const SizedBox(height: 24),

        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF182030) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'UNIVERSAL PRINT  •  v2.0.0',
              style: TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: colors.outline),
            ),
          ),
        ),
      ],
    );
  }

  Widget _info(String title, String description) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131926) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 5),
            Text(description, style: TextStyle(color: colors.onSurfaceVariant, height: 1.4, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _HeroPrinterIllustration extends StatelessWidget {
  const _HeroPrinterIllustration();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 135,
        height: 140,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Wi-Fi signal indicator with soft glow halo
          Positioned(
            top: 0,
            right: 28,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.wifi_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
          // 3D Isometric Desktop Printer
          Positioned(
            bottom: 6,
            right: 0,
            child: SizedBox(
              width: 125,
              height: 105,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Printer Body
                  Positioned(
                    top: 18,
                    left: 6,
                    right: 6,
                    height: 58,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFFFFFF), Color(0xFFE2E8F0)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Stack(
                        children: [
                          // Top face highlight
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 16,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.8),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                              ),
                            ),
                          ),
                          // Front paper output slot
                          Positioned(
                            bottom: 12,
                            left: 14,
                            right: 14,
                            height: 6,
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                          // Green power status LED
                          Positioned(
                            bottom: 21,
                            right: 14,
                            child: Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: const Color(0xFF22C55E),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF22C55E).withValues(alpha: 0.9),
                                    blurRadius: 4,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Paper sheet sticking out of top tray
                  Positioned(
                    top: 2,
                    left: 26,
                    right: 26,
                    height: 24,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 3,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Printed document sliding out forward from front slot
                  Positioned(
                    bottom: 0,
                    left: 20,
                    width: 74,
                    height: 46,
                    child: Transform(
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.002)
                        ..rotateX(0.28),
                      alignment: Alignment.topCenter,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.18),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 18,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: const Icon(
                                Icons.image_rounded,
                                size: 12,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              height: 2,
                              width: 32,
                              color: const Color(0xFF94A3B8),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              height: 2,
                              width: 50,
                              color: const Color(0xFFCBD5E1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
