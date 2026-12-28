import 'dart:async';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../../widgets/shadcn_controls.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostSecurityView extends StatefulWidget {
  const HostSecurityView({
    super.key,
    required this.snapshot,
    required this.onToggleMasterSharing,
    required this.onSetDeviceLimit,
    required this.onSetSessionTimeout,
    required this.onGenerateSecureQr,
    required this.onSetDevicePermission,
    required this.onRevokeFileAccess,
    required this.onSetDeviceBlocked,
    required this.onRevokeFullDevice,
    required this.onPickFolder,
    required this.onSaveAuthorizedFolder,
    required this.onRemoveAuthorizedFolder,
    required this.onClearAudit,
    required this.onCopyText,
    this.onRefresh,
    this.onListFolderEntries,
    this.onPrintFile,
    this.onOpenExplorer,
    this.onRemoveWindowsShare,
  });

  final HostSnapshot snapshot;
  final Future<void> Function(bool enabled) onToggleMasterSharing;
  final Future<void> Function(int? maxFileDevices) onSetDeviceLimit;
  final Future<void> Function(int minutes) onSetSessionTimeout;
  final Future<HostSecureQrIssue?> Function({
    String? targetDeviceId,
    required String permissionLevel,
    int? accessDurationHours,
  }) onGenerateSecureQr;
  final Future<void> Function(
    String deviceId,
    String permissionLevel, {
    List<String>? allowedFolderIds,
    DateTime? fileAccessExpiresAtUtc,
  }) onSetDevicePermission;
  final Future<void> Function(String deviceId) onRevokeFileAccess;
  final Future<void> Function(String deviceId, bool blocked) onSetDeviceBlocked;
  final Future<void> Function(String deviceId) onRevokeFullDevice;
  final Future<String?> Function() onPickFolder;
  final Future<void> Function({
    String? id,
    required String name,
    required String path,
    required String accessMode,
    List<String> allowedDeviceIds,
  }) onSaveAuthorizedFolder;
  final Future<void> Function(String folderId) onRemoveAuthorizedFolder;
  final Future<void> Function() onClearAudit;
  final ValueChanged<String> onCopyText;
  final VoidCallback? onRefresh;
  final Future<List<HostFolderItem>> Function(String rootPath, String subPath)?
      onListFolderEntries;
  final Future<void> Function({
    required String fullPath,
    required String fileName,
    required int sizeBytes,
  })? onPrintFile;
  final ValueChanged<String>? onOpenExplorer;
  final Future<void> Function(String shareName)? onRemoveWindowsShare;

  @override
  State<HostSecurityView> createState() => _HostSecurityViewState();
}

class _HostSecurityViewState extends State<HostSecurityView> {
  HostSecureQrIssue? _activeQr;
  Timer? _qrCountdownTimer;
  int _qrSecondsLeft = 0;
  String? _selectedTargetDeviceId;
  String _selectedQrPerm = 'FilesRead';
  int? _selectedDurationHours;
  String _auditFilter = 'All';
  bool _generatingQr = false;
  bool _showSystemWindowsShares = false;

  @override
  void dispose() {
    _qrCountdownTimer?.cancel();
    super.dispose();
  }

  void _startQrCountdown(HostSecureQrIssue issued) {
    _qrCountdownTimer?.cancel();
    setState(() {
      _activeQr = issued;
      _qrSecondsLeft = issued.expiresAtUtc
          .difference(DateTime.now().toUtc())
          .inSeconds
          .clamp(0, 60);
    });
    _qrCountdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final left = issued.expiresAtUtc
          .difference(DateTime.now().toUtc())
          .inSeconds
          .clamp(0, 60);
      setState(() => _qrSecondsLeft = left);
      if (left <= 0) {
        t.cancel();
      }
    });
  }

  Future<void> _handleGenerateSecureQr() async {
    if (_generatingQr) return;
    final bindableDevices = widget.snapshot.security.devices
        .where((d) => !d.isBlocked)
        .toList();
    final effectiveTarget = bindableDevices.any(
            (d) => d.deviceId == _selectedTargetDeviceId)
        ? _selectedTargetDeviceId
        : bindableDevices.firstOrNull?.deviceId;
    if (effectiveTarget == null || effectiveTarget.isEmpty) return;

    setState(() {
      _selectedTargetDeviceId = effectiveTarget;
      _generatingQr = true;
    });
    try {
      final issued = await widget.onGenerateSecureQr(
        targetDeviceId: effectiveTarget,
        permissionLevel: _selectedQrPerm,
        accessDurationHours: _selectedDurationHours,
      );
      if (issued != null && mounted) {
        _startQrCountdown(issued);
      }
    } finally {
      if (mounted) setState(() => _generatingQr = false);
    }
  }

  Future<void> _openCustomLimitDialog() async {
    final ctrl = TextEditingController(
      text: widget.snapshot.security.deviceLimit.maxFileDevices?.toString() ?? '5',
    );
    String? errorMsg;

    await AppModal.showSmoothDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppGlassDialog(
          title: 'Custom Phone Limit',
          subtitle:
              'Requires Windows Administrator approval. Enter a limit from 1 to 1000.',
          icon: Icons.devices_other_rounded,
          maxWidth: 400,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Max Allowed Phones',
                  hintText: 'e.g. 15',
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  errorMsg!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () async {
                    final val = int.tryParse(ctrl.text.trim());
                    if (val == null || val < 1 || val > 1000) {
                      setModalState(
                        () => errorMsg =
                            'Enter a whole number between 1 and 1000.',
                      );
                      return;
                    }
                    Navigator.of(ctx).pop();
                    await widget.onSetDeviceLimit(val);
                  },
                  child: const Text('Apply Limit'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openAddFolderDialog({
    HostAuthorizedFolderRule? existing,
    String? prefillName,
    String? prefillPath,
  }) async {
    final sec = widget.snapshot.security;
    final nameCtrl = TextEditingController(
      text: existing?.name ?? prefillName ?? '',
    );
    final pathCtrl = TextEditingController(
      text: existing?.path ?? prefillPath ?? '',
    );
    var accessMode = existing?.accessMode ?? 'ReadOnly';
    final selectedDeviceIds = <String>{...?existing?.allowedDeviceIds};
    String? errorMsg;

    await AppModal.showSmoothDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppGlassDialog(
          title: existing == null
              ? 'Share a PC Folder with Mobile'
              : 'Edit Mobile Folder Access',
          subtitle:
              'System folders (Windows, Program Files, and entire drive/user home roots) stay protected automatically.',
          icon: Icons.create_new_folder_rounded,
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
                    labelText: 'Folder Display Name',
                    hintText: 'e.g. Office Documents',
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
                          hintText: r'D:\Shared\OfficeDocs',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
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
                const SizedBox(height: 12),
                const Text(
                  'What Phones Can Do',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('View & Print Only'),
                      selected: accessMode == 'ReadOnly',
                      onSelected: (_) =>
                          setModalState(() => accessMode = 'ReadOnly'),
                    ),
                    ChoiceChip(
                      label: const Text('View, Upload & Create Folders'),
                      selected: accessMode == 'ReadWrite',
                      onSelected: (_) =>
                          setModalState(() => accessMode = 'ReadWrite'),
                    ),
                  ],
                ),
                if (sec.devices.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Only Allow These Phones (leave unchecked for any approved phone)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: sec.devices.map((d) {
                      final picked = selectedDeviceIds.contains(d.deviceId);
                      return FilterChip(
                        label: Text(d.deviceName),
                        selected: picked,
                        onSelected: (v) => setModalState(() {
                          if (v) {
                            selectedDeviceIds.add(d.deviceId);
                          } else {
                            selectedDeviceIds.remove(d.deviceId);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty ||
                        pathCtrl.text.trim().isEmpty) {
                      setModalState(
                        () => errorMsg =
                            'Share name and folder path are required.',
                      );
                      return;
                    }
                    Navigator.of(ctx).pop();
                    await widget.onSaveAuthorizedFolder(
                      id: existing?.id,
                      name: nameCtrl.text.trim(),
                      path: pathCtrl.text.trim(),
                      accessMode: accessMode,
                      allowedDeviceIds: selectedDeviceIds.toList(),
                    );
                  },
                  icon: const Icon(Icons.verified_user_rounded, size: 16),
                  label: Text(existing == null ? 'Save Folder' : 'Save Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    pathCtrl.dispose();
  }

  Future<void> _openDeviceAccessDialog(HostSecurityDevice device) async {
    final sec = widget.snapshot.security;
    var perm = device.permissionLevel;
    final folderIds = <String>{...device.allowedFolderIds};
    var expiryChoice =
        device.fileAccessExpiresAtUtc == null ? 'none' : 'keep';

    await AppModal.showSmoothDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppGlassDialog(
          title: 'Folder Access for ${device.deviceName}',
          subtitle:
              'Requires Windows Administrator approval. Leave all folders unchecked to allow every folder open to phones.',
          icon: Icons.phonelink_lock_rounded,
          maxWidth: 500,
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Permission Level',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Print Only'),
                      selected: perm == 'PrintOnly',
                      onSelected: (_) => setModalState(() => perm = 'PrintOnly'),
                    ),
                    ChoiceChip(
                      label: const Text('View & Print Files'),
                      selected: perm == 'FilesRead',
                      onSelected: (_) => setModalState(() => perm = 'FilesRead'),
                    ),
                    ChoiceChip(
                      label: const Text('View, Print & Upload'),
                      selected: perm == 'FilesReadWrite',
                      onSelected: (_) =>
                          setModalState(() => perm = 'FilesReadWrite'),
                    ),
                  ],
                ),
                if (perm != 'PrintOnly') ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Access Expiry',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (device.fileAccessExpiresAtUtc != null)
                        ChoiceChip(
                          label: Text(
                            'Keep (${formatHostDateTime(device.fileAccessExpiresAtUtc)})',
                          ),
                          selected: expiryChoice == 'keep',
                          onSelected: (_) =>
                              setModalState(() => expiryChoice = 'keep'),
                        ),
                      ChoiceChip(
                        label: const Text('No Expiry'),
                        selected: expiryChoice == 'none',
                        onSelected: (_) =>
                            setModalState(() => expiryChoice = 'none'),
                      ),
                      ChoiceChip(
                        label: const Text('24 Hours'),
                        selected: expiryChoice == '24h',
                        onSelected: (_) =>
                            setModalState(() => expiryChoice = '24h'),
                      ),
                      ChoiceChip(
                        label: const Text('7 Days'),
                        selected: expiryChoice == '7d',
                        onSelected: (_) =>
                            setModalState(() => expiryChoice = '7d'),
                      ),
                      ChoiceChip(
                        label: const Text('30 Days'),
                        selected: expiryChoice == '30d',
                        onSelected: (_) =>
                            setModalState(() => expiryChoice = '30d'),
                      ),
                    ],
                  ),
                  if (sec.authorizedFolders.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'Allowed Folders for This Phone',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: sec.authorizedFolders.map((f) {
                        final picked = folderIds.contains(f.id);
                        return FilterChip(
                          label: Text(f.name),
                          selected: picked,
                          onSelected: (v) => setModalState(() {
                            if (v) {
                              folderIds.add(f.id);
                            } else {
                              folderIds.remove(f.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ],
            ),
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () async {
                    final now = DateTime.now().toUtc();
                    DateTime? expiry;
                    switch (expiryChoice) {
                      case 'keep':
                        expiry = device.fileAccessExpiresAtUtc;
                        break;
                      case '24h':
                        expiry = now.add(const Duration(hours: 24));
                        break;
                      case '7d':
                        expiry = now.add(const Duration(days: 7));
                        break;
                      case '30d':
                        expiry = now.add(const Duration(days: 30));
                        break;
                      default:
                        expiry = null;
                    }
                    Navigator.of(ctx).pop();
                    await widget.onSetDevicePermission(
                      device.deviceId,
                      perm,
                      allowedFolderIds: perm == 'PrintOnly'
                          ? const []
                          : folderIds.toList(),
                      fileAccessExpiresAtUtc:
                          perm == 'PrintOnly' ? null : expiry,
                    );
                  },
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Save Access'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _permColor(String perm, bool blocked) {
    if (blocked) return AppColors.danger;
    return switch (perm) {
      'FilesReadWrite' => AppColors.indigoAccent,
      'FilesRead' => AppColors.success,
      _ => AppColors.brand,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sec = widget.snapshot.security;
    final limit = sec.deviceLimit;

    final filteredAudit = sec.auditLogs.where((e) {
      if (_auditFilter == 'Denied') {
        return e.outcome.toLowerCase() == 'denied' ||
            e.outcome.toLowerCase() == 'failed';
      }
      if (_auditFilter == 'Allowed') {
        return e.outcome.toLowerCase() == 'allowed';
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        // Header + Master Switch
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Security & File Access Control',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Choose whether phones can open folders on this PC, how many phones are allowed, and which folders to share.',
                    style:
                        TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            HostStatusBadge(
              label: sec.fileSharingEnabled ? 'Files Shared' : 'Files Locked',
              color: sec.fileSharingEnabled
                  ? AppColors.success
                  : AppColors.warning,
              icon: sec.fileSharingEnabled
                  ? Icons.lock_open_rounded
                  : Icons.lock_rounded,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Master Switch & Device Limits Row
        AppSurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: (sec.fileSharingEnabled
                              ? AppColors.success
                              : AppColors.warning)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: NitroAnimatedIcon(
                      kind: sec.fileSharingEnabled
                          ? NitroIconKind.sharedFolderUser
                          : NitroIconKind.security,
                      size: 28,
                      online: sec.fileSharingEnabled,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Allow Phones to Access PC Folders',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sec.fileSharingEnabled
                              ? 'Approved phones unlocked with their File PIN or fingerprint can browse the folders listed below.'
                              : 'Locked by default so no phone can see your files. Turning this off disconnects all phones from folders right away while printing still works.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: sec.fileSharingEnabled,
                    onChanged: (v) => widget.onToggleMasterSharing(v),
                  ),
                ],
              ),
              if (sec.fileSharingEnabled) ...[
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 20,
                  runSpacing: 14,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HOW MANY PHONES CAN ACCESS FOLDERS (ADMIN APPROVAL REQUIRED)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final preset in [1, 3, 5, 10])
                              ChoiceChip(
                                label: Text(
                                    '$preset ${preset == 1 ? "Device" : "Devices"}'),
                                selected: limit.maxFileDevices == preset,
                                onSelected: (_) =>
                                    widget.onSetDeviceLimit(preset),
                              ),
                            ChoiceChip(
                              label: Text(
                                limit.maxFileDevices != null &&
                                        ![1, 3, 5, 10]
                                            .contains(limit.maxFileDevices)
                                    ? 'Custom (${limit.maxFileDevices})'
                                    : 'Custom',
                              ),
                              selected: limit.maxFileDevices != null &&
                                  ![1, 3, 5, 10]
                                      .contains(limit.maxFileDevices),
                              onSelected: (_) => _openCustomLimitDialog(),
                            ),
                            ChoiceChip(
                              label: const Text('Unlimited'),
                              selected: limit.isUnlimited,
                              onSelected: (_) => widget.onSetDeviceLimit(null),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: AppColors.brand.withValues(alpha: 0.2)),
                      ),
                      child: Text(
                        limit.isUnlimited
                            ? '${limit.authorizedCount} phone(s) allowed  •  Unlimited'
                            : '${limit.authorizedCount} of ${limit.maxFileDevices} phones allowed  •  ${limit.availableSlots ?? 0} spots free',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.brand,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Auto-lock phone folders after:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    for (final mins in [5, 15, 30, 60])
                      ChoiceChip(
                        label: Text('$mins min'),
                        selected: sec.defaultFileSessionMinutes == mins,
                        onSelected: (_) => widget.onSetSessionTimeout(mins),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Dual QR Section
        const SectionHeader('CONNECT YOUR PHONE'),
        LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 900;
            final standardQrCard = AppSurfaceCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          NitroAnimatedIcon(
                            kind: NitroIconKind.printers,
                            size: 24,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '1. Connect for Printing',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const HostStatusBadge(
                        label: 'Printing Only',
                        color: AppColors.brand,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Scan this first in NitroQ mobile to print and see printer status. Cannot view or open PC folders.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 18,
                    runSpacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      HostQrPreview(
                        base64Png: widget.snapshot.pairing.qrPngBase64,
                        size: 164,
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '8-Digit Pairing PIN',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatSpacedPin(
                              widget.snapshot.pairing.activePairingCode,
                            ),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: AppColors.brand,
                            ),
                          ),
                          const SizedBox(height: 10),
                          NitroNeuPillButton(
                            onPressed: widget.snapshot.pairing.pairingPayload
                                    .isEmpty
                                ? null
                                : () => widget.onCopyText(
                                      widget.snapshot.pairing.pairingPayload,
                                    ),
                            leading: const NitroAnimatedIcon(
                              kind: NitroIconKind.copy,
                              size: 16,
                            ),
                            label: 'Copy Printer Link',
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            );

            final secureQrCard = AppSurfaceCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          NitroAnimatedIcon(
                            kind: NitroIconKind.security,
                            size: 24,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '2. Grant Folder Access',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const HostStatusBadge(
                        label: '60s Code',
                        color: AppColors.indigoAccent,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pick a paired phone below and verify with Windows Hello or your Windows password. Works once within 60 seconds.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Builder(
                    builder: (ctx) {
                      final bindableDevices =
                          sec.devices.where((d) => !d.isBlocked).toList();
                      final selectedTarget = bindableDevices.any(
                              (d) => d.deviceId == _selectedTargetDeviceId)
                          ? _selectedTargetDeviceId
                          : bindableDevices.firstOrNull?.deviceId;
                      final canGenerate = sec.fileSharingEnabled &&
                          !_generatingQr &&
                          selectedTarget != null;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 240),
                                child: ShadSelect<String?>(
                                  value: selectedTarget,
                                  isExpanded: true,
                                  compact: true,
                                  enabled: bindableDevices.isNotEmpty,
                                  hint: 'Select paired device',
                                  prefixWidget: const NitroAnimatedIcon(
                                    kind: NitroIconKind.pairedDevices,
                                    size: 18,
                                  ),
                                  prefixIcon: Icons.smartphone_rounded,
                                  onChanged: bindableDevices.isEmpty
                                      ? null
                                      : (v) => setState(
                                          () => _selectedTargetDeviceId = v),
                                  items: bindableDevices
                                      .map(
                                        (d) => ShadSelectItem<String?>(
                                          value: d.deviceId,
                                          label: 'Phone: ${d.deviceName}',
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              ShadSelect<String>(
                                value: _selectedQrPerm,
                                compact: true,
                                prefixIcon: Icons.lock_open_rounded,
                                onChanged: (v) =>
                                    setState(() => _selectedQrPerm = v),
                                items: const [
                                  ShadSelectItem(
                                    value: 'FilesRead',
                                    label: 'View & Print Files',
                                  ),
                                  ShadSelectItem(
                                    value: 'FilesReadWrite',
                                    label: 'View, Print & Upload',
                                  ),
                                ],
                              ),
                              ShadSelect<int?>(
                                value: _selectedDurationHours,
                                compact: true,
                                prefixIcon: Icons.schedule_rounded,
                                onChanged: (v) =>
                                    setState(() => _selectedDurationHours = v),
                                items: const [
                                  ShadSelectItem<int?>(
                                    value: null,
                                    label: 'No Expiry',
                                  ),
                                  ShadSelectItem<int?>(
                                    value: 24,
                                    label: '24 Hours',
                                  ),
                                  ShadSelectItem<int?>(
                                    value: 168,
                                    label: '7 Days',
                                  ),
                                ],
                              ),
                              FilledButton.icon(
                                onPressed:
                                    canGenerate ? _handleGenerateSecureQr : null,
                                icon: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const NitroAnimatedIcon(
                                    kind: NitroIconKind.connectPhone,
                                    size: 15,
                                  ),
                                ),
                                label: Text(
                                  _activeQr == null
                                      ? 'Create Folder QR'
                                      : 'New Code',
                                ),
                              ),
                            ],
                          ),
                          if (bindableDevices.isEmpty) ...[
                            const SizedBox(height: 10),
                            const Text(
                              'Connect your phone for printing first, then select it above to grant folder access.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.warning,
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  if (!sec.fileSharingEnabled) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Turn ON "Allow Phones to Access PC Folders" above before creating a folder QR code.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                  if (_activeQr != null) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 18,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Opacity(
                          opacity: _qrSecondsLeft > 0 ? 1.0 : 0.25,
                          child: HostQrPreview(
                            base64Png: _activeQr!.qrPngBase64,
                            size: 164,
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              HostStatusBadge(
                                label: _qrSecondsLeft > 0
                                    ? 'Expires in ${_qrSecondsLeft}s'
                                    : 'QR Expired — Regenerate',
                                color: _qrSecondsLeft > 15
                                    ? AppColors.success
                                    : _qrSecondsLeft > 0
                                        ? AppColors.warning
                                        : AppColors.danger,
                              ),
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                value: _qrSecondsLeft / 60.0,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Approved by: ${_activeQr!.verifiedAdmin}\nAccess: ${_activeQr!.permissionLevel == "FilesReadWrite" ? "View, Print & Upload" : "View & Print Files"}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (_qrSecondsLeft > 0)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      widget.onCopyText(_activeQr!.qrPayload),
                                  icon:
                                      const Icon(Icons.copy_rounded, size: 15),
                                  label: const Text('Copy Secure Link'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            );

            if (!sec.fileSharingEnabled) return standardQrCard;

            if (sideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: standardQrCard),
                  const SizedBox(width: 14),
                  Expanded(child: secureQrCard),
                ],
              );
            }
            return Column(
              children: [
                standardQrCard,
                const SizedBox(height: 14),
                secureQrCard,
              ],
            );
          },
        ),
        const SizedBox(height: 22),

        // Authorized Folders Allow-List
        SectionHeader(
          'FOLDERS PHONES CAN OPEN (${sec.authorizedFolders.length})',
          trailing: FilledButton.icon(
            onPressed: _openAddFolderDialog,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Add Folder'),
          ),
        ),
        if (sec.authorizedFolders.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const NitroAnimatedIcon(
                  kind: NitroIconKind.sharedFolders,
                  size: 36,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'No PC folders are shared yet. Click "Add Folder" to choose specific folders your phone is allowed to open.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          )
        else
          ...sec.authorizedFolders.map((folder) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (folder.isReadWrite
                                  ? AppColors.indigoAccent
                                  : AppColors.success)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: NitroAnimatedIcon(
                          kind: folder.isReadWrite
                              ? NitroIconKind.sharedFolderUser
                              : NitroIconKind.sharedFolders,
                          size: 26,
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
                                  folder.name,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                HostStatusBadge(
                                  label: folder.isReadWrite
                                      ? 'View & Upload'
                                      : 'View Only',
                                  color: folder.isReadWrite
                                      ? AppColors.indigoAccent
                                      : AppColors.success,
                                ),
                                HostStatusBadge(
                                  label: folder.allowedDeviceIds.isEmpty
                                      ? 'Any Approved Phone'
                                      : '${folder.allowedDeviceIds.length} Specific Phone(s)',
                                  color: AppColors.windowsBlue,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              folder.path,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.onListFolderEntries != null) ...[
                        OutlinedButton.icon(
                          onPressed: () => showHostFolderBrowserDialog(
                            context,
                            folderName: folder.name,
                            rootPath: folder.path,
                            onLoadEntries: widget.onListFolderEntries!,
                            onPrintFile: widget.onPrintFile,
                            onOpenExplorer: widget.onOpenExplorer == null
                                ? null
                                : () => widget.onOpenExplorer!(folder.path),
                          ),
                          icon: const Icon(Icons.folder_open_rounded, size: 15),
                          label: const Text('View Files'),
                        ),
                        const SizedBox(width: 6),
                      ],
                      IconButton(
                        tooltip: 'Edit Folder',
                        onPressed: () => _openAddFolderDialog(existing: folder),
                        icon: const Icon(Icons.edit_rounded, size: 19),
                      ),
                      IconButton(
                        tooltip: 'Remove Folder',
                        onPressed: () =>
                            widget.onRemoveAuthorizedFolder(folder.id),
                        icon: const NitroAnimatedIcon(
                          kind: NitroIconKind.clearTrash,
                          size: 20,
                          hoverable: true,
                        ),
                      ),
                    ],
                  ),
                ),
              )),

        // Windows Shared Folders currently active on this PC (view files + opt-in + security controls)
        Builder(
          builder: (context) {
            final allValidShares = widget.snapshot.sharedFolders
                .where((s) => s.exists && s.path.isNotEmpty)
                .toList();
            final winShares = allValidShares
                .where((s) => _showSystemWindowsShares || !s.isSpecial)
                .toList();
            final hasSystemShares = allValidShares.any((s) => s.isSpecial);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 18),
                SectionHeader(
                  'WINDOWS SHARED FOLDERS ON THIS PC (${winShares.length})',
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (hasSystemShares)
                        NitroNeuPillButton(
                          onPressed: () => setState(
                            () => _showSystemWindowsShares =
                                !_showSystemWindowsShares,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          leading: NitroAnimatedIcon(
                            kind: NitroIconKind.systemShares,
                            size: 15,
                            active: _showSystemWindowsShares,
                          ),
                          label: _showSystemWindowsShares
                              ? 'Hide System Shares'
                              : 'System Shares',
                        ),
                      if (widget.onRefresh != null)
                        NitroNeuPillButton(
                          onPressed: widget.onRefresh,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          leading: const NitroAnimatedIcon(
                            kind: NitroIconKind.refresh,
                            size: 15,
                          ),
                          label: 'Refresh',
                        ),
                    ],
                  ),
                ),
                if (winShares.isEmpty)
                  AppSurfaceCard(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        const NitroAnimatedIcon(
                          kind: NitroIconKind.sharedFolders,
                          size: 32,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'No Windows folders are currently shared on your local network. Existing Windows network shares appear here with security checks and phone access controls.',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ...winShares.map((s) {
                    final normalizedWinPath = s.path.trim().toLowerCase();
                    final matchedRule = sec.authorizedFolders
                        .where(
                          (f) =>
                              f.path.trim().toLowerCase() == normalizedWinPath,
                        )
                        .firstOrNull;
                    final alreadyOnPhone = matchedRule != null;
                    final blocked = s.isSensitiveBlocked || s.isSpecial;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppSurfaceCard(
                        padding: const EdgeInsets.all(16),
                        borderColor: s.isSensitiveBlocked
                            ? AppColors.danger.withValues(alpha: 0.35)
                            : s.exposesEveryone
                                ? AppColors.warning.withValues(alpha: 0.40)
                                : alreadyOnPhone
                                    ? AppColors.success.withValues(alpha: 0.32)
                                    : null,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: (blocked
                                        ? AppColors.danger
                                        : (alreadyOnPhone
                                            ? AppColors.success
                                            : AppColors.windowsBlue))
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: NitroAnimatedIcon(
                                kind: blocked
                                    ? NitroIconKind.security
                                    : (alreadyOnPhone
                                        ? NitroIconKind.sharedFolderUser
                                        : NitroIconKind.sharedFolders),
                                size: 26,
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
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        s.name,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (s.isSpecial)
                                        const HostStatusBadge(
                                          label: 'System Share (Blocked)',
                                          color: AppColors.warning,
                                        )
                                      else if (s.isSensitiveBlocked)
                                        const HostStatusBadge(
                                          label: 'Blocked (Sensitive Path)',
                                          color: AppColors.danger,
                                        )
                                      else
                                        HostStatusBadge(
                                          label: alreadyOnPhone
                                              ? 'Allowed on Phone'
                                              : 'Windows Only',
                                          color: alreadyOnPhone
                                              ? AppColors.success
                                              : AppColors.warning,
                                        ),
                                      if (s.exposesEveryone)
                                        const HostStatusBadge(
                                          label: 'LAN Open (Everyone)',
                                          color: AppColors.warning,
                                        )
                                      else if (s.accessSummary.isNotEmpty &&
                                          !s.isSpecial)
                                        HostStatusBadge(
                                          label: s.accessSummary,
                                          color: AppColors.windowsBlue,
                                        ),
                                      if (matchedRule != null)
                                        HostStatusBadge(
                                          label: matchedRule.isReadWrite
                                              ? 'Phone: View & Upload'
                                              : 'Phone: View Only',
                                          color: matchedRule.isReadWrite
                                              ? AppColors.indigoAccent
                                              : AppColors.brand,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    s.path,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  if (s.securityNote != null &&
                                      s.securityNote!.trim().isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      s.securityNote!,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: s.isSensitiveBlocked
                                            ? AppColors.danger
                                            : AppColors.warning,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (widget.onListFolderEntries != null &&
                                !blocked) ...[
                              NitroNeuPillButton(
                                onPressed: () => showHostFolderBrowserDialog(
                                  context,
                                  folderName: s.name,
                                  rootPath: s.path,
                                  onLoadEntries: widget.onListFolderEntries!,
                                  onPrintFile: widget.onPrintFile,
                                  onOpenExplorer: widget.onOpenExplorer == null
                                      ? null
                                      : () => widget.onOpenExplorer!(s.path),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                leading: const NitroAnimatedIcon(
                                  kind: NitroIconKind.printQueueDocs,
                                  size: 16,
                                ),
                                label: 'View Files',
                              ),
                              const SizedBox(width: 8),
                            ],
                            if (!blocked && !alreadyOnPhone)
                              NitroNeuPillButton(
                                onPressed: () => _openAddFolderDialog(
                                  prefillName: s.name,
                                  prefillPath: s.path,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                leading: const NitroAnimatedIcon(
                                  kind: NitroIconKind.pairedDevices,
                                  size: 16,
                                ),
                                label: 'Allow on Phone',
                              ),
                            if (!blocked && matchedRule != null) ...[
                              NitroNeuPillButton(
                                onPressed: () => _openAddFolderDialog(
                                  existing: matchedRule,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                leading: const NitroAnimatedIcon(
                                  kind: NitroIconKind.security,
                                  size: 16,
                                ),
                                label: 'Edit Access',
                              ),
                              const SizedBox(width: 8),
                              NitroNeuPillButton(
                                onPressed: () => widget
                                    .onRemoveAuthorizedFolder(matchedRule.id),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                leading: const NitroAnimatedIcon(
                                  kind: NitroIconKind.clearTrash,
                                  size: 16,
                                  hoverable: true,
                                ),
                                label: 'Lock Phone',
                              ),
                            ],
                            if (!s.isSpecial &&
                                widget.onRemoveWindowsShare != null) ...[
                              const SizedBox(width: 8),
                              NitroNeuCircleButton(
                                size: 38,
                                tooltip: 'Stop Windows Network Share',
                                onPressed: () async {
                                  final ok =
                                      await AppModal.showSmoothDialog<bool>(
                                    context: context,
                                    builder: (_) => AppConfirmDialog(
                                      title: 'Stop Network Share?',
                                      message:
                                          'Stop sharing "${s.name}" (${s.path}) on the Windows local network? Requires Windows administrator approval.',
                                      confirmLabel: 'Stop Sharing',
                                      isDestructive: true,
                                      icon: Icons.folder_off_rounded,
                                    ),
                                  );
                                  if (ok == true) {
                                    await widget.onRemoveWindowsShare!(s.name);
                                  }
                                },
                                child: const NitroAnimatedIcon(
                                  kind: NitroIconKind.clearTrash,
                                  size: 18,
                                  hoverable: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
        const SizedBox(height: 22),

        // Device Access & Permissions
        SectionHeader(
          'CONNECTED PHONES (${sec.devices.length})',
        ),
        if (sec.devices.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Text(
              'No phones or tablets connected yet.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          )
        else
          ...sec.devices.map((d) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: _permColor(d.permissionLevel, d.isBlocked)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: NitroAnimatedIcon(
                              kind: d.isBlocked
                                  ? NitroIconKind.stop
                                  : NitroIconKind.pairedDevices,
                              size: 26,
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
                                      d.deviceName,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    HostStatusBadge(
                                      label: d.isBlocked
                                          ? 'Blocked'
                                          : d.permissionDisplayLabel,
                                      color: _permColor(
                                          d.permissionLevel, d.isBlocked),
                                    ),
                                    if (d.hasActiveFileSession)
                                      const HostStatusBadge(
                                        label: 'Unlocked Now',
                                        color: AppColors.success,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'IP: ${d.remoteIp.isEmpty ? "Unknown" : d.remoteIp}  •  Last active: ${formatHostDateTime(d.lastUsedAt)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                if (d.fileAccessAuthorizedAtUtc != null)
                                  Text(
                                    'Folder access added: ${formatHostDateTime(d.fileAccessAuthorizedAtUtc)}  •  Expires: ${d.fileAccessExpiresAtUtc == null ? "No expiry" : formatHostDateTime(d.fileAccessExpiresAtUtc)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ShadSelect<String>(
                            value: d.permissionLevel,
                            compact: true,
                            enabled: !d.isBlocked,
                            onChanged: d.isBlocked
                                ? null
                                : (val) {
                                    if (val != d.permissionLevel) {
                                      widget.onSetDevicePermission(
                                        d.deviceId,
                                        val,
                                        allowedFolderIds: d.allowedFolderIds,
                                        fileAccessExpiresAtUtc:
                                            d.fileAccessExpiresAtUtc,
                                      );
                                    }
                                  },
                            items: const [
                              ShadSelectItem(
                                value: 'PrintOnly',
                                label: 'Print Only',
                              ),
                              ShadSelectItem(
                                value: 'FilesRead',
                                label: 'View & Print Files',
                              ),
                              ShadSelectItem(
                                value: 'FilesReadWrite',
                                label: 'View, Print & Upload',
                              ),
                            ],
                          ),
                          if (!d.isBlocked)
                            OutlinedButton.icon(
                              onPressed: () => _openDeviceAccessDialog(d),
                              icon: const Icon(Icons.tune_rounded, size: 15),
                              label: Text(
                                d.allowedFolderIds.isEmpty
                                    ? 'Folders & Expiry'
                                    : '${d.allowedFolderIds.length} Folder(s) • Expiry',
                              ),
                            ),
                          if (d.permissionLevel != 'PrintOnly')
                            OutlinedButton.icon(
                              onPressed: () =>
                                  widget.onRevokeFileAccess(d.deviceId),
                              icon:
                                  const Icon(Icons.folder_off_rounded, size: 15),
                              label: const Text('Revoke File Access'),
                            ),
                          OutlinedButton.icon(
                            onPressed: () => widget.onSetDeviceBlocked(
                                d.deviceId, !d.isBlocked),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: d.isBlocked
                                  ? AppColors.success
                                  : AppColors.warning,
                            ),
                            icon: Icon(
                              d.isBlocked
                                  ? Icons.lock_open_rounded
                                  : Icons.block_rounded,
                              size: 15,
                            ),
                            label: Text(
                                d.isBlocked ? 'Unblock Device' : 'Block Device'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                widget.onRevokeFullDevice(d.deviceId),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                            ),
                            icon: const NitroAnimatedIcon(
                              kind: NitroIconKind.clearTrash,
                              size: 16,
                              hoverable: true,
                            ),
                            label: const Text('Remove Pairing'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        const SizedBox(height: 22),

        // Security Audit Log
        SectionHeader(
          'RECENT SECURITY ACTIVITY (${filteredAudit.length})',
          trailing: Wrap(
            spacing: 8,
            children: [
              for (final f in ['All', 'Allowed', 'Denied'])
                ChoiceChip(
                  label: Text(f),
                  selected: _auditFilter == f,
                  onSelected: (_) => setState(() => _auditFilter = f),
                ),
              NitroNeuPillButton(
                onPressed: sec.auditLogs.isEmpty ? null : widget.onClearAudit,
                leading: const NitroAnimatedIcon(
                  kind: NitroIconKind.clearTrash,
                  size: 16,
                  hoverable: true,
                ),
                label: 'Clear',
              ),
            ],
          ),
        ),
        AppSurfaceCard(
          padding: const EdgeInsets.all(14),
          child: filteredAudit.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'No security audit entries matching "$_auditFilter".',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                )
              : Column(
                  children: filteredAudit.take(50).map((entry) {
                    final denied = entry.outcome.toLowerCase() == 'denied' ||
                        entry.outcome.toLowerCase() == 'failed';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          vertical: 8, horizontal: 6),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: colors.outlineVariant.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          HostStatusBadge(
                            label: entry.outcome,
                            color: denied
                                ? AppColors.danger
                                : AppColors.success,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${entry.action} • ${entry.target}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${formatHostDateTime(entry.timestampUtc)}  •  ${entry.deviceName} (${entry.remoteIp})  •  ${entry.details}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }
}
