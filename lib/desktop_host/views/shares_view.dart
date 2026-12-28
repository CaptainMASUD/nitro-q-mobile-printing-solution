import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostSharesView extends StatefulWidget {
  const HostSharesView({
    super.key,
    required this.shares,
    required this.onRefresh,
    required this.onPickFolder,
    required this.onCreateShare,
    required this.onRemoveShare,
    required this.onOpenFolder,
    this.onListFolderEntries,
    this.onPrintFile,
    this.onManageMobileAccess,
  });

  final List<HostSharedFolder> shares;
  final VoidCallback onRefresh;
  final Future<String?> Function() onPickFolder;
  final Future<void> Function({
    required String name,
    required String path,
    required String description,
    required String accessLevel,
    required String grantee,
  }) onCreateShare;
  final Future<void> Function(String name) onRemoveShare;
  final ValueChanged<String> onOpenFolder;
  final Future<List<HostFolderItem>> Function(String rootPath, String subPath)?
      onListFolderEntries;
  final Future<void> Function({
    required String fullPath,
    required String fileName,
    required int sizeBytes,
  })? onPrintFile;
  final VoidCallback? onManageMobileAccess;

  @override
  State<HostSharesView> createState() => _HostSharesViewState();
}

class _HostSharesViewState extends State<HostSharesView> {
  bool _showSystemShares = false;

  Future<void> _openCreateShareDialog() async {
    final nameCtrl = TextEditingController();
    final pathCtrl = TextEditingController();
    final descCtrl = TextEditingController(text: 'NitroQ Shared Folder');
    final granteeCtrl = TextEditingController(text: 'Authenticated Users');
    var accessLevel = 'ReadOnly';
    String? errorMsg;

    await AppModal.showSmoothDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = Theme.of(ctx).colorScheme;
          return AppGlassDialog(
            title: 'Share a Windows Folder',
            subtitle:
                'System folders (Windows, Program Files, and entire drive roots) stay blocked automatically.',
            icon: Icons.create_new_folder_rounded,
            accentColor: AppColors.windowsBlue,
            maxWidth: 500,
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Folder Share Name',
                      hintText: 'e.g. OfficeDocs',
                      prefixIcon: Icon(
                        Icons.drive_file_rename_outline_rounded,
                        size: 17,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: pathCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: 'PC Folder Location',
                            hintText: r'C:\Users\Public\Documents',
                            prefixIcon: Icon(Icons.folder_outlined, size: 17),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () async {
                          final picked = await widget.onPickFolder();
                          if (picked != null && picked.isNotEmpty) {
                            setModalState(() {
                              pathCtrl.text = picked;
                              if (nameCtrl.text.trim().isEmpty) {
                                final parts = picked.split(RegExp(r'[\\/]'))
                                  ..removeWhere((e) => e.isEmpty);
                                if (parts.isNotEmpty) {
                                  nameCtrl.text = parts.last;
                                }
                              }
                            });
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('Browse'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      prefixIcon: Icon(Icons.notes_rounded, size: 17),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: granteeCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Authorized Windows User / Group',
                      hintText: 'Authenticated Users',
                      prefixIcon: Icon(Icons.person_outline_rounded, size: 17),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Share Access Level',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      ('ReadOnly', 'Read Only'),
                      ('ReadWrite', 'Read & Write'),
                      ('FullControl', 'Full Control'),
                    ].map((opt) {
                      return ChoiceChip(
                        label: Text(opt.$2),
                        selected: accessLevel == opt.$1,
                        onSelected: (_) =>
                            setModalState(() => accessLevel = opt.$1),
                      );
                    }).toList(),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    final path = pathCtrl.text.trim();
                    if (name.isEmpty || path.isEmpty) {
                      setModalState(() =>
                          errorMsg = 'Enter both a Share Name and Folder Path.');
                      return;
                    }
                    Navigator.of(ctx).pop();
                    await widget.onCreateShare(
                      name: name,
                      path: path,
                      description: descCtrl.text.trim(),
                      accessLevel: accessLevel,
                      grantee: granteeCtrl.text.trim(),
                    );
                  },
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('Create Share'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmRemove(HostSharedFolder share) async {
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Remove Share?',
        message:
            'Stop sharing "${share.name}" (${share.path})? The folder files on disk will not be deleted.',
        confirmLabel: 'Remove Share',
        isDestructive: true,
        icon: Icons.folder_off_rounded,
      ),
    );
    if (confirmed == true) {
      await widget.onRemoveShare(share.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visibleShares = widget.shares
        .where((s) => _showSystemShares || !s.isSpecial)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final hPad = wide ? 28.0 : 20.0;
        final minCardHeight = (constraints.maxHeight - 172).clamp(320.0, 920.0);

        return Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1460),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header row matching reference: Title on left, System Shares + Refresh pills on right
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Windows Shared Folders',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: NitroNeuColors.textPrimary(isDark),
                        ),
                      ),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _SystemSharesTogglePill(
                            selected: _showSystemShares,
                            isDark: isDark,
                            onTap: () => setState(
                              () => _showSystemShares = !_showSystemShares,
                            ),
                          ),
                          NitroNeuPillButton(
                            onPressed: widget.onRefresh,
                            label: 'Refresh',
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            leading: NitroAnimatedIcon(
                              kind: NitroIconKind.refresh,
                              size: 18,
                              isDark: isDark,
                            ),
                          ),
                          if (visibleShares.isNotEmpty)
                            NitroPrimaryGradientButton(
                              onPressed: _openCreateShareDialog,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 11,
                              ),
                              icon: const Icon(
                                Icons.add_rounded,
                                size: 19,
                                color: Colors.white,
                              ),
                              label: 'Create Share',
                            ),
                        ],
                      ),
                    ],
                  ),
                  SizedBox(height: visibleShares.isEmpty ? 18 : 22),
                  if (visibleShares.isEmpty)
                    NitroNeuCard(
                      borderRadius: 32,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 26,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minCardHeight),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const NitroEmptyShare3DIllustration(width: 260),
                              SizedBox(height: visibleShares.isEmpty ? 18 : 22),
                              Text(
                                'No shared folders yet',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: NitroNeuColors.textPrimary(isDark),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Choose a folder to share on your network.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: NitroNeuColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 22),
                              NitroPrimaryGradientButton(
                                onPressed: _openCreateShareDialog,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 28,
                                  vertical: 14,
                                ),
                                icon: const Icon(
                                  Icons.add_rounded,
                                  size: 20,
                                  color: Colors.white,
                                ),
                                label: 'Create Share',
                              ),
                              if (widget.onManageMobileAccess != null) ...[
                                const SizedBox(height: 20),
                                _ManageMobileAccessLink(
                                  isDark: isDark,
                                  onTap: widget.onManageMobileAccess!,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else ...[
                    ...visibleShares.map(
                      (s) => Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: NitroNeuCard(
                          borderRadius: 26,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              NitroAnimatedIcon(
                                kind: s.isSpecial
                                    ? NitroIconKind.security
                                    : NitroIconKind.sharedFolders,
                                size: 40,
                                isDark: isDark,
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          s.name,
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            color: NitroNeuColors.textPrimary(
                                              isDark,
                                            ),
                                          ),
                                        ),
                                        HostStatusBadge(
                                          label: s.type,
                                          color: s.isSpecial
                                              ? AppColors.warning
                                              : NitroNeuColors.primaryPurple,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      s.path.isNotEmpty ? s.path : s.description,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: NitroNeuColors.textSecondary(
                                          isDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (s.exists && s.path.isNotEmpty) ...[
                                if (widget.onListFolderEntries != null) ...[
                                NitroNeuPillButton(
                                  onPressed: () => showHostFolderBrowserDialog(
                                    context,
                                    folderName: s.name,
                                    rootPath: s.path,
                                    onLoadEntries: widget.onListFolderEntries!,
                                    onPrintFile: widget.onPrintFile,
                                    onOpenExplorer: () =>
                                        widget.onOpenFolder(s.path),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  leading: const NitroAnimatedIcon(
                                    kind: NitroIconKind.printQueueDocs,
                                    size: 16,
                                  ),
                                  label: 'View Files',
                                ),
                                const SizedBox(width: 10),
                              ],
                              NitroNeuPillButton(
                                onPressed: () => widget.onOpenFolder(s.path),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                leading: const NitroAnimatedIcon(
                                  kind: NitroIconKind.sharedFolders,
                                  size: 16,
                                ),
                                label: 'Explorer',
                              ),
                            ],
                            if (!s.isSpecial) ...[
                              const SizedBox(width: 10),
                              NitroNeuCircleButton(
                                size: 40,
                                tooltip: 'Remove Share',
                                onPressed: () => _confirmRemove(s),
                                child: const NitroAnimatedIcon(
                                  kind: NitroIconKind.clearTrash,
                                  size: 20,
                                  hoverable: true,
                                ),
                              ),
                            ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (widget.onManageMobileAccess != null) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: _ManageMobileAccessLink(
                          isDark: isDark,
                          onTap: widget.onManageMobileAccess!,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}

class _SystemSharesTogglePill extends StatefulWidget {
  const _SystemSharesTogglePill({
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_SystemSharesTogglePill> createState() =>
      _SystemSharesTogglePillState();
}

class _SystemSharesTogglePillState extends State<_SystemSharesTogglePill> {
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
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: (!reduced && _hovered) ? 1.02 : 1.0,
          duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: widget.selected
                  ? (widget.isDark
                      ? NitroNeuColors.primaryPurple.withValues(alpha: 0.24)
                      : const Color(0xFFE9E2FF))
                  : NitroNeuColors.surface(widget.isDark),
              gradient: widget.selected
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: widget.isDark
                          ? const [Color(0xFF212842), Color(0xFF1B2138)]
                          : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
                    ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: widget.selected
                    ? NitroNeuColors.primaryPurple.withValues(alpha: 0.35)
                    : NitroNeuColors.edgeHighlight(widget.isDark),
                width: 0.9,
              ),
              boxShadow: widget.selected
                  ? const []
                  : NitroNeuColors.buttonShadows(
                      widget.isDark,
                      hovered: _hovered,
                    ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NitroAnimatedIcon(
                  kind: NitroIconKind.systemShares,
                  size: 18,
                  hovered: _hovered,
                  active: widget.selected,
                  isDark: widget.isDark,
                ),
                const SizedBox(width: 8),
                Text(
                  'System Shares',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: widget.selected
                        ? (widget.isDark
                            ? NitroNeuColors.lightPurple
                            : NitroNeuColors.primaryPurple)
                        : NitroNeuColors.textPrimary(widget.isDark),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ManageMobileAccessLink extends StatefulWidget {
  const _ManageMobileAccessLink({
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_ManageMobileAccessLink> createState() =>
      _ManageMobileAccessLinkState();
}

class _ManageMobileAccessLinkState extends State<_ManageMobileAccessLink> {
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
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NitroAnimatedIcon(
                kind: NitroIconKind.security,
                size: 20,
                hovered: _hovered,
                isDark: widget.isDark,
              ),
              const SizedBox(width: 8),
              Text(
                'Manage mobile access',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _hovered
                      ? NitroNeuColors.primaryPurple
                      : NitroNeuColors.textSecondary(widget.isDark),
                ),
              ),
              const SizedBox(width: 6),
              AnimatedSlide(
                offset: (!reduced && _hovered)
                    ? const Offset(0.22, 0)
                    : Offset.zero,
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 17,
                  color: _hovered
                      ? NitroNeuColors.primaryPurple
                      : NitroNeuColors.textSecondary(widget.isDark),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
