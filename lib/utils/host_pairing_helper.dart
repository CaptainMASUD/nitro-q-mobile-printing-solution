import 'package:flutter/material.dart';
import '../models/pairing_qr_payload.dart';
import '../models/print_host.dart';
import '../screens/qr_scanner_screen.dart';
import '../services/app_controller.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_glass_popup.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';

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
    AppModal.showSmoothDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AppGlassDialog(
          maxWidth: 340,
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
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
      final openEditor = await AppModal.showSmoothDialog<bool>(
        context: context,
        builder: (_) => AppConfirmDialog(
          title: 'QR Pairing Failed',
          message:
              '$message\n\nCheck Wi-Fi connectivity with your PC and retry.',
          cancelLabel: 'Close',
          confirmLabel: 'Edit / Retry',
          icon: Icons.qr_code_scanner_rounded,
          accentColor: AppColors.danger,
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

          return AppGlassDialog(
            title: 'Pair Windows PC',
            subtitle: 'TLS Pinned Device Pairing',
            icon: Icons.key_rounded,
            accentColor: AppColors.windowsBlue,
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
                      'Check Universal Print Host on Windows for IP & PIN.',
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
                            borderRadius: BorderRadius.circular(13),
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
                  ],
                  if (statusError.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    AppGlassTile(
                      padding: const EdgeInsets.all(10),
                      borderRadius: 12,
                      tintColor: AppColors.danger
                          .withValues(alpha: isDark ? 0.16 : 0.08),
                      borderColor: AppColors.danger.withValues(alpha: 0.30),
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
            actions: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: pairing ? null : () => Navigator.pop(dlgCtx),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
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
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    icon: pairing
                        ? const InlineSpinner(size: 16, color: Colors.white)
                        : const Icon(Icons.lock_open_rounded, size: 17),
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
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Verify PC Certificate',
        message:
            'Confirm fingerprint matches "Network & Security" on ${machineName ?? host} ($host:$port):',
        confirmLabel: 'Trust & Pair',
        icon: Icons.verified_user_outlined,
        accentColor: AppColors.windowsBlue,
        extraContent: AppGlassTile(
          padding: const EdgeInsets.all(12),
          borderRadius: 12,
          child: SelectableText(
            fingerprintSha256,
            style: const TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    return confirmed == true;
  }
}
