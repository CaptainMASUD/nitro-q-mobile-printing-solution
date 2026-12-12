import 'package:flutter/material.dart';
import '../models/pairing_qr_payload.dart';
import '../models/print_host.dart';
import '../services/app_controller.dart';
import '../services/windows_connector_service.dart';

class HostPairingHelper {
  const HostPairingHelper._();

  /// Pairs a Windows Print Host using an interactive dialog that supports
  /// either an 8-digit PIN (with explicit SHA-256 certificate verification)
  /// or a `universalprint://pair?...` QR/deep-link payload.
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

    final result = await showDialog<PrintHost>(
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
                  health.isOnline
                      ? HostHealthStatus.online
                      : HostHealthStatus.error,
                  message: health.message,
                  latencyMs: health.latencyMs,
                  osInfo: health.osInfo ?? paired.osInfo,
                  version: health.version,
                  discoveredPrinters: queues,
                );
                paired = controller.getHost(paired.id) ?? paired;
              } catch (_) {}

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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        icon: Icon(Icons.pin_outlined, size: 16),
                        label: Text('IP + PIN', style: TextStyle(fontSize: 12)),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        icon: Icon(Icons.link_rounded, size: 16),
                        label:
                            Text('QR / Link', style: TextStyle(fontSize: 12)),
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
                  const SizedBox(height: 14),
                  if (!useLinkMode) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: hostCtrl,
                            enabled: !pairing,
                            decoration: const InputDecoration(
                              labelText: 'PC IP Address',
                              hintText: '192.168.1.50',
                              prefixIcon: Icon(Icons.lan_outlined),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: portCtrl,
                            enabled: !pairing,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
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
                      'Find your PC IP and 8-digit PIN on the Dashboard or Device Pairing tab in Universal Print Host on Windows.',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: linkCtrl,
                      enabled: !pairing,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Pairing Link (from Copy Pairing Link)',
                        hintText:
                            'universalprint://pair?code=...&host=...&port=9123&cert=...',
                        prefixIcon: Icon(Icons.qr_code_2_rounded),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'On Windows Host -> Device Pairing -> click "Copy Pairing Link" or scan the QR code with your phone camera.',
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
                    child: OutlinedButton(
                      onPressed:
                          pairing ? null : () => Navigator.pop(dlgCtx),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: pairing ? null : submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: pairing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(pairing ? 'Pairing...' : 'Pair Securely'),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Trust & Pair'),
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
