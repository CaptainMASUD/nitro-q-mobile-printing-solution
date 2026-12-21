import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../widgets/host_ui_widgets.dart';

class HostDashboardView extends StatelessWidget {
  const HostDashboardView({
    super.key,
    required this.snapshot,
    required this.serviceBusy,
    required this.onNavigate,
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
  final VoidCallback onStartService;
  final VoidCallback onStopService;
  final VoidCallback onRestartService;
  final VoidCallback onRotatePin;
  final ValueChanged<String> onCopyText;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final running = snapshot.isServiceRunning;
    final onlinePrinters = snapshot.printers.where((p) => p.isOnline).length;
    final activeJobs = snapshot.jobs.where((j) => j.isActive).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        // Hero Banner matching NitroQ mobile gradient card aesthetic
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: running
                  ? const [Color(0xFF2E4CEE), Color(0xFF4F6BFF), Color(0xFF6366F1)]
                  : const [Color(0xFF334155), Color(0xFF1E293B)],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: (running ? AppColors.brand : Colors.black)
                    .withValues(alpha: 0.22),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Wrap(
            spacing: 20,
            runSpacing: 16,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: running
                                      ? const Color(0xFF4ADE80)
                                      : const Color(0xFFFCA5A5),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Service: ${snapshot.serviceStatus}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      snapshot.connectionInfo.machineName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      running
                          ? 'Ready for wireless printing from phones and tablets on Wi-Fi (${snapshot.pairing.selectedIp}).'
                          : 'Background print service is turned off. Start it so your phone can find this PC.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (!running)
                    ElevatedButton.icon(
                      onPressed: serviceBusy ? null : onStartService,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.brand,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: const Text('Start Service',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    )
                  else ...[
                    ElevatedButton.icon(
                      onPressed: serviceBusy ? null : onRestartService,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.brand,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('Restart Service',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    OutlinedButton.icon(
                      onPressed: serviceBusy ? null : onStopService,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.stop_rounded, size: 18),
                      label: const Text('Stop',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // KPI Metric Strip
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final cols = width >= 920
                ? 4
                : width >= 540
                    ? 2
                    : 1;
            const spacing = 14.0;
            final itemWidth = (width - spacing * (cols - 1)) / cols;
            final cards = [
              HostMetricTile(
                icon: Icons.print_rounded,
                label: 'Printers',
                value: '${snapshot.printers.length}',
                subtitle: '$onlinePrinters ready to print',
                accentColor: AppColors.brand,
                onTap: () => onNavigate(1),
              ),
              HostMetricTile(
                icon: Icons.devices_rounded,
                label: 'Paired Devices',
                value: '${snapshot.pairing.pairedDevices.length}',
                subtitle: 'Connected phones',
                accentColor: AppColors.success,
                onTap: () => onNavigate(3),
              ),
              HostMetricTile(
                icon: Icons.folder_shared_rounded,
                label: 'Shared Folders',
                value:
                    '${snapshot.sharedFolders.where((s) => !s.isSpecial).length}',
                subtitle: 'Network folders',
                accentColor: AppColors.windowsBlue,
                onTap: () => onNavigate(2),
              ),
              HostMetricTile(
                icon: Icons.receipt_long_rounded,
                label: 'Print Queue',
                value: '${snapshot.jobs.length}',
                subtitle: activeJobs > 0
                    ? '$activeJobs printing now'
                    : 'All recent jobs finished',
                accentColor: AppColors.indigoAccent,
                onTap: () => onNavigate(4),
              ),
            ];
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: cards
                  .map((c) => SizedBox(width: itemWidth, child: c))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 22),

        // Lower Two-Column Panel: Quick Pairing & Recent Activity
        LayoutBuilder(
          builder: (context, constraints) {
            final twoCol = constraints.maxWidth >= 840;
            final pairingCard = AppSurfaceCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    'QUICK PHONE CONNECTION',
                    trailing: TextButton.icon(
                      onPressed: () => onNavigate(3),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                      label: const Text('Show Full QR'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 20,
                    runSpacing: 16,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      HostQrPreview(
                        base64Png: snapshot.pairing.qrPngBase64,
                        size: 148,
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 210, maxWidth: 320),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '8-Digit Pairing PIN',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            InkWell(
                              onTap: () => onCopyText(
                                  snapshot.pairing.activePairingCode),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: colors.primary
                                          .withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      formatSpacedPin(
                                          snapshot.pairing.activePairingCode),
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.5,
                                        color: colors.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Icon(Icons.copy_rounded,
                                        size: 17, color: colors.primary),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Active IP: ${snapshot.pairing.selectedIp}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: onRotatePin,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Rotate PIN'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );

            final recentJobsCard = AppSurfaceCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    'RECENT PRINT ACTIVITY',
                    trailing: TextButton.icon(
                      onPressed: () => onNavigate(4),
                      icon: const Icon(Icons.history_rounded, size: 17),
                      label: const Text('View All'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (snapshot.jobs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.print_disabled_rounded,
                                size: 34, color: colors.onSurfaceVariant),
                            const SizedBox(height: 8),
                            Text(
                              'No print jobs recorded yet.',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ...snapshot.jobs.take(5).map((job) {
                      final color = hostJobStatusColor(job.status);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest
                                .withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.description_rounded,
                                  size: 18, color: color),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      job.documentName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      '${job.printerName} • ${job.clientName}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: colors.onSurfaceVariant,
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
                    }),
                ],
              ),
            );

            if (!twoCol) {
              return Column(
                children: [
                  pairingCard,
                  const SizedBox(height: 16),
                  recentJobsCard,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: pairingCard),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: recentJobsCard),
              ],
            );
          },
        ),
      ],
    );
  }
}
