import 'package:flutter/material.dart';
import '../models/print_host.dart';
import '../services/app_controller.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../utils/host_pairing_helper.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/nitro_mobile_artwork.dart';
import '../widgets/shadcn_controls.dart';

/// Full-screen form for adding or editing a Windows Print Host, matching the
/// spacious layout of [EditWindowsPrinterScreen] and [EditIppPrinterScreen].
class EditPrintHostScreen extends StatefulWidget {
  const EditPrintHostScreen({
    super.key,
    required this.controller,
    this.current,
  });

  final AppController controller;
  final PrintHost? current;

  @override
  State<EditPrintHostScreen> createState() => _EditPrintHostScreenState();
}

class _EditPrintHostScreenState extends State<EditPrintHostScreen> {
  final _formKey = GlobalKey<FormState>();
  final WindowsConnectorService _connector = const WindowsConnectorService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _siteCtrl;
  late final TextEditingController _tokenCtrl;
  late final TextEditingController _fingerprintCtrl;

  PrintHost? _pairedHost;
  bool _secure = true;
  bool _obscureToken = true;
  bool _testing = false;
  bool _saving = false;
  String _testResult = '';

  @override
  void initState() {
    super.initState();
    final h = widget.current;
    _pairedHost = h;
    _nameCtrl = TextEditingController(text: h?.name ?? 'Office PC');
    _hostCtrl = TextEditingController(text: h?.host ?? '192.168.0.209');
    _portCtrl = TextEditingController(text: (h?.port ?? 9123).toString());
    _siteCtrl = TextEditingController(text: h?.siteLabel ?? 'Local Office');
    _tokenCtrl = TextEditingController(text: h?.authToken ?? '');
    _fingerprintCtrl = TextEditingController(text: h?.certificateSha256 ?? '');
    _secure = h?.secure ?? true;
    runAfterTransition(context, _loadTokenIfMissing);
  }

  Future<void> _loadTokenIfMissing() async {
    final current = widget.current;
    if (current == null || _tokenCtrl.text.isNotEmpty) return;
    final savedToken = await widget.controller.getHostAuthToken(current.id);
    if (savedToken != null && savedToken.isNotEmpty && mounted) {
      setState(() => _tokenCtrl.text = savedToken);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _siteCtrl.dispose();
    _tokenCtrl.dispose();
    _fingerprintCtrl.dispose();
    super.dispose();
  }

  void _applyPairedHost(PrintHost paired) {
    setState(() {
      _pairedHost = paired;
      _nameCtrl.text = paired.name;
      _hostCtrl.text = paired.host;
      _portCtrl.text = paired.port.toString();
      if (paired.siteLabel.isNotEmpty) {
        _siteCtrl.text = paired.siteLabel;
      }
      _secure = paired.secure;
      _fingerprintCtrl.text = paired.certificateSha256;
      _tokenCtrl.text = paired.authToken;
      _testResult =
          'SUCCESS: Paired with ${paired.name} (${paired.host}). ${paired.discoveredPrinters.length} printer(s) found.';
    });
  }

  Future<void> _scanWithCamera() async {
    final paired = await HostPairingHelper.scanAndPairWithCamera(
      context,
      controller: widget.controller,
      connector: _connector,
    );
    if (paired == null || !mounted) return;
    _applyPairedHost(paired);
  }

  Future<void> _pairWithPinOrLink() async {
    final paired = await HostPairingHelper.showPairDialog(
      context,
      controller: widget.controller,
      initialHost: _pairedHost ?? widget.current,
      initialIp: _hostCtrl.text.trim(),
      initialPort: int.tryParse(_portCtrl.text.trim()) ?? 9123,
      connector: _connector,
    );
    if (paired == null || !mounted) return;
    _applyPairedHost(paired);
  }

  static String _friendlyOs(String? rawOs) {
    if (rawOs == null || rawOs.trim().isEmpty) return 'Windows';
    final match = RegExp(r'Windows NT 10\.0\.(\d+)').firstMatch(rawOs);
    if (match != null) {
      final build = int.tryParse(match.group(1) ?? '') ?? 0;
      return build >= 22000 ? 'Windows 11' : 'Windows 10';
    }
    if (rawOs.contains('Windows')) return 'Windows PC';
    return rawOs.trim();
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = '';
    });

    final targetHost = _hostCtrl.text.trim();
    final targetPort = int.tryParse(_portCtrl.text.trim()) ?? 9123;
    final targetToken = _tokenCtrl.text.trim();

    final res = await _connector.checkStatus(
      targetHost,
      targetPort,
      authToken: targetToken.isNotEmpty ? targetToken : null,
      secure: _secure,
      certificateSha256: _fingerprintCtrl.text.trim(),
    );

    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res.isOnline
          ? 'SUCCESS: Connected to ${res.hostname ?? targetHost} (${res.latencyMs ?? 0}ms • ${_friendlyOs(res.osInfo)}).'
          : 'FAILED: ${res.message}';
    });
  }

  Future<void> _saveHost() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final base = _pairedHost ?? widget.current;
    final hostId = base?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
    final token = _tokenCtrl.text.trim();

    final host = PrintHost(
      id: hostId,
      name: _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 9123,
      siteLabel: _siteCtrl.text.trim().isNotEmpty
          ? _siteCtrl.text.trim()
          : 'Local Network',
      authToken: token,
      secure: _secure,
      certificateSha256: _fingerprintCtrl.text.trim(),
      status: base?.status ?? HostHealthStatus.unknown,
      latencyMs: base?.latencyMs,
      osInfo: base?.osInfo,
      discoveredPrinters: base?.discoveredPrinters ?? const [],
    );

    await widget.controller.saveHost(host, authToken: token);
    if (!mounted) return;
    Navigator.pop(context, host);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final isEdit = widget.current != null;
    final isCompactWidth = MediaQuery.sizeOf(context).width < 360;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: RepaintBoundary(
          child: BrandedAppBarTitle(
            icon: Icons.dns_rounded,
            iconWidget: const MobileHostClayIcon(
              kind: MobileHostIconKind.pcOnline,
              size: 24,
            ),
            title: isEdit ? 'Edit Print Host' : 'Add Print Host',
            subtitle: 'Windows PC Connection',
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    // Quick Pairing Card (fills fields automatically)
                    AppSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      borderRadius: 18,
                      borderColor: AppColors.windowsBlue.withValues(alpha: 0.22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : const Color(0xFFE7EEFC)
                                          .withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.cardBorder(isDark),
                                    width: 0.85,
                                  ),
                                ),
                                child: const Center(
                                  child: MobileHostClayIcon(
                                    kind: MobileHostIconKind.qrScan,
                                    size: 26,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Quick Auto-Setup',
                                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                    ),
                                    Text(
                                      'Auto-fill via QR or PIN',
                                      style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: _scanWithCamera,
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Scan QR',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _pairWithPinOrLink,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.pin_outlined, size: 18),
                                  label: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _tokenCtrl.text.trim().isEmpty
                                          ? 'Pair with PIN'
                                          : 'Re-Pair PC',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    const SectionHeader('PC DETAILS'),
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PC display name',
                        hintText: 'e.g. Office PC',
                        prefixIcon: Icon(Icons.badge_outlined, size: 18),
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _hostCtrl,
                      decoration: const InputDecoration(
                        labelText: 'IP address or hostname',
                        hintText: 'e.g. 192.168.15.12',
                        prefixIcon: Icon(Icons.lan_outlined, size: 18),
                      ),
                      validator: (v) {
                        final input = v?.trim() ?? '';
                        if (input.isEmpty ||
                            input.contains('/') ||
                            input.contains(' ') ||
                            input.contains('://')) {
                          return 'Enter IP or hostname only';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    if (isCompactWidth) ...[
                      TextFormField(
                        controller: _portCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Port (Default: 9123)',
                          hintText: '9123',
                          prefixIcon: Icon(Icons.settings_ethernet_rounded, size: 18),
                        ),
                        validator: (v) {
                          final p = int.tryParse(v ?? '');
                          return p == null || p < 1 || p > 65535 ? '1–65535' : null;
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _siteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Location label',
                          hintText: 'e.g. Local Office',
                          prefixIcon: Icon(Icons.location_on_outlined, size: 18),
                        ),
                      ),
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Port',
                                hintText: '9123',
                                prefixIcon: Icon(Icons.settings_ethernet_rounded, size: 18),
                              ),
                              validator: (v) {
                                final p = int.tryParse(v ?? '');
                                return p == null || p < 1 || p > 65535 ? '1–65535' : null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _siteCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Location label',
                                hintText: 'e.g. Local Office',
                                prefixIcon: Icon(Icons.location_on_outlined, size: 18),
                              ),
                            ),
                          ),
                        ],
                      ),

                    const SizedBox(height: 20),
                    const SectionHeader('SECURITY & PAIRING'),
                    AppSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      borderRadius: 18,
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(() => _secure = !_secure),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Secure HTTPS connection',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Verify PC certificate',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    ShadSwitch(
                                      value: _secure,
                                      semanticsLabel: 'Secure HTTPS connection',
                                      onChanged: (value) =>
                                          setState(() => _secure = value),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: !_secure
                                  ? const SizedBox(width: double.infinity)
                                  : Column(
                                      children: [
                                        const SizedBox(height: 10),
                                        TextFormField(
                                          controller: _fingerprintCtrl,
                                          decoration: const InputDecoration(
                                            labelText: 'Certificate SHA-256 fingerprint',
                                            hintText: '64-character fingerprint from PC',
                                            prefixIcon: Icon(Icons.fingerprint_rounded, size: 18),
                                          ),
                                          validator: (value) {
                                            if (!_secure) return null;
                                            final normalized = WindowsConnectorService
                                                .normalizeCertificateFingerprint(value ?? '');
                                            return normalized.length == 64
                                                ? null
                                                : 'Enter 64-character SHA-256 fingerprint';
                                          },
                                        ),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: _tokenCtrl,
                              obscureText: _obscureToken,
                              decoration: InputDecoration(
                                labelText: 'Pairing token',
                                hintText: 'Filled automatically after QR / PIN pairing',
                                prefixIcon: const Icon(Icons.vpn_key_outlined, size: 18),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscureToken
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscureToken = !_obscureToken),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),
                    const SectionHeader('CONNECTION CHECK'),
                    OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _testing
                          ? const InlineSpinner(size: 18)
                          : const Icon(Icons.network_check_rounded, size: 20),
                      label: Text(
                        _testing ? 'Testing Connection...' : 'Test Connection Now',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),

                    if (_testResult.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: _testResult.startsWith('SUCCESS')
                              ? (isDark ? const Color(0xFF0E2A1E) : const Color(0xFFE6F7F0))
                              : (isDark ? const Color(0xFF321315) : const Color(0xFFFEE2E2)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (_testResult.startsWith('SUCCESS')
                                    ? AppColors.success
                                    : AppColors.danger)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _testResult.startsWith('SUCCESS')
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              color: _testResult.startsWith('SUCCESS')
                                  ? AppColors.success
                                  : AppColors.danger,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _testResult,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                  color: _testResult.startsWith('SUCCESS')
                                      ? (isDark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF065F46))
                                      : (isDark
                                          ? const Color(0xFFF87171)
                                          : const Color(0xFF991B1B)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                ),
              ),
              ),
            ),

            // Fixed Bottom Action Bar (matching Add/Edit Printer screens)
            RepaintBoundary(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F1523) : Colors.white,
                  border: Border(
                    top: BorderSide(color: AppColors.cardBorder(isDark)),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF0D56DF), Color(0xFF003EB8)],
                          ),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0040C0)
                                  .withValues(alpha: 0.24),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _saving ? null : _saveHost,
                            child: Center(
                              child: _saving
                                  ? const InlineSpinner(
                                      size: 20,
                                      color: Colors.white,
                                    )
                                  : Text(
                                      isEdit ? 'Save Changes' : 'Save Host',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
