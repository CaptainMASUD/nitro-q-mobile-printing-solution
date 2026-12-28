import 'package:flutter/material.dart';
import '../../models/print_job_options.dart';
import '../../models/print_record.dart';
import '../../services/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/user_friendly_error.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../../widgets/nitro_mobile_artwork.dart';
import '../../widgets/shadcn_controls.dart';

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

/// Print Jobs & History tab styled cleanly after NitroQ Desktop's soft-neumorphic
/// UI with custom 3D icons, animated clear control, and minimal copy.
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
      return (AppColors.danger, Icons.error_outline_rounded);
    }
    if (record.isPaused) {
      return (AppColors.warning, Icons.pause_circle_outline_rounded);
    }
    if (record.isScheduled) {
      return (const Color(0xFF3B6EF6), Icons.schedule_rounded);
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
    return (AppColors.success, Icons.check_circle_outline_rounded);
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

  Future<void> _confirmClear() async {
    final confirm = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => const AppConfirmDialog(
        title: 'Clear completed jobs?',
        message: 'Remove finished and failed logs. Active jobs stay tracked.',
        confirmLabel: 'Clear',
        iconWidget: MobileAnimated3dClearIcon(size: 26, hovered: true),
        accentColor: AppColors.danger,
        isDestructive: true,
      ),
    );
    if (confirm == true) {
      await widget.controller.clearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final allRecords = widget.controller.history;
    final filtered =
        allRecords.where((r) => _matchesFilter(r) && _matchesQuery(r)).toList();
    final activeCount = allRecords.where((r) => r.isActiveQueueItem).length;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenW = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenW < 360 ? 14.0 : 20.0;

    final listView = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 118),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'Print history',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: colors.onSurface,
                          ),
                    ),
                  ),
                  if (activeCount > 0) ...[
                    const SizedBox(width: 8),
                    ShadBadge(
                      label: '$activeCount active',
                      accent: isDark ? AppColors.brandSky : AppColors.brand,
                    ),
                  ],
                ],
              ),
            ),
            if (allRecords.isNotEmpty) ...[
              const SizedBox(width: 8),
              _ClearHistoryPillButton(
                isDark: isDark,
                onTap: _confirmClear,
              ),
            ],
          ],
        ),
        if (allRecords.isNotEmpty) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _query = val),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search jobs or printers...',
              fillColor:
                  isDark ? const Color(0xFF131829) : const Color(0xFFFAFBFD),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFD0D7EE),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: colors.primary,
                  width: 1.5,
                ),
              ),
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
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      label: Text(
                        f.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _filter == f ? Colors.white : null,
                        ),
                      ),
                      selected: _filter == f,
                      selectedColor: AppColors.brand,
                      backgroundColor: isDark
                          ? const Color(0xFF19223B)
                          : const Color(0xFFF6F8FE),
                      side: BorderSide(
                        color: _filter == f
                            ? Colors.transparent
                            : AppColors.cardBorder(isDark),
                        width: 0.9,
                      ),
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
            subtitle: 'Printed items appear here.',
            color: AppColors.brand,
            heroWidget: MobileEmptyPrinterArtwork(size: 112),
          )
        else if (filtered.isEmpty)
          HeroEmptyState(
            icon: Icons.filter_list_off_rounded,
            title: 'No matching jobs',
            subtitle: 'Try another filter or search.',
            color: AppColors.brand,
            heroWidget: Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFE7EEFC).withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: AppColors.cardBorder(isDark),
                  width: 0.9,
                ),
              ),
              child: const Center(
                child: MobileHostClayIcon(
                  kind: MobileHostIconKind.toastInfo,
                  size: 46,
                ),
              ),
            ),
          )
        else
          for (final record in filtered) _buildJobCard(record, colors, isDark),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212B49), Color(0xFF19223B)]
              : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: record.isActiveQueueItem
              ? tint.withValues(alpha: 0.42)
              : AppColors.cardBorder(isDark),
          width: record.isActiveQueueItem ? 1.2 : 0.9,
        ),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MobileDocTypeBadge(fileName: record.fileName, size: 46),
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
                              fontSize: 14.5,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ShadBadge(
                          label: record.normalizedStatusLabel,
                          accent: tint,
                          icon: iconData,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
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
                          ShadBadge(
                            label: record.priority.label,
                            accent: record.priority == PrintJobPriority.urgent
                                ? AppColors.danger
                                : AppColors.brand,
                          ),
                        if (record.confirmedPrinted)
                          const ShadBadge(
                            label: 'Verified Printed',
                            accent: AppColors.success,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _metaLine(record),
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _AnimatedDeleteEntryButton(
                isDark: isDark,
                onTap: () => widget.controller.removeRecord(record.id),
              ),
            ],
          ),
          if (showLiveBar) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: pct != null ? pct / 100.0 : null,
                minHeight: 5.5,
                backgroundColor: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFD8E4FC),
                valueColor: AlwaysStoppedAnimation<Color>(tint),
              ),
            ),
            if (record.pageCount > 0 || pct != null) ...[
              const SizedBox(height: 5),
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
            const SizedBox(height: 9),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : const Color(0xFFE9EFFB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.cardBorder(isDark),
                  width: 0.8,
                ),
              ),
              child: Text(
                friendlyNote,
                style: TextStyle(
                  fontSize: 11.5,
                  color: record.isFailed
                      ? AppColors.danger
                      : colors.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (showControls || canReprint) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (showControls) ...[
                  if (record.isPaused)
                    _jobBtn(
                      isDark: isDark,
                      icon: Icons.play_arrow_rounded,
                      label: 'Resume',
                      enabled: record.canResume && widget.onResumeJob != null,
                      onTap: () => widget.onResumeJob!(record),
                    )
                  else
                    _jobBtn(
                      isDark: isDark,
                      icon: Icons.pause_rounded,
                      label: 'Pause',
                      enabled: record.canPause && widget.onPauseJob != null,
                      onTap: () => widget.onPauseJob!(record),
                    ),
                  _jobBtn(
                    isDark: isDark,
                    icon: Icons.cancel_outlined,
                    label: 'Cancel',
                    isDanger: true,
                    enabled: record.canCancel && widget.onCancelJob != null,
                    onTap: () => widget.onCancelJob!(record),
                  ),
                ],
                if (canReprint) ...[
                  _jobBtn(
                    isDark: isDark,
                    icon: Icons.refresh_rounded,
                    label: 'Reprint',
                    enabled: true,
                    onTap: () =>
                        widget.onReprintJob!(record, editSettings: false),
                  ),
                  _jobBtn(
                    isDark: isDark,
                    icon: Icons.tune_rounded,
                    label: 'Edit & Reprint',
                    enabled: true,
                    onTap: () =>
                        widget.onReprintJob!(record, editSettings: true),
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
    parts.add(
      '${r.options.paperSize.label} ${r.options.landscape ? 'Landscape' : 'Portrait'}',
    );
    if (r.scheduledAt != null) {
      parts.add('Scheduled ${_formatDate(r.scheduledAt!)}');
    }
    if (r.retryCount > 0) {
      parts.add('Retries: ${r.retryCount}/${r.maxRetries}');
    }
    return parts.join(' • ');
  }

  Widget _jobBtn({
    required bool isDark,
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
    bool isDanger = false,
  }) {
    final fg = isDanger
        ? AppColors.danger
        : (isDark ? AppColors.brandSky : const Color(0xFF0D47C8));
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
          backgroundColor: enabled
              ? fg.withValues(alpha: isDark ? 0.14 : 0.08)
              : Colors.transparent,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          side: BorderSide(
            color: (enabled ? fg : Colors.grey).withValues(alpha: 0.28),
          ),
          shape: const StadiumBorder(),
        ),
      ),
    );
  }
}

/// Interactive Clear pill featuring a custom 3D cleaner icon with lid-tilt motion.
class _ClearHistoryPillButton extends StatefulWidget {
  const _ClearHistoryPillButton({
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_ClearHistoryPillButton> createState() =>
      _ClearHistoryPillButtonState();
}

class _ClearHistoryPillButtonState extends State<_ClearHistoryPillButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _pressed;
    return TappableScale(
      scale: 0.94,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: widget.isDark
                    ? const [Color(0xFF212B49), Color(0xFF19223B)]
                    : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? AppColors.danger.withValues(alpha: 0.45)
                    : AppColors.cardBorder(widget.isDark),
                width: 0.9,
              ),
              boxShadow: AppColors.subtleShadows(widget.isDark),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: widget.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MobileAnimated3dClearIcon(
                        size: 20,
                        hovered: active,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive per-entry delete trigger with custom 3D animated cleaner icon.
class _AnimatedDeleteEntryButton extends StatefulWidget {
  const _AnimatedDeleteEntryButton({
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_AnimatedDeleteEntryButton> createState() =>
      _AnimatedDeleteEntryButtonState();
}

class _AnimatedDeleteEntryButtonState
    extends State<_AnimatedDeleteEntryButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _pressed;
    return Tooltip(
      message: 'Delete entry',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.onTap,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: widget.isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : const Color(0xFFE7EEFC).withValues(alpha: 0.8),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active
                        ? AppColors.danger.withValues(alpha: 0.42)
                        : AppColors.cardBorder(widget.isDark),
                    width: 0.85,
                  ),
                ),
                child: Center(
                  child: MobileAnimated3dClearIcon(
                    size: 18,
                    hovered: active,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
