import 'package:flutter/material.dart';
import '../models/print_job_options.dart';
import '../models/print_record.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../utils/user_friendly_error.dart';
import 'app_glass_popup.dart';
import 'app_loaders.dart';

/// Orders active and queued jobs in real dispatch sequence:
/// 1. Currently printing / preparing jobs
/// 2. Queued, offline-waiting, or paused jobs sorted by priority (Urgent -> Low), then FIFO
/// 3. Scheduled future jobs sorted by earliest scheduled time
List<PrintRecord> sortLivePrintQueue(List<PrintRecord> history) {
  final active = history.where((r) => r.isActiveQueueItem).toList();
  int bucket(PrintRecord r) {
    final s = r.status.trim().toLowerCase();
    if (s == 'printing' || s == 'spooling' || s == 'processing') return 0;
    if (r.isScheduled) return 2;
    return 1;
  }

  active.sort((a, b) {
    final ba = bucket(a);
    final bb = bucket(b);
    if (ba != bb) return ba.compareTo(bb);
    if (ba == 2) {
      final sa = a.scheduledAt ?? a.date;
      final sb = b.scheduledAt ?? b.date;
      return sa.compareTo(sb);
    }
    final prioCmp = b.priority.weight.compareTo(a.priority.weight);
    if (prioCmp != 0) return prioCmp;
    return a.date.compareTo(b.date);
  });
  return active;
}

(Color, IconData) liveJobVisuals(PrintRecord record) {
  if (record.isFailed || record.isCancelled) {
    return (AppColors.danger, Icons.error_outline_rounded);
  }
  if (record.isPaused) {
    return (AppColors.warning, Icons.pause_circle_rounded);
  }
  if (record.isScheduled) {
    return (const Color(0xFF8B5CF6), Icons.schedule_rounded);
  }
  if (record.isOffline) {
    return (AppColors.indigoAccent, Icons.cloud_off_rounded);
  }
  if (record.isActiveQueueItem) {
    return (AppColors.brand, Icons.print_rounded);
  }
  if (record.confirmedPrinted) {
    return (AppColors.success, Icons.verified_rounded);
  }
  return (AppColors.success, Icons.check_circle_rounded);
}

/// Persistent frosted mini-bar displayed above the bottom navigation bar
/// whenever one or more print jobs are active, queued, paused, or scheduled.
class LiveQueueMiniBar extends StatelessWidget {
  const LiveQueueMiniBar({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final AppController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final queue = sortLivePrintQueue(controller.history);
        if (queue.isEmpty) {
          return const SizedBox.shrink();
        }
        final lead = queue.first;
        final extraCount = queue.length - 1;
        final (tint, icon) = liveJobVisuals(lead);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final colors = Theme.of(context).colorScheme;
        final pct = lead.effectiveProgressPercent;

        final String statusLine;
        if (lead.pageCount > 0 && lead.pagesPrinted > 0) {
          statusLine =
              '${lead.normalizedStatusLabel} • Page ${lead.pagesPrinted}/${lead.pageCount}${pct != null ? ' ($pct%)' : ''}';
        } else if (extraCount > 0) {
          statusLine =
              '${lead.normalizedStatusLabel} • +$extraCount in queue';
        } else {
          statusLine = '${lead.normalizedStatusLabel} • ${lead.destination}';
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: AppGlassSurface(
              borderRadius: BorderRadius.circular(18),
              blurSigma: 12,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: (lead.status.toLowerCase() == 'printing' ||
                              lead.status.toLowerCase() == 'processing' ||
                              lead.status.toLowerCase() == 'spooling')
                          ? InlineSpinner(size: 16, color: tint)
                          : Icon(icon, size: 18, color: tint),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lead.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          statusLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (extraCount > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(
                          alpha: isDark ? 0.25 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${queue.length} jobs',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.brand,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Interactive frosted-glass modal showing live progress of the active print job
/// plus all pending, paused, offline, or scheduled items waiting in the queue.
class LivePrintSheet extends StatefulWidget {
  const LivePrintSheet({
    super.key,
    required this.controller,
    required this.onPauseJob,
    required this.onResumeJob,
    required this.onCancelJob,
    this.initialJobId,
    this.onOpenHistory,
  });

  final AppController controller;
  final String? initialJobId;
  final Future<void> Function(PrintRecord record) onPauseJob;
  final Future<void> Function(PrintRecord record) onResumeJob;
  final Future<void> Function(PrintRecord record) onCancelJob;
  final VoidCallback? onOpenHistory;

  @override
  State<LivePrintSheet> createState() => _LivePrintSheetState();
}

class _LivePrintSheetState extends State<LivePrintSheet> {
  String? _selectedJobId;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _selectedJobId = widget.initialJobId;
  }

  PrintRecord? _resolveFocusJob(
    List<PrintRecord> queue,
    List<PrintRecord> history,
  ) {
    if (_selectedJobId != null) {
      final inQueue = queue.where((r) => r.id == _selectedJobId).firstOrNull;
      if (inQueue != null) return inQueue;
      final inHistory = history.where((r) => r.id == _selectedJobId).firstOrNull;
      if (inHistory != null && queue.isEmpty) return inHistory;
    }
    return queue.firstOrNull ?? history.firstOrNull;
  }

  Future<void> _runControl(
    PrintRecord record,
    Future<void> Function(PrintRecord) action,
  ) async {
    if (_busyIds.contains(record.id)) return;
    setState(() => _busyIds.add(record.id));
    try {
      await action(record);
    } finally {
      if (mounted) setState(() => _busyIds.remove(record.id));
    }
  }

  String _formatSchedule(DateTime dt) {
    final l = dt.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(l.day)}/${p(l.month)} ${p(l.hour)}:${p(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxH = MediaQuery.sizeOf(context).height * 0.82;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final history = widget.controller.history;
        final queue = sortLivePrintQueue(history);
        final focusJob = _resolveFocusJob(queue, history);

        if (focusJob == null) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'No active print jobs',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          );
        }

        final remainingQueue = queue.where((r) => r.id != focusJob.id).toList();
        final (tint, icon) = liveJobVisuals(focusJob);
        final pct = focusJob.effectiveProgressPercent;
        final note = UserFriendlyMessage.formatHistoryNote(focusJob);
        final isRunningSpin = focusJob.isActiveQueueItem &&
            !focusJob.isPaused &&
            !focusJob.isScheduled &&
            !focusJob.isOffline;
        final isFocusBusy = _busyIds.contains(focusJob.id);

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Header
                  Row(
                    children: [
                      if (isRunningSpin)
                        const PrinterPulseLoader(size: 50)
                      else
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(icon, color: tint, size: 24),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              focusJob.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.25,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              focusJob.destination,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: tint.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          focusJob.normalizedStatusLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: tint,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Live Progress & Info Tile
                  AppGlassTile(
                    padding: const EdgeInsets.all(14),
                    borderRadius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (focusJob.isActiveQueueItem && !focusJob.isScheduled) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: pct != null ? pct / 100.0 : null,
                              minHeight: 7,
                              backgroundColor: tint.withValues(alpha: 0.14),
                              valueColor: AlwaysStoppedAnimation<Color>(tint),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                focusJob.pageCount > 0
                                    ? (focusJob.isTerminal
                                        ? '${focusJob.pageCount} page${focusJob.pageCount == 1 ? '' : 's'}'
                                        : 'Page ${focusJob.pagesPrinted} of ${focusJob.pageCount}')
                                    : focusJob.options.summary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: focusJob.isActiveQueueItem
                                      ? tint
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (pct != null && focusJob.isActiveQueueItem)
                              Text(
                                '$pct%',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: tint,
                                ),
                              ),
                          ],
                        ),
                        if (focusJob.priority != PrintJobPriority.normal ||
                            focusJob.scheduledAt != null ||
                            focusJob.copies > 1) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (focusJob.copies > 1)
                                _tag(
                                  '${focusJob.copies} copies',
                                  colors.onSurfaceVariant,
                                  isDark,
                                ),
                              if (focusJob.priority != PrintJobPriority.normal)
                                _tag(
                                  '${focusJob.priority.label} priority',
                                  focusJob.priority == PrintJobPriority.urgent
                                      ? AppColors.danger
                                      : AppColors.brand,
                                  isDark,
                                ),
                              if (focusJob.scheduledAt != null)
                                _tag(
                                  'Scheduled ${_formatSchedule(focusJob.scheduledAt!)}',
                                  const Color(0xFF8B5CF6),
                                  isDark,
                                ),
                            ],
                          ),
                        ],
                        if (note != null && note.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            note,
                            style: TextStyle(
                              fontSize: 12,
                              color: focusJob.isFailed
                                  ? AppColors.danger
                                  : colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Action Buttons for Focus Job
                  if (focusJob.isActiveQueueItem) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (focusJob.isPaused)
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (!focusJob.canResume || isFocusBusy)
                                  ? null
                                  : () => _runControl(
                                        focusJob,
                                        widget.onResumeJob,
                                      ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 18),
                              label: const Text('Resume'),
                            ),
                          )
                        else
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (!focusJob.canPause || isFocusBusy)
                                  ? null
                                  : () => _runControl(
                                        focusJob,
                                        widget.onPauseJob,
                                      ),
                              icon: const Icon(Icons.pause_rounded, size: 18),
                              label: const Text('Pause'),
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: (!focusJob.canCancel || isFocusBusy)
                                ? null
                                : () => _runControl(
                                      focusJob,
                                      widget.onCancelJob,
                                    ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: BorderSide(
                                color: focusJob.canCancel
                                    ? AppColors.danger.withValues(alpha: 0.45)
                                    : Colors.grey.withValues(alpha: 0.25),
                              ),
                            ),
                            icon: const Icon(Icons.cancel_outlined, size: 18),
                            label: const Text('Cancel'),
                          ),
                        ),
                      ],
                    ),
                  ],

                  // Pending / Queued / Scheduled Jobs Section
                  if (remainingQueue.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'PRINT QUEUE (${remainingQueue.length} WAITING)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Ordered by priority',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.outline,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < remainingQueue.length; i++)
                      _buildQueueRow(
                        remainingQueue[i],
                        position: i + 1,
                        colors: colors,
                        isDark: isDark,
                      ),
                  ],

                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (widget.onOpenHistory != null) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onOpenHistory!();
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            icon: const Icon(Icons.history_rounded, size: 17),
                            label: const Text('History'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          child: Text(
                            focusJob.isActiveQueueItem
                                ? 'Run in Background'
                                : 'Done',
                            style: const TextStyle(fontWeight: FontWeight.w800),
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
      },
    );
  }

  Widget _buildQueueRow(
    PrintRecord item, {
    required int position,
    required ColorScheme colors,
    required bool isDark,
  }) {
    final (tint, _) = liveJobVisuals(item);
    final busy = _busyIds.contains(item.id);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => setState(() => _selectedJobId = item.id),
        borderRadius: BorderRadius.circular(14),
        child: AppGlassTile(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          borderRadius: 14,
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  item.isScheduled ? 'S' : '#$position',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: tint,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${item.normalizedStatusLabel} • ${item.destination}${item.priority != PrintJobPriority.normal ? ' • ${item.priority.label}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.isPaused && item.canResume)
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded, size: 19),
                  tooltip: 'Resume',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => _runControl(item, widget.onResumeJob),
                )
              else if (!item.isPaused && item.canPause)
                IconButton(
                  icon: const Icon(Icons.pause_rounded, size: 18),
                  tooltip: 'Pause',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => _runControl(item, widget.onPauseJob),
                ),
              if (item.canCancel)
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.danger,
                  ),
                  tooltip: 'Cancel',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => _runControl(item, widget.onCancelJob),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tag(String label, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
