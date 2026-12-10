import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/public_update_dialog.dart';

class DataAboutSettingsSection extends StatefulWidget {
  const DataAboutSettingsSection({super.key, required this.controller});

  final AppController controller;

  @override
  State<DataAboutSettingsSection> createState() =>
      _DataAboutSettingsSectionState();
}

class _DataAboutSettingsSectionState extends State<DataAboutSettingsSection> {
  String _defaultBackupPath = '';
  bool _busy = false;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPaths());
  }

  Future<void> _loadPaths() async {
    try {
      final bp = await widget.controller.backend.getDefaultBackupPath();
      if (!mounted) return;
      setState(() => _defaultBackupPath = bp);
    } catch (_) {
      // Leave blank on unit test stubs without filesystem paths.
    }
  }

  String _effectiveBackupDir() {
    final custom = (widget.controller.settings['backup_dir'] ?? '').trim();
    if (custom.isNotEmpty) return custom;
    if (_defaultBackupPath.isEmpty) return '';
    final sepIdx = _defaultBackupPath.lastIndexOf(RegExp(r'[/\\]'));
    return sepIdx > 0 ? _defaultBackupPath.substring(0, sepIdx) : '';
  }

  Future<void> _editBackupDir() async {
    final result = await promptPathDialog(
      context,
      title: 'Folder backup',
      desc:
          'Tentukan folder default untuk menyimpan dan membaca file cadangan (.json). Kosongkan untuk memakai folder bawaan.',
      label: 'Path folder backup',
      initialValue:
          widget.controller.settings['backup_dir'] ?? _effectiveBackupDir(),
      confirmLabel: 'Simpan',
      allowEmptyReset: true,
    );
    if (result == null || !mounted) return;
    final trimmed = result.trim();
    setState(() => _busy = true);
    try {
      await widget.controller.updateSetting('backup_dir', trimmed);
      await _loadPaths();
      if (!mounted) return;
      showLumenToast(
        context,
        trimmed.isEmpty
            ? 'Folder backup dikembalikan ke bawaan'
            : 'Folder backup diperbarui',
      );
    } catch (e) {
      if (mounted) {
        showLumenToast(context, 'Gagal mengubah folder backup: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    final path = await promptPathDialog(
      context,
      title: 'Cadangkan data ke file',
      desc: 'Menyimpan Library, kategori, progress, skip mark, riwayat lokal, repo, dan setting (tanpa cookie, token, atau password).',
      label: 'Lokasi file backup (.json)',
      initialValue: _defaultBackupPath,
      confirmLabel: 'Cadangkan',
    );
    if (path == null || path.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final saved =
          await widget.controller.backend.exportBackupToFile(path.trim());
      if (mounted) showLumenToast(context, 'Backup tersimpan di $saved');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mencadangkan: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    final path = await promptPathDialog(
      context,
      title: 'Pulihkan data dari file',
      desc: 'Menggabungkan Library, kategori, progress, skip mark, dan setting dari file backup JSON.',
      label: 'Lokasi file backup (.json)',
      initialValue: _defaultBackupPath,
      confirmLabel: 'Pulihkan',
    );
    if (path == null || path.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final s =
          await widget.controller.backend.importBackupFromFile(path.trim());
      await widget.controller.bootstrap();
      widget.controller.bumpLibraryRevision();
      await _loadPaths();
      if (mounted) {
        showLumenToast(
          context,
          'Dipulihkan: ${s.libraryEntries} judul, ${s.categories} kategori, ${s.progressItems} progress',
        );
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal memulihkan: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showAboutDialog() {
    final colors = LumenColors.of(context);
    final coreVer = widget.controller.backend.coreVersion();
    final schemaVer = widget.controller.backend.dbSchemaVersion();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LumenLogo(size: 56),
              const SizedBox(height: 12),
              Text('Lumen', style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Versi $kAppVersion · $coreVer · Skema DB v$schemaVer',
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                'Media client desktop (Windows) dan Android dengan core Rust, UI Flutter, dan ekstensi scraping WASM terisolasi (wasmi). Dirilis tanpa ekstensi bawaan dan tanpa server cloud.',
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              showLicensePage(
                context: context,
                applicationName: 'Lumen',
                applicationVersion: kAppVersion,
              );
            },
            child: const Text('Lisensi'),
          ),
          LumenButton(
            label: 'Tutup',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _checkPublicUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      await PublicUpdateCoordinator.checkAndPrompt(
        context: context,
        manual: true,
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final backupDir = _effectiveBackupDir();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Data & backup', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        LumenPanel(
          children: [
            _row(
              context,
              icon: LumenIconName.repo,
              title: 'Folder backup',
              desc: backupDir.isEmpty ? 'Folder bawaan perangkat' : backupDir,
              control: LumenButton(
                key: const ValueKey('setting_backup_folder_btn'),
                label: 'Ubah',
                ghost: true,
                onPressed: _busy ? null : _editBackupDir,
              ),
            ),
            _row(
              context,
              icon: LumenIconName.cloud,
              title: 'Backup & restore',
              desc: 'Ekspor atau pulihkan Library, kategori, dan progress ke file JSON',
              control: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  LumenButton(
                    label: 'Cadangkan',
                    ghost: true,
                    onPressed: _busy ? null : _exportBackup,
                  ),
                  LumenButton(
                    label: 'Pulihkan',
                    ghost: true,
                    onPressed: _busy ? null : _importBackup,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Tentang', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        LumenPanel(
          children: [
            _row(
              context,
              icon: LumenIconName.download,
              title: 'Pembaruan aplikasi',
              desc: 'Periksa versi terbaru Lumen untuk perangkat ini',
              control: LumenButton(
                key: const ValueKey('about_check_update_btn'),
                label: _checkingUpdate ? 'Memeriksa...' : 'Cek pembaruan',
                ghost: true,
                onPressed: _checkingUpdate ? null : _checkPublicUpdate,
              ),
            ),
            _row(
              context,
              icon: LumenIconName.info,
              title: 'Tentang Lumen',
              desc:
                  'v$kAppVersion · ${widget.controller.backend.coreVersion()} · Skema v${widget.controller.backend.dbSchemaVersion()}',
              control: TextButton(
                onPressed: _showAboutDialog,
                child: Text('Detail', style: TextStyle(color: colors.accentInk)),
              ),
            ),
          ],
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
                    Text(
                      desc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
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
}

Future<String?> promptPathDialog(
  BuildContext context, {
  required String title,
  required String desc,
  required String label,
  required String initialValue,
  required String confirmLabel,
  bool allowEmptyReset = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PathInputDialog(
      title: title,
      desc: desc,
      label: label,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
      allowEmptyReset: allowEmptyReset,
    ),
  );
}

class _PathInputDialog extends StatefulWidget {
  const _PathInputDialog({
    required this.title,
    required this.desc,
    required this.label,
    required this.initialValue,
    required this.confirmLabel,
    required this.allowEmptyReset,
  });

  final String title;
  final String desc;
  final String label;
  final String initialValue;
  final String confirmLabel;
  final bool allowEmptyReset;

  @override
  State<_PathInputDialog> createState() => _PathInputDialogState();
}

class _PathInputDialogState extends State<_PathInputDialog> {
  late final _ctrl = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.desc, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _ctrl,
                decoration: InputDecoration(labelText: widget.label),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.allowEmptyReset)
          TextButton(
            onPressed: () => Navigator.of(context).pop(''),
            child: const Text('Bawaan'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: widget.confirmLabel,
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
        ),
      ],
    );
  }
}
