import 'package:flutter/material.dart';
import '../models/printer_device.dart';
import '../models/printer_health.dart';
import '../services/app_controller.dart';
import '../services/ipp_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/nitro_mobile_artwork.dart';

class EditIppPrinterScreen extends StatefulWidget {
  const EditIppPrinterScreen({
    super.key,
    required this.controller,
    this.current,
  });

  final AppController controller;
  final PrinterDevice? current;

  @override
  State<EditIppPrinterScreen> createState() => _EditIppPrinterScreenState();
}

class _EditIppPrinterScreenState extends State<EditIppPrinterScreen> {
  final _formKey = GlobalKey<FormState>();
  final IppService _ipp = IppService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _groupCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _pathCtrl;

  PrinterCapabilities? _probedCapabilities;
  bool _secure = false;
  bool _testing = false;
  bool _saving = false;
  String _testResult = '';

  @override
  void initState() {
    super.initState();
    final p = widget.current;
    _nameCtrl = TextEditingController(text: p?.name ?? 'Office IPP Printer');
    _groupCtrl = TextEditingController(text: p?.groupName ?? '');
    _hostCtrl = TextEditingController(text: p?.host ?? '192.168.1.100');
    _portCtrl = TextEditingController(text: (p?.port ?? 631).toString());
    _pathCtrl = TextEditingController(text: p?.path ?? '/ipp/print');
    _secure = p?.secure ?? false;
    _probedCapabilities = p?.capabilities;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _groupCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _pathCtrl.dispose();
    super.dispose();
  }

  static Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: SectionHeader(title),
    );
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = '';
    });

    final candidate = PrinterDevice(
      id: widget.current?.id ?? 'test_probe',
      name: _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 631,
      path: _pathCtrl.text.trim(),
      secure: _secure,
      type: PrinterType.ipp,
    );

    try {
      final cap = await _ipp.probe(candidate);
      if (!mounted) return;
      final caps = cap.toPrinterCapabilities();
      final summary = caps.summaryLine;
      setState(() {
        _testing = false;
        _probedCapabilities = caps;
        _testResult =
            'SUCCESS: Online (${cap.state}) • ${summary.isNotEmpty ? '$summary • ' : ''}PDF: ${cap.acceptsPdf ? 'Supported' : 'Not advertised'}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testResult = 'FAILED: $e';
      });
    }
  }

  Future<void> _savePrinter() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final key = widget.current?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
    final device = PrinterDevice(
      id: key,
      name: _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: int.parse(_portCtrl.text.trim()),
      path: _pathCtrl.text.trim(),
      secure: _secure,
      isFavorite: widget.current?.isFavorite ?? false,
      groupName: _groupCtrl.text.trim(),
      serviceIdentity: widget.current?.serviceIdentity,
      capabilities: _probedCapabilities ?? widget.current?.capabilities,
      type: PrinterType.ipp,
    );

    await widget.controller.savePrinter(device);
    if (!mounted) return;

    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEdit = widget.current != null;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: RepaintBoundary(
          child: BrandedAppBarTitle(
            icon: Icons.print_rounded,
            iconWidget: const MobilePrinterClayIcon(
              kind: MobilePrinterIconKind.wifiPrinter,
              size: 28,
            ),
            title: isEdit ? 'Edit IPP Printer' : 'Add IPP Printer',
            subtitle: 'Direct Network / Wi-Fi IPP (AirPrint)',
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
                    _sectionHeader('PRINTER IDENTIFICATION'),
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Printer display name',
                        hintText: 'e.g. Office Color LaserJet',
                        prefixIcon: Icon(Icons.print_outlined, size: 18),
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _groupCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Group / location (optional)',
                        hintText: 'e.g. Office, Home, Accounts',
                        prefixIcon: Icon(Icons.workspaces_outlined, size: 18),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final presetGroup in {
                          ...widget.controller.printerGroups,
                          'Office',
                          'Home',
                          'Accounts',
                          'Warehouse',
                        })
                          ActionChip(
                            label: Text(
                              presetGroup,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setState(() => _groupCtrl.text = presetGroup),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _hostCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Printer IP address or hostname',
                        hintText: 'e.g. 192.168.1.100',
                        prefixIcon: Icon(Icons.lan_outlined, size: 18),
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _portCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Port (Default: 631)',
                              hintText: '631',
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
                          flex: 2,
                          child: TextFormField(
                            controller: _pathCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Queue path',
                              hintText: '/ipp/print',
                              prefixIcon: Icon(Icons.alt_route_rounded, size: 18),
                            ),
                            validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _sectionHeader('SECURITY (TLS)'),
                    AppSurfaceCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      borderRadius: 20,
                      child: Material(
                        color: Colors.transparent,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Use Secure IPPS (TLS)',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          subtitle: const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text(
                              'Encrypt traffic over HTTPS / IPPS port (443 or 631).',
                              style: TextStyle(fontSize: 12, height: 1.35),
                            ),
                          ),
                          value: _secure,
                          onChanged: (v) => setState(() => _secure = v),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _sectionHeader('LIVE DIAGNOSTICS'),
                    OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _testing
                          ? const InlineSpinner(size: 18)
                          : const Icon(Icons.network_check_rounded, size: 20),
                      label: Text(
                        _testing ? 'Testing IPP Endpoint...' : 'Test Connection Now',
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
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444)).withValues(alpha: 0.35),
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
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFEF4444),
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
                                      ? (isDark ? const Color(0xFF34D399) : const Color(0xFF065F46))
                                      : (isDark ? const Color(0xFFF87171) : const Color(0xFF991B1B)),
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
            // Fixed Bottom Action Bar
            RepaintBoundary(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: AppColors.cardFill(isDark),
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
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                        ),
                        child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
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
                            colors: [Color(0xFF3282FF), Color(0xFF1745DF)],
                          ),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF1745DF).withValues(alpha: 0.24),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _saving ? null : _savePrinter,
                            child: Center(
                              child: _saving
                                  ? const InlineSpinner(size: 20, color: Colors.white)
                                  : Text(
                                      isEdit ? 'Save Changes' : 'Save Printer',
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
