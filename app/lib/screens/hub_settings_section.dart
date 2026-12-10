import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../platform/desktop_tray.dart';
import '../platform/secure_store.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import 'hub_pairing_dialogs.dart';

class HubSettingsSection extends StatefulWidget {
  const HubSettingsSection({super.key, required this.controller});

  final AppController controller;

  /// Reconnects to a previously paired PC Hub using saved credentials without
  /// requiring the user to scan a QR code again.
  static Future<bool> reconnectSavedHub(AppController controller) async {
    if (!controller.isHubEnabled) return false;
    final s = controller.settings;
    final host = s['hub_paired_host']?.trim() ?? '';
    final port = int.tryParse(s['hub_paired_port'] ?? '') ?? 0;
    final sha = s['hub_paired_cert_sha256']?.trim() ?? '';
    final pcName = s['hub_paired_pc_name']?.trim() ?? 'PC Hub';
    if (host.isEmpty || port <= 0 || sha.isEmpty) return false;
    try {
      final token =
          await SecureStore.read(controller.backend, 'hub_device_token');
      if (token == null || token.isEmpty) return false;
      final flushed = await controller.backend.hubConnectPaired(
        host: host,
        port: port,
        certSha256: sha,
        deviceToken: token,
        pcName: pcName,
      );
      if (flushed > 0) controller.bumpLibraryRevision();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  State<HubSettingsSection> createState() => _HubSettingsSectionState();
}

class _HubSettingsSectionState extends State<HubSettingsSection> {
  HubOverviewDto? _overview;
  List<PeerInfoDto> _peers = const [];
  List<DiscoveredHubDto> _discovered = const [];
  bool _autostart = false;
  bool _busy = false;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  bool _isHubEnabled(HubOverviewDto? ov) {
    final explicit = widget.controller.settings['hub_enabled'];
    if (explicit != null) return explicit == 'true';
    if (widget.controller.isHubEnabled) return true;
    return (ov?.serverRunning == true && (ov?.serverPeerCount ?? 0) > 0) ||
        ov?.pairedConnected == true;
  }

  Future<void> _refresh() async {
    try {
      final overview = await widget.controller.backend.hubOverview();
      final enabled = _isHubEnabled(overview);
      final peers = enabled && overview.serverRunning
          ? await widget.controller.backend.hubPeers()
          : const <PeerInfoDto>[];
      final autostart = enabled && Platform.isWindows
          ? await widget.controller.backend.getWindowsAutostart()
          : false;
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _peers = peers;
        _autostart = autostart;
      });
    } catch (_) {
      // Leave previous state if backend query fails during startup/tests.
    }
  }

  Future<void> _toggleHubEnabled(bool value) async {
    setState(() => _busy = true);
    try {
      await widget.controller.updateSetting('hub_enabled', '$value');
      if (!value) {
        _discovered = const [];
        if (DesktopTrayController.isSupported) {
          await DesktopTrayController.instance.setCloseToTray(false);
        }
      } else {
        final closeToTray =
            (widget.controller.settings['hub_close_to_tray'] ?? 'false') ==
                'true';
        if (DesktopTrayController.isSupported && closeToTray) {
          await DesktopTrayController.instance.setCloseToTray(true);
        }
        final reconnected =
            await HubSettingsSection.reconnectSavedHub(widget.controller);
        if (reconnected) {
          try {
            await widget.controller.backend.hubSyncNow();
          } catch (_) {
            // Non-fatal if PC is currently unreachable; reconnect stays armed.
          }
          widget.controller.bumpLibraryRevision();
          unawaited(widget.controller.refreshExtensions());
        }
      }
      await _refresh();
      if (mounted) {
        showLumenToast(
          context,
          value
              ? 'PC Hub & sinkron diaktifkan'
              : 'PC Hub & sinkron dinonaktifkan',
        );
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengubah PC Hub: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleCloseToTray(bool value) async {
    await widget.controller.updateSetting('hub_close_to_tray', '$value');
    await DesktopTrayController.instance.setCloseToTray(value);
  }

  Future<void> _toggleAutostart(bool value) async {
    try {
      await widget.controller.backend.setWindowsAutostart(value);
      if (mounted) {
        setState(() => _autostart = value);
        showLumenToast(
          context,
          value
              ? 'Lumen akan berjalan saat Windows mulai'
              : 'Jalankan otomatis saat Windows mulai dimatikan',
        );
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengubah autostart: $e');
    }
  }

  Future<void> _forgetPeer(PeerInfoDto peer) async {
    try {
      await widget.controller.backend.hubForgetPeer(peer.deviceId);
      await _refresh();
      if (mounted) showLumenToast(context, 'Perangkat "${peer.name}" diputus');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal memutus perangkat: $e');
    }
  }

  Future<void> _renamePeer(PeerInfoDto peer) async {
    final newName = await showRenamePeerDialog(context, peer);
    if (newName == null || newName == peer.name || !mounted) return;
    try {
      await widget.controller.backend.hubRenamePeer(peer.deviceId, newName);
      await _refresh();
      if (mounted) showLumenToast(context, 'Nama perangkat diubah ke "$newName"');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengubah nama: $e');
    }
  }

  Future<void> _scanLan() async {
    setState(() => _scanning = true);
    try {
      final found = await widget.controller.backend.hubDiscoverLan();
      if (!mounted) return;
      setState(() => _discovered = found);
      if (found.isEmpty) {
        showLumenToast(context, 'Tidak ada PC Hub ditemukan di jaringan ini');
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal memindai LAN: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pair({DiscoveredHubDto? hub}) async {
    final paired = await pairWithPcAuto(
      context,
      widget.controller,
      prefilledHub: hub,
    );
    if (paired == null || !mounted) return;
    await SecureStore.write(
      widget.controller.backend,
      'hub_device_token',
      paired.deviceToken,
    );
    await widget.controller.updateSetting('hub_enabled', 'true');
    await widget.controller.updateSetting('hub_paired_host', paired.host);
    await widget.controller.updateSetting('hub_paired_port', '${paired.port}');
    await widget.controller
        .updateSetting('hub_paired_cert_sha256', paired.certSha256);
    await widget.controller.updateSetting('hub_paired_pc_name', paired.pcName);
    await _refresh();
    await widget.controller.refreshExtensions();
    if (mounted) {
      showLumenToast(context, 'Terhubung ke ${paired.pcName}');
      if (kEnableDevHubUpdate && Platform.isAndroid) {
        unawaited(
          AppUpdateCoordinator.checkAndPrompt(
            context: context,
            controller: widget.controller,
          ),
        );
      }
    }
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    try {
      final summary = await widget.controller.backend.hubSyncNow();
      widget.controller.bumpLibraryRevision();
      await _refresh();
      if (mounted) {
        final flushNote = summary.flushedDownloads > 0
            ? ' · ${summary.flushedDownloads} unduhan dikirim ke PC'
            : '';
        showLumenToast(
          context,
          'Sinkron selesai: ${summary.pushed} kirim, ${summary.pulledApplied} terima$flushNote',
        );
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal sinkron: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _flushWaiting() async {
    setState(() => _busy = true);
    try {
      final count = await widget.controller.backend.hubFlushWaitingDownloads();
      widget.controller.bumpLibraryRevision();
      await _refresh();
      if (mounted) {
        showLumenToast(
          context,
          count > 0
              ? '$count antrean download dikirim ke PC Hub'
              : 'Tidak ada antrean menunggu PC',
        );
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'PC belum terjangkau: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await widget.controller.backend.hubDisconnect();
    await SecureStore.delete(widget.controller.backend, 'hub_device_token');
    await widget.controller.updateSetting('hub_paired_host', '');
    await _refresh();
    if (mounted) showLumenToast(context, 'Koneksi PC Hub diputuskan');
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final s = widget.controller.settings;
    final ov = _overview;
    final hubEnabled = _isHubEnabled(ov);
    final closeToTray = (s['hub_close_to_tray'] ?? 'false') == 'true';
    final isServer = hubEnabled && ov?.serverRunning == true;
    final hasPaired = hubEnabled &&
        ((ov?.pairedHost ?? '').isNotEmpty || ov?.pairedConnected == true);
    final showDownloadRouting = hubEnabled && (!isServer || hasPaired);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('PC Hub & sinkron',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        AnimatedSize(
          duration: LumenMotion.resolve(context, LumenTokens.motionNormal),
          curve: LumenTokens.motionCurve,
          alignment: Alignment.topCenter,
          child: LumenPanel(
          children: [
            _switchRow(
              context,
              switchKey: const ValueKey('hub_enabled_switch'),
              icon: LumenIconName.wifi,
              title: 'Aktifkan PC Hub & sinkron',
              desc: hubEnabled
                  ? 'Sinkron Library, unduhan ke PC, dan katalog ekstensi lewat Wi-Fi lokal'
                  : 'Nonaktif · aktifkan bila ingin menghubungkan PC dan HP di Wi-Fi lokal',
              value: hubEnabled,
              onChanged: _busy ? null : _toggleHubEnabled,
            ),
            if (hubEnabled) ...[
              if (isServer) ...[
                _row(
                  context,
                  icon: LumenIconName.pc,
                  title: ov?.serverPcName ?? 'PC Hub aktif',
                  desc:
                      'Aktif di ${ov?.serverHost}:${ov?.serverPort} · ${ov?.serverPeerCount ?? 0} perangkat terpasang',
                  control: LumenButton(
                    icon: LumenIconName.qr,
                    label: 'Tampilkan QR',
                    onPressed: () async {
                      await showHubQrDialog(context, widget.controller);
                      await _refresh();
                    },
                  ),
                ),
                for (final peer in _peers)
                  _row(
                    context,
                    icon: LumenIconName.phone,
                    title: peer.name,
                    desc: peer.lastSyncHlc != null
                        ? 'Terakhir sinkron · ${_shortId(peer.deviceId)}'
                        : 'Terpasang · ${_shortId(peer.deviceId)}',
                    control: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: () => _renamePeer(peer),
                          child: const Text('Ubah nama'),
                        ),
                        TextButton(
                          onPressed: () => _forgetPeer(peer),
                          child: Text(
                            'Putuskan',
                            style: TextStyle(color: colors.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (DesktopTrayController.isSupported)
                  _switchRow(
                    context,
                    icon: LumenIconName.cloud,
                    title: 'Tutup ke system tray',
                    desc: 'Jaga PC Hub tetap aktif saat jendela ditutup',
                    value: closeToTray,
                    onChanged: _toggleCloseToTray,
                  ),
                if (Platform.isWindows)
                  _switchRow(
                    context,
                    icon: LumenIconName.refresh,
                    title: 'Jalankan saat Windows mulai',
                    desc: 'Mulai Lumen otomatis saat masuk ke Windows',
                    value: _autostart,
                    onChanged: _toggleAutostart,
                  ),
              ],
              if (hasPaired) ...[
                _row(
                  context,
                  icon: LumenIconName.wifi,
                  title: ov?.pairedPcName ?? 'PC Hub terpasang',
                  desc: ov?.pairedReachable == true
                      ? 'Terjangkau di ${ov?.pairedHost}:${ov?.pairedPort}'
                      : 'Di luar jaringan (${ov?.pairedHost ?? '-'})',
                  control: Wrap(
                    spacing: 8,
                    children: [
                      LumenButton(
                        icon: LumenIconName.refresh,
                        label: _busy ? 'Menyinkron...' : 'Sinkron',
                        onPressed: _busy ? null : _syncNow,
                      ),
                      TextButton(
                        onPressed: _busy ? null : _disconnect,
                        child: Text(
                          'Putuskan',
                          style: TextStyle(color: colors.danger),
                        ),
                      ),
                    ],
                  ),
                ),
                if ((ov?.waitingPcCount ?? 0) > 0)
                  _row(
                    context,
                    icon: LumenIconName.clock,
                    title: '${ov!.waitingPcCount} download menunggu PC',
                    desc: 'Akan terkirim otomatis saat kembali satu Wi-Fi',
                    control: LumenButton(
                      label: 'Kirim sekarang',
                      ghost: true,
                      onPressed: _busy ? null : _flushWaiting,
                    ),
                  ),
                if (kEnableDevHubUpdate && Platform.isAndroid)
                  _row(
                    context,
                    icon: LumenIconName.download,
                    title: 'Pembaruan aplikasi (Dev PC Hub)',
                    desc: 'Periksa APK pengembangan terbaru dari PC Hub lokal',
                    control: LumenButton(
                      key: const ValueKey('hub_dev_check_update_btn'),
                      label: 'Cek dari PC',
                      ghost: true,
                      onPressed: _busy
                          ? null
                          : () => unawaited(
                                AppUpdateCoordinator.checkAndPrompt(
                                  context: context,
                                  controller: widget.controller,
                                  manual: true,
                                ),
                              ),
                    ),
                  ),
              ] else ...[
                _row(
                  context,
                  icon: LumenIconName.wifi,
                  title: 'Hubungkan ke PC Hub',
                  desc: 'Pasangkan via QR atau cari PC di Wi-Fi yang sama',
                  control: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      LumenButton(
                        icon: LumenIconName.search,
                        label: _scanning ? 'Memindai...' : 'Cari di LAN',
                        ghost: true,
                        onPressed: _scanning ? null : _scanLan,
                      ),
                      LumenButton(
                        icon: LumenIconName.qr,
                        label: 'Pasangkan QR',
                        ghost: isServer,
                        onPressed: () => _pair(),
                      ),
                    ],
                  ),
                ),
                for (final d in _discovered)
                  _row(
                    context,
                    icon: LumenIconName.pc,
                    title: d.pcName,
                    desc: '${d.host}:${d.port}',
                    control: LumenButton(
                      label: 'Pilih',
                      ghost: true,
                      onPressed: () => _pair(hub: d),
                    ),
                  ),
              ],
              if (showDownloadRouting) ...[
                _row(
                  context,
                  icon: LumenIconName.download,
                  title: 'Saat satu jaringan dengan PC',
                  desc: 'Download disimpan di mana',
                  control: LumenSegmentedTabs<String>(
                    options: const [
                      LumenSegmentedOption('pc', 'PC'),
                      LumenSegmentedOption('hp', 'HP'),
                      LumenSegmentedOption('ask', 'Tanya'),
                    ],
                    selected: s['dl_where_lan'] ?? 'pc',
                    onSelect: (v) =>
                        widget.controller.updateSetting('dl_where_lan', v),
                  ),
                ),
                _row(
                  context,
                  icon: LumenIconName.cloud,
                  title: 'Saat PC tidak terjangkau',
                  desc: 'Tujuan antrean saat tidak satu Wi-Fi dengan PC',
                  control: LumenSegmentedTabs<String>(
                    options: const [
                      LumenSegmentedOption('queue', 'Antrekan ke PC'),
                      LumenSegmentedOption('hp', 'Langsung di HP'),
                    ],
                    selected: s['dl_where_away'] ?? 'queue',
                    onSelect: (v) =>
                        widget.controller.updateSetting('dl_where_away', v),
                  ),
                ),
              ],
            ],
          ],
        ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required LumenIconName icon,
    required String title,
    required String desc,
    required Widget control,
  }) {
    final colors = LumenColors.of(context);
    return Padding(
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
              LumenIcon(icon, size: 22, color: colors.textMuted),
              const SizedBox(width: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 250),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(desc, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          control,
        ],
      ),
    );
  }

  Widget _switchRow(
    BuildContext context, {
    Key? switchKey,
    required LumenIconName icon,
    required String title,
    required String desc,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final colors = LumenColors.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          LumenIcon(icon, size: 22, color: colors.textMuted),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(desc, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            key: switchKey,
            value: value,
            activeThumbColor: colors.onStrong,
            activeTrackColor: colors.accentInk,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  String _shortId(String id) =>
      id.length > 12 ? '${id.substring(0, 12)}...' : id;
}
