import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_dropdown.dart';
import '../widgets/lumen_icons.dart';

class DnsProviderOption {
  const DnsProviderOption({
    required this.id,
    required this.label,
    required this.desc,
  });

  final String id;
  final String label;
  final String desc;
}

const List<DnsProviderOption> kDnsProviderOptions = [
  DnsProviderOption(
    id: 'system',
    label: 'Bawaan perangkat',
    desc: 'Memakai DNS asli dari jaringan/perangkat.',
  ),
  DnsProviderOption(
    id: 'cloudflare',
    label: 'Cloudflare (1.1.1.1)',
    desc: '1.1.1.1 · Tanpa filter (non-family), cepat dan stabil via DoH.',
  ),
  DnsProviderOption(
    id: 'google',
    label: 'Google (8.8.8.8)',
    desc: '8.8.8.8 · Tanpa filter (non-family), andal untuk sebagian besar situs.',
  ),
  DnsProviderOption(
    id: 'quad9',
    label: 'Quad9 Unsecured',
    desc: '9.9.9.10 · Varian tanpa blokir / tanpa filter konten.',
  ),
  DnsProviderOption(
    id: 'adguard',
    label: 'AdGuard Tanpa Filter',
    desc: '94.140.14.140 · Varian non-filtering, tidak memblokir situs dewasa.',
  ),
  DnsProviderOption(
    id: 'dnssb',
    label: 'DNS.SB',
    desc: '185.222.222.222 · Tanpa filter (non-family), berfokus pada privasi.',
  ),
  DnsProviderOption(
    id: 'custom',
    label: 'Custom DoH',
    desc: 'Masukkan URL server DNS-over-HTTPS (https://...) sendiri.',
  ),
];

class NetworkSettingsSection extends StatefulWidget {
  const NetworkSettingsSection({super.key, required this.controller});

  final AppController controller;

  @override
  State<NetworkSettingsSection> createState() => _NetworkSettingsSectionState();
}

class _NetworkSettingsSectionState extends State<NetworkSettingsSection> {
  final _customCtrl = TextEditingController();
  bool _syncedInitial = false;
  bool _testingDns = false;
  String? _dnsTestStatus;
  bool _dnsTestOk = false;

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _testDns() async {
    setState(() {
      _testingDns = true;
      _dnsTestStatus = null;
    });
    try {
      final result = await widget.controller.backend.testDnsConnection();
      if (!mounted) return;
      setState(() {
        _testingDns = false;
        _dnsTestOk = true;
        _dnsTestStatus = result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testingDns = false;
        _dnsTestOk = false;
        _dnsTestStatus = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _saveCustomUrl() async {
    final raw = _customCtrl.text.trim();
    if (raw.isEmpty || !raw.startsWith('https://')) {
      showLumenToast(
        context,
        'URL DoH harus diawali dengan https:// (contoh: https://cloudflare-dns.com/dns-query)',
      );
      return;
    }
    await widget.controller.updateSetting('dns_custom_url', raw);
    await widget.controller.updateSetting('dns_provider', 'custom');
    if (mounted) {
      showLumenToast(context, 'DNS Custom DoH diterapkan');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final s = widget.controller.settings;
    final storedProvider = s['dns_provider'] ?? 'system';
    final selected = kDnsProviderOptions.any((o) => o.id == storedProvider)
        ? storedProvider
        : 'system';
    final selectedOpt =
        kDnsProviderOptions.firstWhere((o) => o.id == selected);
    final storedCustom = s['dns_custom_url'] ?? '';
    if (!_syncedInitial && storedCustom.isNotEmpty) {
      _customCtrl.text = storedCustom;
      _syncedInitial = true;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Jaringan & DNS', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        LumenPanel(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 14,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LumenIcon(
                        LumenIconName.browse,
                        size: 22,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: 14),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'DNS aplikasi (DoH)',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                selectedOpt.desc,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: LumenDropdown<String>(
                      key: const ValueKey('dns_provider_dropdown'),
                      value: selected,
                      expanded: true,
                      options: [
                        for (final opt in kDnsProviderOptions)
                          LumenDropdownOption(opt.id, opt.label),
                      ],
                      onChanged: (v) async {
                        setState(() => _dnsTestStatus = null);
                        await widget.controller
                            .updateSetting('dns_provider', v);
                        if (context.mounted && v != 'custom') {
                          final label = kDnsProviderOptions
                              .firstWhere((o) => o.id == v)
                              .label;
                          showLumenToast(context, 'DNS diubah ke $label');
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (selected == 'custom')
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('dns_custom_url_field'),
                      controller: _customCtrl,
                      onSubmitted: (_) => _saveCustomUrl(),
                      decoration: InputDecoration(
                        labelText: 'URL server DoH (RFC 8484)',
                        hintText: 'https://cloudflare-dns.com/dns-query',
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(LumenTokens.radiusSm),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    LumenButton(
                      label: 'Simpan URL DNS',
                      onPressed: _saveCustomUrl,
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 14,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Uji koneksi DNS',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _dnsTestStatus ??
                              'Pastikan server DoH dapat dijangkau dari jaringan Anda.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                color: _dnsTestStatus == null
                                    ? colors.textMuted
                                    : (_dnsTestOk
                                        ? colors.successInk
                                        : colors.danger),
                              ),
                        ),
                      ],
                    ),
                  ),
                  LumenButton(
                    label: _testingDns ? 'Menguji...' : 'Tes DNS',
                    ghost: true,
                    onPressed: _testingDns ? null : _testDns,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'DNS DoH mengenkripsi pencarian domain untuk ekstensi, thumbnail, WebView, dan video. Jika hasil tes DNS aktif tetapi situs tertentu tetap gagal dibuka, ISP Anda memblokir pada tingkat SNI/IP sehingga memerlukan VPN/WARP di perangkat.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
