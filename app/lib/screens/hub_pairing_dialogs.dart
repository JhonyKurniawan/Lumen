import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../platform/android_platform.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';

Future<void> showHubQrDialog(
  BuildContext context,
  AppController controller,
) async {
  PairingQrDto qr;
  try {
    qr = await controller.backend.hubPairingQr();
  } catch (e) {
    if (context.mounted) showLumenToast(context, 'Gagal membuat QR: $e');
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _HubQrDialog(controller: controller, initialQr: qr),
  );
}

class _HubQrDialog extends StatefulWidget {
  const _HubQrDialog({required this.controller, required this.initialQr});

  final AppController controller;
  final PairingQrDto initialQr;

  @override
  State<_HubQrDialog> createState() => _HubQrDialogState();
}

class _HubQrDialogState extends State<_HubQrDialog> {
  late PairingQrDto _qr = widget.initialQr;
  bool _refreshing = false;

  Future<void> _regenerate() async {
    setState(() => _refreshing = true);
    try {
      final fresh = await widget.controller.backend.hubPairingQr();
      if (mounted) setState(() => _qr = fresh);
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal memuat kode baru: $e');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final shortPin = _qr.certSha256.length >= 16
        ? '${_qr.certSha256.substring(0, 8)}...${_qr.certSha256.substring(_qr.certSha256.length - 8)}'
        : _qr.certSha256;

    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text('QR pairing · ${_qr.pcName}'),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                ),
                child: QrImageView(
                  data: _qr.qrJson,
                  size: 210,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Kode: ${_qr.pairingCode}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '${_qr.host}:${_qr.port} · SHA-256 $shortPin',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Text(
                'Berlaku 5 menit, sekali pakai. Sertifikat TLS disematkan di QR.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _refreshing ? null : _regenerate,
          child: const Text('Buat ulang'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _qr.qrJson));
            if (context.mounted) {
              showLumenToast(context, 'Data QR disalin ke clipboard');
            }
          },
          child: const Text('Salin data QR'),
        ),
        LumenButton(
          label: 'Tutup',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// One-step QR pairing flow: on Android (without a pre-selected LAN hub) opens
/// the native camera scanner immediately and pairs automatically using the
/// device's real model/name — no manual JSON or name form required.
Future<PairedHubDto?> pairWithPcAuto(
  BuildContext context,
  AppController controller, {
  DiscoveredHubDto? prefilledHub,
  Future<AndroidQrScanResult?> Function()? qrScanner,
}) async {
  if (prefilledHub == null && (qrScanner != null || Platform.isAndroid)) {
    final scan = await (qrScanner ?? AndroidPlatform.scanPairingQr)();
    if (!context.mounted || scan == null || scan.status == 'cancelled') {
      return null;
    }
    if (scan.isScanned) {
      final deviceName = scan.deviceName.trim().isNotEmpty
          ? scan.deviceName.trim()
          : await AndroidPlatform.getDeviceName();
      try {
        final paired = await controller.backend.hubPair(
          scan.qrJson,
          deviceName,
        );
        return paired;
      } catch (e) {
        if (context.mounted) {
          showLumenToast(
            context,
            'Gagal memasangkan: ${e.toString().replaceFirst('Exception: ', '')}',
          );
        }
        return null;
      }
    }
    if (!scan.isManualRequested) return null;
    return showPairWithPcDialog(
      context,
      controller,
      defaultDeviceName: scan.deviceName,
    );
  }

  final deviceName = Platform.isAndroid
      ? await AndroidPlatform.getDeviceName()
      : 'Lumen Klien';
  if (!context.mounted) return null;
  return showPairWithPcDialog(
    context,
    controller,
    prefilledHub: prefilledHub,
    defaultDeviceName: deviceName,
  );
}

Future<String?> showRenamePeerDialog(
  BuildContext context,
  PeerInfoDto peer,
) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _RenamePeerDialog(initialName: peer.name),
  );
}

class _RenamePeerDialog extends StatefulWidget {
  const _RenamePeerDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenamePeerDialog> createState() => _RenamePeerDialogState();
}

class _RenamePeerDialogState extends State<_RenamePeerDialog> {
  late final _ctrl = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final clean = _ctrl.text.trim();
    if (clean.isEmpty) return;
    Navigator.of(context).pop(clean);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      title: const Text('Ubah nama perangkat'),
      content: SizedBox(
        width: 340,
        child: TextField(
          controller: _ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama perangkat',
            hintText: 'Contoh: HP Infinix',
          ),
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: 'Simpan',
          onPressed: _save,
        ),
      ],
    );
  }
}

Future<PairedHubDto?> showPairWithPcDialog(
  BuildContext context,
  AppController controller, {
  DiscoveredHubDto? prefilledHub,
  String? defaultDeviceName,
}) {
  return showDialog<PairedHubDto>(
    context: context,
    builder: (ctx) => _PairWithPcDialog(
      controller: controller,
      prefilledHub: prefilledHub,
      defaultDeviceName: defaultDeviceName,
    ),
  );
}

class _PairWithPcDialog extends StatefulWidget {
  const _PairWithPcDialog({
    required this.controller,
    this.prefilledHub,
    this.defaultDeviceName,
  });

  final AppController controller;
  final DiscoveredHubDto? prefilledHub;
  final String? defaultDeviceName;

  @override
  State<_PairWithPcDialog> createState() => _PairWithPcDialogState();
}

class _PairWithPcDialogState extends State<_PairWithPcDialog> {
  final _qrCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  late final _nameCtrl = TextEditingController(
    text: (widget.defaultDeviceName?.trim().isNotEmpty ?? false)
        ? widget.defaultDeviceName!.trim()
        : (Platform.isAndroid ? 'HP Android' : 'Lumen Klien'),
  );
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _qrCtrl.dispose();
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      String payload;
      final hub = widget.prefilledHub;
      if (hub != null && _qrCtrl.text.trim().isEmpty) {
        final code = _codeCtrl.text.trim();
        if (code.length < 4) {
          throw Exception('Masukkan kode pairing 6 digit dari layar PC');
        }
        payload = jsonEncode({
          'host': hub.host,
          'port': hub.port,
          'cert_sha256': hub.certSha256,
          'pairing_code': code,
          'pc_name': hub.pcName,
          'expires_at_ms':
              DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        });
      } else {
        payload = _qrCtrl.text.trim();
        if (payload.isEmpty) {
          throw Exception('Tempel data JSON QR dari PC Hub terlebih dahulu');
        }
      }
      final paired = await widget.controller.backend.hubPair(
        payload,
        _nameCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(paired);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final hub = widget.prefilledHub;
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(hub != null ? 'Pasangkan · ${hub.pcName}' : 'Pasangkan dengan PC Hub'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama perangkat ini',
                ),
              ),
              const SizedBox(height: 12),
              if (hub != null) ...[
                Text(
                  '${hub.host}:${hub.port}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _codeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Kode pairing 6 digit',
                    hintText: 'Contoh: 482910',
                  ),
                ),
                const SizedBox(height: 10),
              ] else ...[
                TextField(
                  controller: _qrCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Data QR pairing (JSON)',
                    hintText: '{"host":"192.168...","port":41777,...}',
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    LumenIcon(LumenIconName.info, size: 16, color: colors.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.danger),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: _submitting ? 'Memasangkan...' : 'Pasangkan',
          onPressed: _submitting ? null : _submit,
        ),
      ],
    );
  }
}
