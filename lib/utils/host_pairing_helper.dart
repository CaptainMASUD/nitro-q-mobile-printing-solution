import 'package:flutter/material.dart';
import '../models/pairing_qr_payload.dart';
import '../models/print_host.dart';
import '../screens/qr_scanner_screen.dart';
import '../services/app_controller.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';
import '../widgets/app_ui_kit.dart';

class HostPairingHelper {
  const HostPairingHelper._();

  /// Opens the live camera QR scanner and connects/pairs the Windows Print Host
  /// immediately once a valid `universalprint://pair?...` QR code is scanned.
  static Future<PrintHost?> scanAndPairWithCamera(
    BuildContext context, {
    required AppController controller,
    WindowsConnectorService connector = const WindowsConnectorService(),
  }) async {
    final scanResult = await AppRoute.push<QrScanResult>(
      context,
      const QrScannerScreen(),
    );

    if (scanResult == null || !context.mounted) return null;

    if (scanResult.openManualEntry) {
      return showPairDialog(
        context,
        controller: controller,
        connector: connector,
      );
    }

    final rawPayload = scanResult.rawPayload;
    if (rawPayload == null || rawPayload.isEmpty) return null;

    final parsed = PairingQrPayload.tryParse(rawPayload);
    if (parsed == null) return null;

    final hasValidCert = WindowsConnectorService.normalizeCertificateFingerprint(
              parsed.certificateSha256,
            ).length ==
            64 &&
        parsed.certificateSha256.toLowerCase() != 'unavailable';

    if (!hasValidCert) {
      return showPairDialog(
        context,
        controller: controller,
        initialLink: rawPayload,
        connector: connector,
      );
    }

    return _pairWithProgressDialog(
      context,
      controller: controller,
      payload: parsed,
      rawPayload: rawPayload,
      connector: connector,
    );
  }

  static Future<PrintHost?> _pairWithProgressDialog(
    BuildContext context, {
    required AppController controller,
    required PairingQrPayload payload,
    required String rawPayload,
    required WindowsConnectorService connector,
  }) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PrinterPulseLoader(
                  size: 76,
                  icon: Icons.qr_code_scanner_rounded,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Connecting to Windows PC...',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pairing securely with ${payload.host}:${payload.port}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      final paired = await _executePairing(
        controller: controller,
        targetHost: payload.host,
        targetPort: payload.port,
        pairingCode: payload.code,
        certSha: payload.certificateSha256,
        connector: connector,
      );
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      return paired;
    } catch (err) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (!context.mounted) return null;

      final message = err.toString().replaceFirst('Exception: ', '');
      final openEditor = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Row(
            children: [
              HeroIconBadge(
                icon: Icons.qr_code_scanner_rounded,
                size: 54,
                color: AppColors.danger,
                badgeIcon: Icons.error_outline_rounded,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'QR Pairing Failed',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
              ),
            ],
          ),
          content: Text(
            '$message\n\nMake sure your phone is on the same Wi-Fi as the Server PC and try again or edit the link.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Edit / Retry'),
            ),
          ],
        ),
      );

      if (openEditor == true && context.mounted) {
        return showPairDialog(
          context,
          controller: controller,
          initialLink: rawPayload,
          connector: connector,
        );
      }
      return null;
    }
  }

  static Future<PrintHost> _executePairing({
    required AppController controller,
    required String targetHost,
    required int targetPort,
    required String pairingCode,
    required String certSha,
    PrintHost? initialHost,
    String? discoveredMachineName,
    String? discoveredOs,
    required WindowsConnectorService connector,
  }) async {
    final existing = initialHost ??
        controller.hosts
            .where(
              (h) =>
                  h.host.toLowerCase() == targetHost.toLowerCase() &&
                  h.port == targetPort,
            )
            .firstOrNull;

    final candidateHost = existing != null
        ? existing.copyWith(
            name: (discoveredMachineName != null &&
                    discoveredMachineName.isNotEmpty &&
                    existing.name.startsWith('Windows PC'))
                ? discoveredMachineName
                : existing.name,
            certificateSha256: certSha,
            secure: true,
            osInfo: discoveredOs ?? existing.osInfo,
          )
        : PrintHost(
            id: 'host_${targetHost.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}_$targetPort',
            name: (discoveredMachineName != null &&
                    discoveredMachineName.isNotEmpty)
                ? discoveredMachineName
                : 'Windows PC ($targetHost)',
            host: targetHost,
            port: targetPort,
            siteLabel: 'Local Network',
            secure: true,
            certificateSha256: certSha,
            osInfo: discoveredOs,
          );

    await controller.saveHost(candidateHost);
    var paired = await controller.pairHost(candidateHost, pairingCode);

    // Probe health & installed printer queues immediately
    try {
      final health = await connector.checkStatus(
        paired.host,
        paired.port,
        authToken: paired.authToken,
        secure: true,
        certificateSha256: paired.certificateSha256,
      );
      final queues = await connector.listPrinters(
        paired.host,
        paired.port,
        authToken: paired.authToken,
        secure: true,
        certificateSha256: paired.certificateSha256,
      );
      await controller.updateHostStatus(
        paired.id,
        health.isOnline ? HostHealthStatus.online : HostHealthStatus.error,
        message: health.message,
        latencyMs: health.latencyMs,
        osInfo: health.osInfo ?? paired.osInfo,
        version: health.version,
        discoveredPrinters: queues,
      );
      paired = controller.getHost(paired.id) ?? paired;
    } catch (_) {}

    return paired;
  }

  /// Pairs a Windows Print Host using an interactive dialog that supports
  /// either an 8-digit PIN (with explicit SHA-256 certificate verification),
  /// camera QR scan, or a `universalprint://pair?...` deep-link payload.
  static Future<PrintHost?> showPairDialog(
    BuildContext context, {
    required AppController controller,
    PrintHost? initialHost,
    String initialIp = '',
    int initialPort = 9123,
    String? initialLink,
    WindowsConnectorService connector = const WindowsConnectorService(),
  }) async {
    final parsedInitial =
        initialLink != null ? PairingQrPayload.tryParse(initialLink) : null;

    final hostCtrl = TextEditingController(
      text: parsedInitial?.host ??
          initialHost?.host ??
          (initialIp.isNotEmpty ? initialIp : '192.168.0.209'),
    );
    final portCtrl = TextEditingController(
      text: (parsedInitial?.port ?? initialHost?.port ?? initialPort).toString(),
    );
    final codeCtrl = TextEditingController(text: parsedInitial?.code ?? '');
    final linkCtrl = TextEditingController(text: initialLink ?? '');

    var knownCertSha = parsedInitial?.certificateSha256 ??
        initialHost?.certificateSha256 ??
        '';
    if (knownCertSha.toLowerCase() == 'unavailable') {
      knownCertSha = '';
    }

    var useLinkMode = initialLink != null;
    var pairing = false;
    String statusError = '';

    final result = await AppModal.showSmoothDialog<PrintHost>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final colors = Theme.of(ctx).colorScheme;

          Future<void> submit() async {
            String targetHost;
            int targetPort;
            String pairingCode;
            String certSha;

            if (useLinkMode) {
              final payload = PairingQrPayload.tryParse(linkCtrl.text.trim());
              if (payload == null) {
                setDlgState(() {
                  statusError =
                      'Enter a valid universalprint://pair?... link from the Windows Host.';
                });
                return;
              }
              targetHost = payload.host;
              targetPort = payload.port;
              pairingCode = payload.code;
              certSha = payload.certificateSha256;
              if (certSha.toLowerCase() == 'unavailable') certSha = '';
            } else {
              targetHost = hostCtrl.text.trim();
              targetPort = int.tryParse(portCtrl.text.trim()) ?? 9123;
              pairingCode = codeCtrl.text.trim();
              certSha = knownCertSha;
              if (initialHost != null &&
                  initialHost.host.trim() != targetHost &&
                  WindowsConnectorService.normalizeCertificateFingerprint(
                          certSha) ==
                      WindowsConnectorService.normalizeCertificateFingerprint(
                          initialHost.certificateSha256)) {
                certSha = '';
              }

              if (targetHost.isEmpty ||
                  targetHost.contains(' ') ||
                  targetHost.contains('://')) {
                setDlgState(() {
                  statusError = 'Enter a valid Windows PC IP address or hostname.';
                });
                return;
              }
              if (pairingCode.isEmpty) {
                setDlgState(() {
                  statusError =
                      'Enter the 8-digit pairing PIN shown on your Windows PC.';
                });
                return;
              }
            }

            setDlgState(() {
              pairing = true;
              statusError = '';
            });

            try {
              String? discoveredMachineName;
              String? discoveredOs;

              if (WindowsConnectorService.normalizeCertificateFingerprint(
                          certSha)
                      .length !=
                  64) {
                final inspected = await connector.inspectHostCertificate(
                  targetHost,
                  targetPort,
                );
                discoveredMachineName = inspected.machineName;
                discoveredOs = inspected.os;

                if (!ctx.mounted) return;
                final approved = await _confirmCertificateFingerprint(
                  ctx,
                  host: targetHost,
                  port: targetPort,
                  machineName: discoveredMachineName,
                  fingerprintSha256: inspected.fingerprintSha256,
                );
                if (!approved) {
                  if (ctx.mounted) {
                    setDlgState(() {
                      pairing = false;
                      statusError =
                          'Pairing cancelled. Certificate fingerprint was not confirmed.';
                    });
                  }
                  return;
                }
                certSha = inspected.fingerprintSha256;
              }

              final paired = await _executePairing(
                controller: controller,
                targetHost: targetHost,
                targetPort: targetPort,
                pairingCode: pairingCode,
                certSha: certSha,
                initialHost: initialHost,
                discoveredMachineName: discoveredMachineName,
                discoveredOs: discoveredOs,
                connector: connector,
              );

              if (dlgCtx.mounted) {
                Navigator.pop(dlgCtx, paired);
              }
            } catch (err) {
              if (ctx.mounted) {
                setDlgState(() {
                  pairing = false;
                  statusError = err.toString().replaceFirst('Exception: ', '');
                });
              }
            }
          }

          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.key_rounded,
                      color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pair Windows PC',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 17),
                      ),
                      Text(
                        'TLS Pinned Device Pairing',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.normal,
                            color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(
                          value: false,
                          icon: Icon(Icons.pin_outlined, size: 16),
                          label: Text(
                            'IP + PIN',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          icon: Icon(Icons.link_rounded, size: 16),
                          label: Text(
                            'QR / Link',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                      selected: {useLinkMode},
                      onSelectionChanged: pairing
                          ? null
                          : (val) => setDlgState(() {
                                useLinkMode = val.first;
                                statusError = '';
                              }),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (!useLinkMode) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 7,
                          child: TextField(
                            controller: hostCtrl,
                            enabled: !pairing,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'PC IP Address',
                              hintText: '192.168.1.50',
                              prefixIcon: Icon(Icons.lan_outlined, size: 19),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: portCtrl,
                            enabled: !pairing,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Port',
                              hintText: '9123',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      enabled: !pairing,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 6,
                      ),
                      decoration: const InputDecoration(
                        labelText: '8-Digit Pairing PIN',
                        hintText: '12345678',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Enter the IP and 8-digit PIN shown in Universal Print Host on Windows.',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: pairing
                            ? null
                            : () async {
                                final scan = await AppRoute.push<QrScanResult>(
                                  ctx,
                                  const QrScannerScreen(),
                                );
                                if (scan?.rawPayload != null && ctx.mounted) {
                                  linkCtrl.text = scan!.rawPayload!;
                                  await submit();
                                }
                              },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                        label: const Text(
                          'Open Camera to Scan QR',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: linkCtrl,
                      enabled: !pairing,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Or Paste Pairing Link',
                        hintText:
                            'universalprint://pair?code=...&host=...&port=9123&cert=...',
                        prefixIcon: Icon(Icons.qr_code_2_rounded),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'On Windows Host -> Device Pairing -> scan the QR code with the button above or click "Copy Pairing Link".',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (statusError.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF321315)
                            : const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusError,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFF87171)
                              : const Color(0xFF991B1B),
                        ),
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
                    flex: 2,
                    child: OutlinedButton(
                      onPressed:
                          pairing ? null : () => Navigator.pop(dlgCtx),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Cancel',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      onPressed: pairing ? null : submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: pairing
                          ? const InlineSpinner(size: 16, color: Colors.white)
                          : const Icon(Icons.lock_open_rounded, size: 18),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          pairing ? 'Pairing...' : 'Pair Securely',
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      hostCtrl.dispose();
      portCtrl.dispose();
      codeCtrl.dispose();
      linkCtrl.dispose();
    });

    return result;
  }

  /// Handles an incoming `universalprint://pair?...` deep link or QR payload.
  static Future<PrintHost?> handlePairingLink(
    BuildContext context, {
    required AppController controller,
    required String rawLink,
    WindowsConnectorService connector = const WindowsConnectorService(),
  }) {
    return showPairDialog(
      context,
      controller: controller,
      initialLink: rawLink,
      connector: connector,
    );
  }

  static Future<bool> _confirmCertificateFingerprint(
    BuildContext context, {
    required String host,
    required int port,
    String? machineName,
    required String fingerprintSha256,
  }) async {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Row(
          children: [
            Icon(Icons.verified_user_outlined, color: Color(0xFF0078D4)),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Verify PC Certificate',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm this matches the SHA-256 fingerprint under "Network & Security" on ${machineName ?? host} ($host:$port):',
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                fingerprintSha256,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Cancel',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Trust & Pair',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return confirmed == true;
  }
}
