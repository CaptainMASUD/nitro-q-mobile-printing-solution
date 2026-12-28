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
import '../widgets/nitro_mobile_artwork.dart';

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
                PrinterPulseLoader(
                  size: 76,
                  icon: payload.isSecureFileQr
                      ? Icons.verified_user_rounded
                      : Icons.qr_code_scanner_rounded,
                ),
                const SizedBox(height: 18),
                Text(
                  payload.isSecureFileQr
                      ? 'Authorizing Secure File Access...'
                      : 'Connecting to Windows PC...',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 6),
                Text(
                  payload.isSecureFileQr
                      ? 'Verifying single-use 60s token with ${payload.host}:${payload.port}'
                      : 'Pairing securely with ${payload.host}:${payload.port}',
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
      final paired = payload.isSecureFileQr
          ? await _executeSecureFilePairing(
              controller: controller,
              targetHost: payload.host,
              targetPort: payload.port,
              qrToken: payload.code,
              certSha: payload.certificateSha256,
              connector: connector,
            )
          : await _executePairing(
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
      if (payload.isSecureFileQr && context.mounted) {
        final hasPin = await controller.fileSecurity.hasFilePin();
        final needsServerSync = controller.needsServerFilePinSetup(paired.id);
        if ((!hasPin || needsServerSync) && context.mounted) {
          await promptSetFilePin(
            context,
            controller,
            host: paired,
            isSyncingExisting: hasPin && needsServerSync,
          );
        }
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
          title: payload.isSecureFileQr
              ? 'Secure File Authorization Failed'
              : 'QR Pairing Failed',
          message:
              '$message\n\nCheck Wi-Fi connectivity with your PC and ensure the QR has not expired (60s limit for file QR).',
          cancelLabel: 'Close',
          confirmLabel: 'Edit / Retry',
          icon: Icons.qr_code_scanner_rounded,
          iconWidget: const MobileHostClayIcon(
            kind: MobileHostIconKind.qrScan,
            size: 30,
          ),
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

  static Future<PrintHost> _executeSecureFilePairing({
    required AppController controller,
    required String targetHost,
    required int targetPort,
    required String qrToken,
    required String certSha,
    PrintHost? initialHost,
    String? discoveredMachineName,
    String? discoveredOs,
    required WindowsConnectorService connector,
  }) async {
    final normCert =
        WindowsConnectorService.normalizeCertificateFingerprint(certSha);
    final existing = initialHost ??
        controller.hosts.where((h) {
          final hFp = WindowsConnectorService.normalizeCertificateFingerprint(
            h.certificateSha256,
          );
          if (normCert.length == 64 && hFp == normCert) return true;
          return h.host.toLowerCase() == targetHost.toLowerCase() &&
              h.port == targetPort;
        }).firstOrNull;

    if (existing == null || existing.authToken.isEmpty) {
      throw FileAccessSecurityException(
        'Pair this Windows PC using Standard Printer QR or PIN first before activating Secure File Access.',
        statusCode: 401,
        code: 'PAIR_FIRST_REQUIRED',
      );
    }

    final candidateHost = existing.copyWith(
      host: targetHost,
      port: targetPort,
      certificateSha256:
          certSha.isNotEmpty ? certSha : existing.certificateSha256,
      secure: true,
      osInfo: discoveredOs ?? existing.osInfo,
    );

    var authorized = await controller.pairHostForFileAccess(
      candidateHost,
      qrToken: qrToken,
      connector: connector,
    );

    try {
      final queues = await connector.listPrinters(
        authorized.host,
        authorized.port,
        authToken: authorized.authToken,
        secure: true,
        certificateSha256: authorized.certificateSha256,
      );
      await controller.updateHostStatus(
        authorized.id,
        HostHealthStatus.online,
        discoveredPrinters: queues,
      );
      authorized = controller.getHost(authorized.id) ?? authorized;
    } catch (_) {}

    return authorized;
  }

  /// Prompts the user to create a secondary File Access PIN (4–8 digits,
  /// completely separate from the Windows PC pairing PIN) stored hashed in secure storage.
  static Future<bool> promptSetFilePin(
    BuildContext context,
    AppController controller, {
    PrintHost? host,
    bool isSyncingExisting = false,
  }) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errMsg;
    var saved = false;

    await AppModal.showSmoothDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppGlassDialog(
          title: isSyncingExisting
              ? 'Confirm File Access PIN for This PC'
              : 'Set Mobile File Access PIN',
          subtitle: isSyncingExisting
              ? 'Confirm or update your 4–8 digit File Access PIN so this Windows PC can verify unlock requests securely.'
              : 'Protects shared PC folders on this phone and auto-locks after inactivity. Normal printing never requires this PIN.',
          icon: Icons.pin_rounded,
          accentColor: AppColors.indigoAccent,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 8,
                decoration: const InputDecoration(
                  labelText: 'File Access PIN (4–8 digits)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 8,
                decoration: const InputDecoration(
                  labelText: 'Confirm File Access PIN',
                  counterText: '',
                ),
              ),
              if (errMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  errMsg!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                final pin = pinCtrl.text.trim();
                if (pin != confirmCtrl.text.trim()) {
                  setModalState(() => errMsg = 'PIN entries do not match.');
                  return;
                }
                final error = await controller.fileSecurity.setFilePin(pin);
                if (error != null) {
                  setModalState(() => errMsg = error);
                  return;
                }
                if (host != null && host.authToken.isNotEmpty) {
                  try {
                    final bioKey = await controller.fileSecurity
                        .getOrCreateBiometricUnlockKey();
                    final sessionToken = await controller.storage
                        .getFileSessionToken(host.id);
                    await const WindowsConnectorService().registerFilePin(
                      host,
                      filePin: pin,
                      biometricKey: bioKey,
                      sessionToken: sessionToken,
                      deviceId: host.deviceId,
                    );
                    controller.markServerFilePinConfigured(host.id);
                  } catch (srvErr) {
                    setModalState(
                      () => errMsg = srvErr
                          .toString()
                          .replaceFirst('Exception: ', ''),
                    );
                    return;
                  }
                }
                saved = true;
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.lock_rounded, size: 16),
              label: const Text('Save File PIN'),
            ),
          ),
        ),
      ),
    );
    pinCtrl.dispose();
    confirmCtrl.dispose();
    return saved;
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

          Future<void> submit() async {
            String targetHost;
            int targetPort;
            String pairingCode;
            String certSha;

            var isSecureFileQr = false;
            if (useLinkMode) {
              final payload = PairingQrPayload.tryParse(linkCtrl.text.trim());
              if (payload == null) {
                setDlgState(() {
                  statusError =
                      'Enter a valid universalprint://pair?... or universalprint://file-pair?... link.';
                });
                return;
              }
              isSecureFileQr = payload.isSecureFileQr;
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

              final paired = isSecureFileQr
                  ? await _executeSecureFilePairing(
                      controller: controller,
                      targetHost: targetHost,
                      targetPort: targetPort,
                      qrToken: pairingCode,
                      certSha: certSha,
                      initialHost: initialHost,
                      discoveredMachineName: discoveredMachineName,
                      discoveredOs: discoveredOs,
                      connector: connector,
                    )
                  : await _executePairing(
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
            subtitle: 'Secure PC pairing',
            icon: Icons.key_rounded,
            iconWidget: const MobileHostClayIcon(
              kind: MobileHostIconKind.pairingKey,
              size: 26,
            ),
            accentColor: AppColors.windowsBlue,
            content: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF131A2E)
                          : const Color(0xFFE7ECF8),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.cardBorder(isDark),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _PairModeTab(
                            label: 'IP + PIN',
                            icon: Icons.pin_outlined,
                            selected: !useLinkMode,
                            enabled: !pairing,
                            onTap: () => setDlgState(() {
                              useLinkMode = false;
                              statusError = '';
                            }),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _PairModeTab(
                            label: 'QR / Link',
                            icon: Icons.link_rounded,
                            selected: useLinkMode,
                            enabled: !pairing,
                            onTap: () => setDlgState(() {
                              useLinkMode = true;
                              statusError = '';
                            }),
                          ),
                        ),
                      ],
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: codeCtrl,
                      enabled: !pairing,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 4.5,
                      ),
                      decoration: const InputDecoration(
                        labelText: '8-Digit Pairing PIN',
                        hintText: '12345678',
                        counterText: '',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
                        icon: const MobileButtonClayBadge(
                          child: MobileHostClayIcon(
                            kind: MobileHostIconKind.qrScan,
                            size: 16,
                          ),
                        ),
                        label: const Text(
                          'Open Camera to Scan QR',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: linkCtrl,
                      enabled: !pairing,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: 'Or Paste Pairing Link',
                        hintText:
                            'universalprint://pair?code=...&host=...&port=9123&cert=...',
                        prefixIcon: Icon(Icons.qr_code_2_rounded, size: 18),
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
                  child: Container(
                    height: 44,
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
                              const Color(0xFF0040C0).withValues(alpha: 0.24),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: pairing ? null : submit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              pairing
                                  ? const InlineSpinner(
                                      size: 16,
                                      color: Colors.white,
                                    )
                                  : const Icon(
                                      Icons.lock_open_rounded,
                                      size: 17,
                                      color: Colors.white,
                                    ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    pairing ? 'Pairing...' : 'Pair Securely',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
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

    if (result != null && result.hasFileAccess && context.mounted) {
      final hasPin = await controller.fileSecurity.hasFilePin();
      final needsServerSync = controller.needsServerFilePinSetup(result.id);
      if ((!hasPin || needsServerSync) && context.mounted) {
        await promptSetFilePin(
          context,
          controller,
          host: result,
          isSyncingExisting: hasPin && needsServerSync,
        );
      }
    }

    return result;
  }

  /// Handles an incoming `universalprint://pair?...` or `universalprint://file-pair?...` deep link.
  static Future<PrintHost?> handlePairingLink(
    BuildContext context, {
    required AppController controller,
    required String rawLink,
    WindowsConnectorService connector = const WindowsConnectorService(),
  }) {
    final parsed = PairingQrPayload.tryParse(rawLink);
    if (parsed != null &&
        parsed.isSecureFileQr &&
        WindowsConnectorService.normalizeCertificateFingerprint(
                parsed.certificateSha256)
            .length ==
            64) {
      return _pairWithProgressDialog(
        context,
        controller: controller,
        payload: parsed,
        rawPayload: rawLink,
        connector: connector,
      );
    }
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

class _PairModeTab extends StatelessWidget {
  const _PairModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? const Color(0xFF212B49) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: (isDark ? Colors.black : const Color(0xFF6B7AA8))
                        .withValues(alpha: isDark ? 0.24 : 0.14),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
