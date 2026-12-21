import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../widgets/host_ui_widgets.dart';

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
                      prefixIcon: Icon(Icons.drive_file_rename_outline_rounded, size: 17),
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
    final colors = Theme.of(context).colorScheme;
    final visibleShares = widget.shares
        .where((s) => _showSystemShares || !s.isSpecial)
        .toList();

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
                  'Windows Shared Folders',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Network folders shared on this Windows PC. Manage mobile access safely in Security & Access.',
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
                FilterChip(
                  label: const Text('System Shares'),
                  selected: _showSystemShares,
                  onSelected: (v) => setState(() => _showSystemShares = v),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: widget.onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Refresh'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _openCreateShareDialog,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Create Share'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (visibleShares.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            child: Column(
              children: [
                Icon(Icons.folder_shared_rounded,
                    size: 42, color: colors.onSurfaceVariant),
                const SizedBox(height: 10),
                const Text(
                  'No SMB user shares found',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Click "Create Share" to share a local documents folder with authorized users.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          )
        else
          ...visibleShares.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: (s.isSpecial
                                  ? AppColors.warning
                                  : AppColors.windowsBlue)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          s.isSpecial
                              ? Icons.admin_panel_settings_rounded
                              : Icons.folder_shared_rounded,
                          color: s.isSpecial
                              ? AppColors.warning
                              : AppColors.windowsBlue,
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
                                  s.name,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                HostStatusBadge(
                                  label: s.type,
                                  color: s.isSpecial
                                      ? AppColors.warning
                                      : AppColors.brand,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.path.isNotEmpty
                                  ? s.path
                                  : s.description,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (s.exists && s.path.isNotEmpty) ...[
                        if (widget.onListFolderEntries != null) ...[
                          OutlinedButton.icon(
                            onPressed: () => showHostFolderBrowserDialog(
                              context,
                              folderName: s.name,
                              rootPath: s.path,
                              onLoadEntries: widget.onListFolderEntries!,
                              onOpenExplorer: () => widget.onOpenFolder(s.path),
                            ),
                            icon: const Icon(Icons.visibility_rounded, size: 16),
                            label: const Text('View Files'),
                          ),
                          const SizedBox(width: 8),
                        ],
                        OutlinedButton.icon(
                          onPressed: () => widget.onOpenFolder(s.path),
                          icon: const Icon(Icons.folder_open_rounded, size: 16),
                          label: const Text('Explorer'),
                        ),
                      ],
                      if (!s.isSpecial) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Remove Share',
                          onPressed: () => _confirmRemove(s),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              )),
      ],
    );
  }
}
