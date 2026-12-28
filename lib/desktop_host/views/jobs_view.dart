import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostJobsView extends StatefulWidget {
  const HostJobsView({
    super.key,
    required this.jobs,
    required this.onRefresh,
    required this.onPauseJob,
    required this.onResumeJob,
    required this.onCancelJob,
    required this.onClearHistory,
  });

  final List<HostJobItem> jobs;
  final VoidCallback onRefresh;
  final ValueChanged<String> onPauseJob;
  final ValueChanged<String> onResumeJob;
  final ValueChanged<String> onCancelJob;
  final Future<void> Function() onClearHistory;

  @override
  State<HostJobsView> createState() => _HostJobsViewState();
}

class _HostJobsViewState extends State<HostJobsView> {
  String _filter = 'All';
  String _query = '';

  List<HostJobItem> get _filtered {
    return widget.jobs.where((j) {
      if (_filter == 'Active' && !j.isActive) return false;
      if (_filter == 'Completed' &&
          j.status.toLowerCase() != 'completed' &&
          j.status.toLowerCase() != 'senttoprinter') {
        return false;
      }
      if (_filter == 'Failed' && !j.isFailed) return false;
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        return j.documentName.toLowerCase().contains(q) ||
            j.printerName.toLowerCase().contains(q) ||
            j.clientName.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> _confirmClear() async {
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => const AppConfirmDialog(
        title: 'Clear Print History?',
        message:
            'Remove finished and old print job history from this PC?',
        confirmLabel: 'Clear History',
        isDestructive: true,
        icon: Icons.delete_sweep_rounded,
      ),
    );
    if (confirmed == true) {
      await widget.onClearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = _filtered;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Print Queue & History',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'See live print progress and pause, resume, or cancel print jobs.',
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 220,
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Search jobs or printers...',
                      prefixIcon: Icon(Icons.search_rounded, size: 17),
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                NitroNeuPillButton(
                  onPressed: widget.onRefresh,
                  leading: const NitroAnimatedIcon(
                    kind: NitroIconKind.refresh,
                    size: 16,
                  ),
                  label: 'Refresh',
                ),
                const SizedBox(width: 8),
                NitroNeuPillButton(
                  onPressed: widget.jobs.isEmpty ? null : _confirmClear,
                  leading: const NitroAnimatedIcon(
                    kind: NitroIconKind.clearTrash,
                    size: 17,
                    hoverable: true,
                  ),
                  label: 'Clear',
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ['All', 'Active', 'Completed', 'Failed'].map((f) {
            return ChoiceChip(
              label: Text(f),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        if (items.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            child: Column(
              children: [
                const NitroEmptyPrinter3DIllustration(size: 100),
                const SizedBox(height: 10),
                const Text(
                  'No print jobs yet',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          )
        else
          ...items.map((job) {
            final statusColor = hostJobStatusColor(job.status);
            final pagesLabel = job.totalPages > 0
                ? '${job.pagesPrinted}/${job.totalPages} pg'
                : '${job.copies} copy';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? 0.08
                                : 0.85,
                          ),
                        ),
                      ),
                      child: NitroAnimatedIcon(
                        kind: NitroIconKind.printQueueDocs,
                        size: 28,
                        busy: job.canPause,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                job.documentName,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              HostStatusBadge(
                                  label: job.status, color: statusColor),
                              if (job.priority.toLowerCase() != 'normal')
                                HostStatusBadge(
                                  label: job.priority,
                                  color: AppColors.indigoAccent,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${job.printerName}  •  From ${job.clientName}  •  $pagesLabel  •  ${formatHostBytes(job.sizeBytes)}  •  ${formatHostDateTime(job.submittedAt)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (job.errorMessage != null &&
                              job.errorMessage!.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              job.errorMessage!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (job.canPause)
                      IconButton(
                        tooltip: 'Pause Job',
                        onPressed: () => widget.onPauseJob(job.id),
                        icon: const Icon(Icons.pause_circle_outline_rounded,
                            color: AppColors.warning),
                      ),
                    if (job.canResume)
                      IconButton(
                        tooltip: 'Resume Job',
                        onPressed: () => widget.onResumeJob(job.id),
                        icon: const Icon(Icons.play_circle_outline_rounded,
                            color: AppColors.success),
                      ),
                    if (job.canCancel)
                      IconButton(
                        tooltip: 'Cancel Job',
                        onPressed: () => widget.onCancelJob(job.id),
                        icon: const NitroAnimatedIcon(
                          kind: NitroIconKind.clearTrash,
                          size: 20,
                          hoverable: true,
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
