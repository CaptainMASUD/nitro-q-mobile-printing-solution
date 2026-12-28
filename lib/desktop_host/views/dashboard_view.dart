import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostDashboardView extends StatefulWidget {
  const HostDashboardView({
    super.key,
    required this.snapshot,
    required this.serviceBusy,
    required this.onNavigate,
    this.onPrintDocument,
    required this.onStartService,
    required this.onStopService,
    required this.onRestartService,
    required this.onRotatePin,
    required this.onCopyText,
    required this.onRefresh,
  });

  final HostSnapshot snapshot;
  final bool serviceBusy;
  final ValueChanged<int> onNavigate;
  final VoidCallback? onPrintDocument;
  final VoidCallback onStartService;
  final VoidCallback onStopService;
  final VoidCallback onRestartService;
  final VoidCallback onRotatePin;
  final ValueChanged<String> onCopyText;
  final VoidCallback onRefresh;

  @override
  State<HostDashboardView> createState() => _HostDashboardViewState();
}

class _HostDashboardViewState extends State<HostDashboardView> {
  bool _pinCopied = false;
  bool _rotatingPin = false;
  Timer? _copiedTimer;
  Timer? _rotateTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _rotateTimer?.cancel();
    super.dispose();
  }

  void _handleCopyPin(String code) {
    widget.onCopyText(code);
    _copiedTimer?.cancel();
    setState(() => _pinCopied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _pinCopied = false);
    });
  }

  void _handleRotatePin() {
    widget.onRotatePin();
    _rotateTimer?.cancel();
    setState(() => _rotatingPin = true);
    _rotateTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _rotatingPin = false);
    });
  }

  Future<void> _showFullQrDialog(BuildContext context) async {
    final pairing = widget.snapshot.pairing;
    await AppModal.showSmoothDialog<void>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: 'Quick phone connection',
        subtitle:
            'Scan this QR code in the NitroQ mobile app or enter the 8-digit pairing PIN.',
        icon: Icons.qr_code_2_rounded,
        accentColor: NitroNeuColors.primaryPurple,
        maxWidth: 420,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HostQrPreview(base64Png: pairing.qrPngBase64, size: 220),
            const SizedBox(height: 16),
            NitroNeuWell(
              borderRadius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Text(
                formatSpacedPin(pairing.activePairingCode),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                  color: Theme.of(ctx).colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Active IP: ${pairing.selectedIp}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                widget.onNavigate(3);
              },
              child: const Text('Pairing settings'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final snapshot = widget.snapshot;
    final running = snapshot.isServiceRunning;
    final onlinePrinters = snapshot.printers.where((p) => p.isOnline).length;
    final activeJobs = snapshot.jobs.where((j) => j.isActive).length;
    final shareCount =
        snapshot.sharedFolders.where((s) => !s.isSpecial).length;
    final pairedCount = snapshot.pairing.pairedDevices.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1100;
        final twoColBottom = constraints.maxWidth >= 840;
        final metricCols = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 540
                ? 2
                : 1;

        final horizontalPad = wide ? 28.0 : 20.0;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(horizontalPad, 8, horizontalPad, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Centered Hero Section (matches reference layout)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: wide ? 6 : 4,
                    ),
                    child: Column(
                      children: [
                        NitroServiceStatusPill(
                          running: running,
                          label: running
                              ? 'Service running'
                              : 'Service ${snapshot.serviceStatus.toLowerCase()}',
                        ),
                        const SizedBox(height: 12),
                        Text(
                          snapshot.connectionInfo.machineName,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: wide ? 40 : 34,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.9,
                            height: 1.06,
                            color: NitroNeuColors.textPrimary(isDark),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          running
                              ? 'Ready for wireless printing  •  ${snapshot.pairing.selectedIp}'
                              : 'Background service stopped  •  ${snapshot.pairing.selectedIp}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w400,
                            color: NitroNeuColors.textSecondary(isDark),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            if (widget.onPrintDocument != null)
                              NitroPrimaryGradientButton(
                                onPressed: widget.onPrintDocument,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 26,
                                  vertical: 14,
                                ),
                                label: 'Print document',
                                icon: NitroAnimatedIcon(
                                  kind: NitroIconKind.printDocumentWhite,
                                  size: 20,
                                  isDark: isDark,
                                ),
                              ),
                            if (running) ...[
                              NitroNeuPillButton(
                                onPressed: widget.serviceBusy
                                    ? null
                                    : widget.onRestartService,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 13,
                                ),
                                label: 'Restart',
                                leading: NitroAnimatedIcon(
                                  kind: NitroIconKind.restart,
                                  size: 20,
                                  busy: widget.serviceBusy,
                                  isDark: isDark,
                                ),
                              ),
                              NitroNeuPillButton(
                                onPressed: widget.serviceBusy
                                    ? null
                                    : widget.onStopService,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 13,
                                ),
                                label: 'Stop',
                                leading: NitroAnimatedIcon(
                                  kind: NitroIconKind.stop,
                                  size: 20,
                                  isDark: isDark,
                                ),
                              ),
                            ] else
                              NitroNeuPillButton(
                                onPressed: widget.serviceBusy
                                    ? null
                                    : widget.onStartService,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 13,
                                ),
                                label: 'Start service',
                                leading: NitroAnimatedIcon(
                                  kind: NitroIconKind.restart,
                                  size: 20,
                                  busy: widget.serviceBusy,
                                  isDark: isDark,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 4 Equal-Width Statistics Cards
                  LayoutBuilder(
                    builder: (context, rowConstraints) {
                      const gap = 18.0;
                      final cardW =
                          (rowConstraints.maxWidth - gap * (metricCols - 1)) /
                              metricCols;

                      final printerSubtitle = snapshot.printers.isEmpty
                          ? 'None installed'
                          : (onlinePrinters == snapshot.printers.length
                              ? 'All ready'
                              : '$onlinePrinters ready');

                      final statItems = [
                        _StatCardSpec(
                          kind: NitroIconKind.printers,
                          count: '${snapshot.printers.length}',
                          label: snapshot.printers.length == 1
                              ? 'Printer'
                              : 'Printers',
                          subtitle: printerSubtitle,
                          busy: activeJobs > 0,
                          online: onlinePrinters > 0,
                          onTap: () => widget.onNavigate(1),
                        ),
                        _StatCardSpec(
                          kind: NitroIconKind.pairedDevices,
                          count: '$pairedCount',
                          label: pairedCount == 1
                              ? 'Paired device'
                              : 'Paired devices',
                          subtitle: pairedCount == 0
                              ? 'Scan QR to pair'
                              : null,
                          onTap: () => widget.onNavigate(3),
                        ),
                        _StatCardSpec(
                          kind: NitroIconKind.sharedFolderUser,
                          count: '$shareCount',
                          label: shareCount == 1
                              ? 'Shared folder'
                              : 'Shared folders',
                          subtitle: null,
                          onTap: () => widget.onNavigate(2),
                        ),
                        _StatCardSpec(
                          kind: NitroIconKind.printQueueDocs,
                          count: '${snapshot.jobs.length}',
                          label: 'Print queue',
                          subtitle: activeJobs > 0
                              ? '$activeJobs printing now'
                              : null,
                          busy: activeJobs > 0,
                          onTap: () => widget.onNavigate(4),
                        ),
                      ];

                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: statItems
                            .map(
                              (spec) => SizedBox(
                                width: cardW,
                                child: _NeuMetricCard(spec: spec),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),

                  const SizedBox(height: 18),

                  // Bottom Two Equal Panels
                  _buildBottomSection(
                    context,
                    isDark: isDark,
                    twoCol: twoColBottom,
                    availableWidth: constraints.maxWidth - horizontalPad * 2,
                    activeJobs: activeJobs,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomSection(
    BuildContext context, {
    required bool isDark,
    required bool twoCol,
    required double availableWidth,
    required int activeJobs,
  }) {
    final snapshot = widget.snapshot;
    final stackQr = twoCol ? (availableWidth < 960) : (availableWidth < 430);
    final compactTwoCol = twoCol && availableWidth < 1220;
    final qrBox = HostQrPreview(
      base64Png: snapshot.pairing.qrPngBase64,
      size: compactTwoCol ? 140 : 164,
    );
    final pinControls = Column(
      crossAxisAlignment:
          stackQr ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          '8-digit pairing PIN',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: NitroNeuColors.textSecondary(isDark),
          ),
        ),
        const SizedBox(height: 10),
        _PinCopyWell(
          pin: formatSpacedPin(snapshot.pairing.activePairingCode),
          copied: _pinCopied,
          isDark: isDark,
          onCopy: () => _handleCopyPin(snapshot.pairing.activePairingCode),
        ),
        const SizedBox(height: 14),
        NitroNeuPillButton(
          onPressed: _handleRotatePin,
          label: 'Rotate PIN',
          padding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 12,
          ),
          leading: NitroAnimatedIcon(
            kind: NitroIconKind.rotatePin,
            size: 19,
            busy: _rotatingPin,
            isDark: isDark,
          ),
        ),
      ],
    );

    final pairingPanel = NitroNeuCard(
      borderRadius: 30,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quick phone connection',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: NitroNeuColors.textPrimary(isDark),
                  ),
                ),
              ),
              _HeaderTextAction(
                label: 'Show full QR',
                iconKind: NitroIconKind.qrFrame,
                isDark: isDark,
                onTap: () => _showFullQrDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (stackQr)
            Center(
              child: Column(
                children: [
                  qrBox,
                  const SizedBox(height: 18),
                  pinControls,
                ],
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                qrBox,
                SizedBox(width: compactTwoCol ? 18 : 24),
                Expanded(child: pinControls),
              ],
            ),
        ],
      ),
    );

    final recentPanel = NitroNeuCard(
      borderRadius: 30,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent print activity',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: NitroNeuColors.textPrimary(isDark),
                  ),
                ),
              ),
              _HeaderTextAction(
                label: 'View all',
                iconKind: NitroIconKind.history,
                isDark: isDark,
                onTap: () => widget.onNavigate(4),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (snapshot.jobs.isEmpty)
            SizedBox(
              width: double.infinity,
              height: 174,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NitroEmptyPrinter3DIllustration(
                    size: 112,
                    isPrinting: activeJobs > 0,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No print jobs yet',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                      color: NitroNeuColors.textSecondary(isDark),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: snapshot.jobs.take(4).map((job) {
                final color = hostJobStatusColor(job.status);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: NitroNeuWell(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                job.documentName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: NitroNeuColors.textPrimary(isDark),
                                ),
                              ),
                              Text(
                                '${job.printerName} • ${job.clientName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: NitroNeuColors.textSecondary(isDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        HostStatusBadge(
                          label: job.status,
                          color: color,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );

    if (!twoCol) {
      return Column(
        children: [
          pairingPanel,
          const SizedBox(height: 18),
          recentPanel,
        ],
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: pairingPanel),
          const SizedBox(width: 20),
          Expanded(child: recentPanel),
        ],
      ),
    );
  }
}

class _StatCardSpec {
  const _StatCardSpec({
    required this.kind,
    required this.count,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.busy = false,
    this.online = true,
  });

  final NitroIconKind kind;
  final String count;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool busy;
  final bool online;
}

class _NeuMetricCard extends StatefulWidget {
  const _NeuMetricCard({required this.spec});

  final _StatCardSpec spec;

  @override
  State<_NeuMetricCard> createState() => _NeuMetricCardState();
}

class _NeuMetricCardState extends State<_NeuMetricCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: NitroNeuCard(
        interactive: true,
        borderRadius: 28,
        padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
        onTap: widget.spec.onTap,
        child: SizedBox(
          height: 84,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              NitroAnimatedIcon(
                kind: widget.spec.kind,
                size: 50,
                hovered: _hovered,
                busy: widget.spec.busy,
                isDark: isDark,
                online: widget.spec.online,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.spec.count,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 31,
                              fontWeight: FontWeight.w700,
                              height: 1.05,
                              letterSpacing: -0.6,
                              color: NitroNeuColors.textPrimary(isDark),
                            ),
                          ),
                        ),
                        AnimatedSlide(
                          offset: (!reduced && _hovered)
                              ? const Offset(0.18, 0)
                              : Offset.zero,
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 190),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 22,
                            color: NitroNeuColors.textSecondary(isDark)
                                .withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.spec.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: NitroNeuColors.textPrimary(isDark),
                      ),
                    ),
                    if (widget.spec.subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        widget.spec.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: NitroNeuColors.textSecondary(isDark),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderTextAction extends StatefulWidget {
  const _HeaderTextAction({
    required this.label,
    required this.iconKind,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final NitroIconKind iconKind;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_HeaderTextAction> createState() => _HeaderTextActionState();
}

class _HeaderTextActionState extends State<_HeaderTextAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NitroAnimatedIcon(
                kind: widget.iconKind,
                size: 18,
                hovered: _hovered,
                isDark: widget.isDark,
              ),
              const SizedBox(width: 7),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: widget.isDark
                      ? NitroNeuColors.lightPurple
                      : NitroNeuColors.primaryPurple,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PinCopyWell extends StatefulWidget {
  const _PinCopyWell({
    required this.pin,
    required this.copied,
    required this.isDark,
    required this.onCopy,
  });

  final String pin;
  final bool copied;
  final bool isDark;
  final VoidCallback onCopy;

  @override
  State<_PinCopyWell> createState() => _PinCopyWellState();
}

class _PinCopyWellState extends State<_PinCopyWell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onCopy,
        child: AnimatedScale(
          scale: (!reduced && _hovered) ? 1.02 : 1.0,
          duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            decoration: BoxDecoration(
              color: NitroNeuColors.surface(widget.isDark),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: widget.isDark
                    ? const [Color(0xFF212842), Color(0xFF1B2138)]
                    : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: NitroNeuColors.edgeHighlight(widget.isDark),
                width: 0.9,
              ),
              boxShadow: NitroNeuColors.buttonShadows(
                widget.isDark,
                hovered: _hovered,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.pin,
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: NitroNeuColors.textPrimary(widget.isDark),
                    ),
                  ),
                  const SizedBox(width: 14),
                  NitroAnimatedIcon(
                    kind: NitroIconKind.copy,
                    size: 20,
                    hovered: _hovered,
                    confirmed: widget.copied,
                    isDark: widget.isDark,
                  ),
                  if (widget.copied) ...[
                    const SizedBox(width: 6),
                    const Text(
                      'Copied',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF00C98D),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
