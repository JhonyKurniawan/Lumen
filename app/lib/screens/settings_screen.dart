import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_dropdown.dart';
import '../widgets/lumen_icons.dart';
import 'account_settings_section.dart';
import 'category_settings_section.dart';
import 'data_about_settings_section.dart';
import 'hub_settings_section.dart';
import 'network_settings_section.dart';
import 'schedule_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.settings;
        final width = MediaQuery.sizeOf(context).width;
        final twoCols = width >= LumenTokens.breakpointDesktop;

        final leftSections = [
          _Section(
            title: 'Tampilan',
            children: [
              _SettingRow(
                icon: LumenIconName.palette,
                title: 'Tema',
                desc: 'Terang pastel atau gelap sinematik',
                control: LumenSegmentedTabs<String>(
                  options: const [
                    LumenSegmentedOption('light', 'Terang'),
                    LumenSegmentedOption('dark', 'Gelap'),
                  ],
                  selected: s['theme'] ?? 'light',
                  onSelect: (v) => controller.updateSetting('theme', v),
                ),
              ),
              _SettingRow(
                icon: LumenIconName.grid,
                title: 'Tampilan Library',
                control: LumenSegmentedTabs<String>(
                  options: const [
                    LumenSegmentedOption('grid', 'Grid'),
                    LumenSegmentedOption('list', 'List'),
                  ],
                  selected: s['library_view'] ?? 'grid',
                  onSelect: (v) => controller.updateSetting('library_view', v),
                ),
              ),
            ],
          ),
          CategorySettingsSection(controller: controller),
          _Section(
            title: 'Player',
            children: [
              _SettingSwitchRow(
                icon: LumenIconName.next,
                title: 'Putar episode berikutnya otomatis',
                desc: 'Hitung mundur 5 detik di akhir episode',
                value: (s['player_auto_next'] ?? 'true') == 'true',
                onChanged: (v) =>
                    controller.updateSetting('player_auto_next', '$v'),
              ),
              _SettingSwitchRow(
                icon: LumenIconName.skip,
                title: 'Lewati intro otomatis',
                desc: 'Pakai posisi skip yang kamu lakukan sebelumnya',
                value: (s['player_auto_skip'] ?? 'false') == 'true',
                onChanged: (v) =>
                    controller.updateSetting('player_auto_skip', '$v'),
              ),
              _SettingSwitchRow(
                icon: LumenIconName.fullscreen,
                title: 'Putar layar otomatis',
                desc:
                    'Otomatis sesuaikan potret/lanskap dan ikuti putaran bolak-balik ponsel di layar penuh',
                value: (s['player_auto_rotate'] ?? 'true') == 'true',
                onChanged: (v) =>
                    controller.updateSetting('player_auto_rotate', '$v'),
              ),
              _SettingRow(
                icon: LumenIconName.quality,
                title: 'Resolusi default',
                desc:
                    'Pilih resolusi tertinggi otomatis atau tentukan resolusi pilihan',
                control: _QualityDropdown(
                  value: s['player_default_quality'] ?? 'highest',
                  onChanged: (v) =>
                      controller.updateSetting('player_default_quality', v),
                ),
              ),
              _SettingRow(
                icon: LumenIconName.check,
                title: 'Tandai selesai otomatis (Anime & Film)',
                desc:
                    'Otomatis menandai selesai saat ditonton mencapai batas ini tanpa memotong pemutaran',
                control: _CompleteThresholdDropdown(
                  value: s['player_complete_threshold'] ?? '90',
                  onChanged: (v) =>
                      controller.updateSetting('player_complete_threshold', v),
                ),
              ),
              _SettingRow(
                icon: LumenIconName.speed,
                title: 'Kecepatan default',
                control: _SpeedDropdown(
                  value: s['player_speed'] ?? '1x',
                  onChanged: (v) =>
                      controller.updateSetting('player_speed', v),
                ),
              ),
            ],
          ),
          _Section(
            title: 'Download',
            children: [
              _DownloadFolderRow(controller: controller),
              _SettingSwitchRow(
                icon: LumenIconName.trash,
                title: 'Hapus otomatis setelah ditonton',
                desc: (s['dl_auto_delete'] ?? 'false') == 'true'
                    ? 'File dihapus ${s['dl_auto_delete_days'] ?? '7'} hari setelah selesai ditonton'
                    : 'Mati. File tetap disimpan untuk ditonton ulang',
                value: (s['dl_auto_delete'] ?? 'false') == 'true',
                onChanged: (v) =>
                    controller.updateSetting('dl_auto_delete', '$v'),
              ),
              if ((s['dl_auto_delete'] ?? 'false') == 'true')
                _SettingRow(
                  title: 'Hapus setelah',
                  control: _DaysDropdown(
                    value: s['dl_auto_delete_days'] ?? '7',
                    onChanged: (v) =>
                        controller.updateSetting('dl_auto_delete_days', v),
                  ),
                ),
            ],
          ),
          NetworkSettingsSection(controller: controller),
        ];

        final rightSections = [
          HubSettingsSection(controller: controller),
          AccountSettingsSection(controller: controller),
          _Section(
            title: 'Notifikasi',
            children: [
              _SettingSwitchRow(
                icon: LumenIconName.bell,
                title: 'Episode baru',
                desc: 'Hanya muncul setelah episode benar-benar terdeteksi',
                value: (s['notif_new_episode'] ?? 'true') == 'true',
                onChanged: (v) async {
                  if (v) await AndroidPlatform.requestNotificationPermission();
                  await controller.updateSetting('notif_new_episode', '$v');
                  await AndroidPlatform.setScheduleJob(
                    enabled: v || (s['notif_late'] ?? 'false') == 'true',
                  );
                },
              ),
              _SettingSwitchRow(
                icon: LumenIconName.clock,
                title: 'Rilis terlambat',
                desc: 'Opsional · beri tahu jika lewat +12 jam dari perkiraan',
                value: (s['notif_late'] ?? 'false') == 'true',
                onChanged: (v) async {
                  if (v) await AndroidPlatform.requestNotificationPermission();
                  await controller.updateSetting('notif_late', '$v');
                  await AndroidPlatform.setScheduleJob(
                    enabled:
                        v || (s['notif_new_episode'] ?? 'true') == 'true',
                  );
                },
              ),
              _SettingRow(
                icon: LumenIconName.refresh,
                title: 'Periksa rilis Library',
                desc: controller.isHubEnabled
                    ? 'Memakai hasil PC Hub lebih dulu jika satu Wi-Fi'
                    : 'Periksa episode baru dari ekstensi yang terpasang',
                control: LumenButton(
                  label: 'Cek sekarang',
                  ghost: true,
                  onPressed: () async {
                    try {
                      await AndroidPlatform.requestNotificationPermission();
                      final alerts = await controller.backend.pollScheduleNow(
                        DateTime.now().timeZoneOffset.inMinutes,
                        forceAll: true,
                      );
                      if (!context.mounted) return;
                      if (alerts.isEmpty) {
                        showLumenToast(
                          context,
                          'Belum ada episode baru yang terdeteksi',
                        );
                      } else {
                        await deliverScheduleNotifications(
                          alerts,
                          context: context,
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showLumenToast(context, 'Gagal memeriksa: $e');
                      }
                    }
                  },
                ),
              ),
            ],
          ),
          DataAboutSettingsSection(controller: controller),
        ];

        return SingleChildScrollView(
          padding: LumenTokens.pagePadding(width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Setting',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: 18),
              if (twoCols)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          for (final sec in leftSections) ...[
                            sec,
                            const SizedBox(height: 20),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 22),
                    Expanded(
                      child: Column(
                        children: [
                          for (final sec in rightSections) ...[
                            sec,
                            const SizedBox(height: 20),
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    for (final sec in [...leftSections, ...rightSections]) ...[
                      sec,
                      const SizedBox(height: 20),
                    ],
                  ],
                ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  controller.backend.coreVersion(),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        LumenPanel(children: children),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    this.icon,
    required this.title,
    this.desc,
    required this.control,
  });

  final LumenIconName? icon;
  final String title;
  final String? desc;
  final Widget control;

  @override
  Widget build(BuildContext context) {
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
              if (icon != null) ...[
                LumenIcon(icon!, size: 22, color: colors.textMuted),
                const SizedBox(width: 14),
              ],
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (desc != null && desc!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(desc!, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          control,
        ],
      ),
    );
  }
}

class _SettingSwitchRow extends StatelessWidget {
  const _SettingSwitchRow({
    required this.icon,
    required this.title,
    required this.desc,
    required this.value,
    required this.onChanged,
  });

  final LumenIconName icon;
  final String title;
  final String desc;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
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
            value: value,
            activeThumbColor: colors.onStrong,
            activeTrackColor: colors.accentInk,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _DownloadFolderRow extends StatefulWidget {
  const _DownloadFolderRow({required this.controller});

  final AppController controller;

  @override
  State<_DownloadFolderRow> createState() => _DownloadFolderRowState();
}

class _DownloadFolderRowState extends State<_DownloadFolderRow> {
  String _downloadDir = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDir());
  }

  Future<void> _loadDir() async {
    try {
      final dl = await widget.controller.backend.getEffectiveDownloadDir();
      if (mounted) setState(() => _downloadDir = dl);
    } catch (_) {
      // Leave blank on unit test stubs without filesystem paths.
    }
  }

  Future<void> _editDownloadDir() async {
    final result = await promptPathDialog(
      context,
      title: 'Folder download',
      desc:
          'Tentukan lokasi penyimpanan file video yang diunduh. File yang sudah diunduh akan otomatis dipindahkan ke lokasi baru. Kosongkan untuk memakai folder bawaan.',
      label: 'Path folder',
      initialValue: widget.controller.settings['dl_dir'] ?? _downloadDir,
      confirmLabel: 'Simpan',
      allowEmptyReset: true,
    );
    if (result == null || !mounted) return;
    final trimmed = result.trim();
    setState(() => _busy = true);
    try {
      final summary = await widget.controller.changeDownloadDir(trimmed);
      await _loadDir();
      if (!mounted) return;
      final parts = <String>[
        trimmed.isEmpty
            ? 'Folder download dikembalikan ke bawaan'
            : 'Folder download diperbarui',
        if (summary.movedCount > 0) '${summary.movedCount} unduhan dipindahkan',
        if (summary.skippedActive > 0)
          '${summary.skippedActive} sedang diunduh',
        if (summary.failedCount > 0)
          '${summary.failedCount} gagal dipindahkan',
      ];
      showLumenToast(context, parts.join(' · '));
    } catch (e) {
      if (mounted) {
        showLumenToast(context, 'Gagal mengubah folder download: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effective =
        (widget.controller.settings['dl_dir'] ?? '').trim().isNotEmpty
            ? widget.controller.settings['dl_dir']!.trim()
            : _downloadDir;
    return _SettingRow(
      icon: LumenIconName.download,
      title: 'Folder download',
      desc: effective.isEmpty ? 'Folder bawaan perangkat' : effective,
      control: LumenButton(
        key: const ValueKey('setting_download_folder_btn'),
        label: 'Ubah',
        ghost: true,
        onPressed: _busy ? null : _editDownloadDir,
      ),
    );
  }
}

class _QualityDropdown extends StatelessWidget {
  const _QualityDropdown({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = <LumenDropdownOption<String>>[
      LumenDropdownOption('highest', 'Tertinggi'),
      LumenDropdownOption('1080p', '1080p'),
      LumenDropdownOption('720p', '720p'),
      LumenDropdownOption('480p', '480p'),
      LumenDropdownOption('360p', '360p'),
    ];
    final validValues = options.map((e) => e.value).toSet();
    final current = validValues.contains(value) ? value : 'highest';
    return LumenDropdown<String>(
      key: const ValueKey('player_default_quality_dropdown'),
      value: current,
      options: options,
      minWidth: 116,
      onChanged: onChanged,
    );
  }
}

class _SpeedDropdown extends StatelessWidget {
  const _SpeedDropdown({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const speeds = ['0.75x', '1x', '1.25x', '1.5x', '2x'];
    final current = speeds.contains(value) ? value : '1x';
    return LumenDropdown<String>(
      value: current,
      options: [
        for (final sp in speeds) LumenDropdownOption(sp, sp),
      ],
      minWidth: 96,
      onChanged: onChanged,
    );
  }
}

class _DaysDropdown extends StatelessWidget {
  const _DaysDropdown({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const days = ['1', '3', '7', '14', '30'];
    final current = days.contains(value) ? value : '7';
    return LumenDropdown<String>(
      value: current,
      options: [
        for (final d in days) LumenDropdownOption(d, '$d hari'),
      ],
      minWidth: 108,
      onChanged: onChanged,
    );
  }
}

class _CompleteThresholdDropdown extends StatelessWidget {
  const _CompleteThresholdDropdown({
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = ['50', '60', '70', '75', '80', '85', '90', '95'];
    final current = options.contains(value) ? value : '90';
    return LumenDropdown<String>(
      key: const ValueKey('player_complete_threshold_dropdown'),
      value: current,
      options: [
        for (final pct in options) LumenDropdownOption(pct, '$pct%'),
      ],
      minWidth: 96,
      onChanged: onChanged,
    );
  }
}
