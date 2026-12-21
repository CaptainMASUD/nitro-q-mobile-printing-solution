import 'package:flutter/material.dart';
import '../../models/print_job_options.dart';
import '../../models/print_record.dart';
import '../../services/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/user_friendly_error.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';

enum _HistoryFilter {
  all('All'),
  active('Active'),
  scheduled('Scheduled'),
  offline('Offline'),
  completed('Completed'),
  failed('Failed');

  const _HistoryFilter(this.label);
  final String label;
}

/// Print Jobs & History tab showing live spooler progress, priority/schedule
/// metadata, printer-synchronized Pause/Resume/Cancel controls, search/filtering,
/// and One-Tap Reprinting.
class HistoryTab extends StatefulWidget {
  const HistoryTab({
    super.key,
    required this.controller,
    this.onRefreshJobs,
    this.onPauseJob,
    this.onResumeJob,
    this.onCancelJob,
    this.onReprintJob,
  });

  final AppController controller;
  final Future<void> Function()? onRefreshJobs;
  final Future<void> Function(PrintRecord record)? onPauseJob;
  final Future<void> Function(PrintRecord record)? onResumeJob;
  final Future<void> Function(PrintRecord record)? onCancelJob;
  final Future<void> Function(PrintRecord record, {bool editSettings})?
      onReprintJob;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) {
    final l = date.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(l.day)}/${p(l.month)}/${l.year}  ${p(l.hour)}:${p(l.minute)}';
  }

  (Color, IconData) _statusVisuals(PrintRecord record) {
    if (record.isFailed || record.isCancelled) {
      return (const Color(0xFFEF4444), Icons.error_outline_rounded);
    }
    if (record.isPaused) {
      return (const Color(0xFFF59E0B), Icons.pause_circle_outline_rounded);
    }
    if (record.isScheduled) {
      return (const Color(0xFF8B5CF6), Icons.schedule_rounded);
    }
    if (record.isOffline) {
      return (const Color(0xFF6366F1), Icons.cloud_off_rounded);
    }
    if (record.isActiveQueueItem) {
      return (AppColors.brand, Icons.print_rounded);
    }
    if (record.confirmedPrinted) {
      return (const Color(0xFF10B981), Icons.verified_rounded);
    }
    return (const Color(0xFF10B981), Icons.check_circle_outline_rounded);
  }

  bool _matchesFilter(PrintRecord record) {
    switch (_filter) {
      case _HistoryFilter.all:
        return true;
      case _HistoryFilter.active:
        return record.isActiveQueueItem;
      case _HistoryFilter.scheduled:
        return record.isScheduled || record.scheduledAt != null;
      case _HistoryFilter.offline:
        return record.isOffline;
      case _HistoryFilter.completed:
        return record.isCompleted;
      case _HistoryFilter.failed:
        return record.isFailed || record.isCancelled;
    }
  }

  bool _matchesQuery(PrintRecord record) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return record.fileName.toLowerCase().contains(q) ||
        record.destination.toLowerCase().contains(q) ||
        record.status.toLowerCase().contains(q) ||
        record.effectiveJobId.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final allRecords = widget.controller.history;
    final filtered =
        allRecords.where((r) => _matchesFilter(r) && _matchesQuery(r)).toList();
    final activeCount = allRecords.where((r) => r.isActiveQueueItem).length;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final listView = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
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
                          'Print history',
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                      ),
                      if (activeCount > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.brand.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$activeCount active',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.brand,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Track your active prints and recent documents.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (allRecords.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () async {
                  final confirm = await AppModal.showSmoothDialog<bool>(
                    context: context,
                    builder: (_) => const AppConfirmDialog(
                      title: 'Clear completed history?',
                      message:
                          'Remove finished and failed logs? Active queued and scheduled jobs remain tracked.',
                      confirmLabel: 'Clear',
                      isDestructive: true,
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
        if (allRecords.isNotEmpty) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _query = val),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search by document or printer...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 17),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in _HistoryFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        f.label,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (allRecords.isEmpty)
          const HeroEmptyState(
            icon: Icons.history_rounded,
            title: 'No print jobs yet',
            subtitle: 'Printed documents and active jobs appear here.',
            color: AppColors.brand,
            badgeIcon: Icons.print_rounded,
          )
        else if (filtered.isEmpty)
          const HeroEmptyState(
            icon: Icons.filter_list_off_rounded,
            title: 'No matching jobs',
            subtitle: 'Try clearing the search query or filter.',
            color: AppColors.brand,
            badgeIcon: Icons.search_rounded,
          )
        else
          for (final record in filtered)
            _buildJobCard(record, colors, isDark),
      ],
    );

    if (widget.onRefreshJobs == null) return listView;
    return RefreshIndicator(
      onRefresh: widget.onRefreshJobs!,
      child: listView,
    );
  }

  Widget _buildJobCard(
    PrintRecord record,
    ColorScheme colors,
    bool isDark,
  ) {
    final (tint, iconData) = _statusVisuals(record);
    final pct = record.effectiveProgressPercent;
    final showLiveBar = record.isActiveQueueItem && !record.isScheduled;
    final showControls = record.isActiveQueueItem;
    final canReprint =
        !record.isActiveQueueItem && widget.onReprintJob != null;
    final friendlyNote = UserFriendlyMessage.formatHistoryNote(record);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: record.isActiveQueueItem
              ? tint.withValues(alpha: 0.35)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(iconData, color: tint, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            record.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            record.normalizedStatusLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: tint,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          record.destination,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (record.priority != PrintJobPriority.normal)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: record.priority == PrintJobPriority.urgent
                                  ? const Color(0xFFEF4444)
                                      .withValues(alpha: 0.12)
                                  : AppColors.brand.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              record.priority.label,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color:
                                    record.priority == PrintJobPriority.urgent
                                        ? const Color(0xFFEF4444)
                                        : AppColors.brand,
                              ),
                            ),
                          ),
                        if (record.confirmedPrinted)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'Verified Printed',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.success,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _metaLine(record),
                      style: TextStyle(fontSize: 11, color: colors.outline),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: colors.outline,
                ),
                tooltip: 'Delete entry',
                visualDensity: VisualDensity.compact,
                onPressed: () => widget.controller.removeRecord(record.id),
              ),
            ],
          ),
          if (showLiveBar) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct != null ? pct / 100.0 : null,
                minHeight: 5,
                backgroundColor: tint.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(tint),
              ),
            ),
            if (record.pageCount > 0 || pct != null) ...[
              const SizedBox(height: 4),
              Text(
                record.pageCount > 0
                    ? 'Page ${record.pagesPrinted} of ${record.pageCount}${pct != null ? ' • $pct%' : ''}'
                    : '$pct% complete',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tint,
                ),
              ),
            ],
          ],
          if (friendlyNote != null && friendlyNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182030) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                friendlyNote,
                style: TextStyle(
                  fontSize: 11.5,
                  color: record.isFailed
                      ? const Color(0xFFEF4444)
                      : colors.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (showControls || canReprint) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (showControls) ...[
                  if (record.isPaused)
                    _jobBtn(
                      icon: Icons.play_arrow_rounded,
                      label: 'Resume',
                      enabled: record.canResume && widget.onResumeJob != null,
                      onTap: () => widget.onResumeJob!(record),
                    )
                  else
                    _jobBtn(
                      icon: Icons.pause_rounded,
                      label: 'Pause',
                      enabled: record.canPause && widget.onPauseJob != null,
                      onTap: () => widget.onPauseJob!(record),
                    ),
                  _jobBtn(
                    icon: Icons.cancel_outlined,
                    label: 'Cancel',
                    isDanger: true,
                    enabled: record.canCancel && widget.onCancelJob != null,
                    onTap: () => widget.onCancelJob!(record),
                  ),
                ],
                if (canReprint) ...[
                  _jobBtn(
                    icon: Icons.refresh_rounded,
                    label: 'Reprint',
                    enabled: true,
                    onTap: () => widget.onReprintJob!(record, editSettings: false),
                  ),
                  _jobBtn(
                    icon: Icons.tune_rounded,
                    label: 'Edit & Reprint',
                    enabled: true,
                    onTap: () => widget.onReprintJob!(record, editSettings: true),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _metaLine(PrintRecord r) {
    final parts = <String>[_formatDate(r.date)];
    if (r.pageCount > 0) {
      parts.add('${r.pageCount} pg${r.pageCount == 1 ? '' : 's'}');
    }
    if (r.copies > 1) parts.add('${r.copies} copies');
    parts.add('${r.options.paperSize.label} ${r.options.landscape ? 'Landscape' : 'Portrait'}');
    if (r.scheduledAt != null) {
      parts.add('Scheduled ${_formatDate(r.scheduledAt!)}');
    }
    if (r.retryCount > 0) {
      parts.add('Retries: ${r.retryCount}/${r.maxRetries}');
    }
    return parts.join(' • ');
  }

  Widget _jobBtn({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
    bool isDanger = false,
  }) {
    final fg = isDanger ? const Color(0xFFEF4444) : AppColors.brand;
    return Opacity(
      opacity: enabled ? 1.0 : 0.42,
      child: OutlinedButton.icon(
        onPressed: enabled ? onTap : null,
        icon: Icon(icon, size: 15, color: enabled ? fg : null),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: enabled ? fg : null,
          ),
        ),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          side: BorderSide(
            color: (enabled ? fg : Colors.grey).withValues(alpha: 0.35),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}
