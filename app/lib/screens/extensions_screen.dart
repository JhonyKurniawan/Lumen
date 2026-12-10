import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../platform/secure_store.dart';
import '../state/app_controller.dart';
import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import 'hub_pairing_dialogs.dart';

enum _ExtTab { installed, available }

class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  final _repoController = TextEditingController();
  final _installedScrollCtrl = ScrollController();
  final _availableScrollCtrl = ScrollController();
  _ExtTab _tab = _ExtTab.installed;
  bool _loading = false;
  bool _checkingAvailable = false;
  bool _busy = false;
  String? _installingId;
  String? _error;
  List<RepoDto> _repos = const [];
  List<AvailableExtensionDto> _available = const [];
  late List<InstalledExtensionDto> _installed =
      List.of(widget.controller.installedExtensions);
  HubOverviewDto? _hubOverview;
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    _loading = _installed.isEmpty;
    unawaited(_load());
  }

  @override
  void dispose() {
    _repoController.dispose();
    _installedScrollCtrl.dispose();
    _availableScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final gen = ++_loadGen;
    final showSpinner = !silent && _installed.isEmpty && _available.isEmpty;
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (_error != null) {
      setState(() => _error = null);
    }

    // Phase 1: load local SQLite extensions, repos, and hub state immediately
    // so the Terpasang tab never blocks waiting on remote repo/PC Hub checks.
    try {
      final repos = await widget.controller.backend.listRepos();
      final installed = await widget.controller.backend.listInstalledExtensions();
      HubOverviewDto? hubOverview;
      try {
        hubOverview = await widget.controller.backend.hubOverview();
      } catch (_) {
        // Non-fatal if hub status is unavailable.
      }
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _repos = repos;
        _installed = installed;
        _hubOverview = hubOverview;
        _loading = false;
        _checkingAvailable = true;
      });
      unawaited(widget.controller.refreshExtensions());
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      if (_installed.isEmpty && _available.isEmpty) {
        setState(() {
          _error = e.toString();
          _loading = false;
          _checkingAvailable = false;
        });
      } else {
        setState(() {
          _loading = false;
          _checkingAvailable = false;
        });
        showLumenToast(context, 'Gagal memuat ulang ekstensi: $e');
      }
      return;
    }

    // Phase 2: check remote repos / PC Hub catalog in the background.
    try {
      final available = await widget.controller.backend.listAvailableExtensions();
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _available = available;
        _checkingAvailable = false;
      });
    } catch (_) {
      if (!mounted || gen != _loadGen) return;
      setState(() => _checkingAvailable = false);
    }
  }

  Future<void> _pairWithHub() async {
    final paired = await pairWithPcAuto(context, widget.controller);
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
    if (!mounted) return;
    showLumenToast(context, 'Terhubung ke ${paired.pcName}');
    await _load(silent: true);
    if (kEnableDevHubUpdate && mounted && Platform.isAndroid) {
      unawaited(
        AppUpdateCoordinator.checkAndPrompt(
          context: context,
          controller: widget.controller,
        ),
      );
    }
  }

  Future<void> _addRepo() async {
    final url = _repoController.text.trim();
    if (url.isEmpty) return;
    setState(() => _busy = true);
    try {
      final added = await widget.controller.backend.addRepo(url);
      _repoController.clear();
      if (!mounted) return;
      showLumenToast(context, 'Repo "${added.name}" ditambahkan');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      showLumenToast(context, 'Gagal menambah repo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installOrUpdate(String extId) async {
    setState(() {
      _busy = true;
      _installingId = extId;
    });
    try {
      final installed = await widget.controller.backend.installExtension(extId);
      if (!mounted) return;
      showLumenToast(
        context,
        '${installed.name} v${installed.version} terpasang',
      );
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      showLumenToast(context, 'Gagal memasang ekstensi: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _installingId = null;
        });
      }
    }
  }

  Future<bool> _toggleEnabled(InstalledExtensionDto ext, bool enabled) async {
    try {
      await widget.controller.backend.setExtensionEnabled(ext.id, enabled);
      await _load(silent: true);
      return true;
    } catch (e) {
      if (mounted) {
        showLumenToast(context, 'Gagal mengubah status: $e');
      }
      return false;
    }
  }

  Future<void> _uninstall(InstalledExtensionDto ext) async {
    try {
      await widget.controller.backend.uninstallExtension(ext.id);
      if (!mounted) return;
      showLumenToast(context, '${ext.name} dihapus');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      showLumenToast(context, 'Gagal menghapus ekstensi: $e');
    }
  }

  Future<void> _openSettings(InstalledExtensionDto ext) async {
    final baseCtrl = TextEditingController(
      text: ext.settings['base_url'] ?? '',
    );
    var enabled = ext.enabled;
    var toggling = false;
    await showLumenSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = LumenColors.of(ctx);
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pengaturan ${ext.name}',
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                    border: Border.all(color: colors.line),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aktifkan ekstensi',
                              style: Theme.of(ctx).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              enabled
                                  ? 'Tampil di Browse dan pencarian'
                                  : 'Disembunyikan dari Browse dan pencarian',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Switch(
                        key: const ValueKey('ext_settings_enabled_switch'),
                        value: enabled,
                        activeThumbColor: colors.onStrong,
                        activeTrackColor: colors.accentInk,
                        onChanged: toggling
                            ? null
                            : (v) async {
                                setModalState(() {
                                  enabled = v;
                                  toggling = true;
                                });
                                final ok = await _toggleEnabled(ext, v);
                                if (ctx.mounted) {
                                  setModalState(() {
                                    if (!ok) enabled = !v;
                                    toggling = false;
                                  });
                                }
                              },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Ubah base URL apabila domain situs berpindah.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: baseCtrl,
                  decoration: InputDecoration(
                    labelText: 'Alamat situs (base URL)',
                    hintText: 'https://otakudesu.blog',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: LumenButton(
                        label: 'Batal',
                        ghost: true,
                        expand: true,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LumenButton(
                        label: 'Simpan',
                        expand: true,
                        onPressed: () async {
                          final val = baseCtrl.text.trim();
                          Navigator.of(ctx).pop();
                          if (val.isNotEmpty) {
                            await widget.controller.backend
                                .setExtensionSetting(ext.id, 'base_url', val);
                            if (mounted) {
                              showLumenToast(context, 'Pengaturan disimpan');
                              await _load(silent: true);
                            }
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LumenButton(
                  label: 'Hapus ekstensi',
                  icon: LumenIconName.trash,
                  ghost: true,
                  danger: true,
                  expand: true,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _uninstall(ext);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    baseCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final installedById = {for (final e in _installed) e.id: e};
    final availableById = {for (final e in _available) e.id: e};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: LumenTokens.headerPadding(width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ekstensi',
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                  ),
                  LumenIconButton(
                    icon: LumenIconName.refresh,
                    tooltip: 'Muat ulang',
                    onPressed: () => _load(silent: true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              LumenSegmentedTabs<_ExtTab>(
                options: const [
                  LumenSegmentedOption(_ExtTab.installed, 'Terpasang'),
                  LumenSegmentedOption(_ExtTab.available, 'Tersedia'),
                ],
                selected: _tab,
                onSelect: (t) => setState(() => _tab = t),
              ),
              if (_checkingAvailable) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accentInk,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Memeriksa pembaruan ekstensi...',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.textMuted,
                          ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            child: Material(
              type: MaterialType.transparency,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Padding(
                          padding: LumenTokens.contentPadding(width),
                          child:
                              LumenErrorView(message: _error!, onRetry: _load),
                        )
                      : _tab == _ExtTab.installed
                          ? SingleChildScrollView(
                              key: const PageStorageKey('ext_installed_scroll'),
                              controller: _installedScrollCtrl,
                              padding: LumenTokens.contentPadding(width),
                              child: _buildInstalledList(
                                context,
                                colors,
                                availableById,
                              ),
                            )
                          : SingleChildScrollView(
                              key: const PageStorageKey('ext_available_scroll'),
                              controller: _availableScrollCtrl,
                              padding: LumenTokens.contentPadding(width),
                              child: _buildAvailableList(
                                context,
                                colors,
                                installedById,
                              ),
                            ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInstalledList(
    BuildContext context,
    LumenColors colors,
    Map<String, AvailableExtensionDto> availableById,
  ) {
    if (_installed.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Column(
            children: [
              Text(
                'Belum ada ekstensi terpasang.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.textMuted,
                    ),
              ),
              const SizedBox(height: 12),
              LumenButton(
                label: 'Lihat yang tersedia',
                onPressed: () => setState(() => _tab = _ExtTab.available),
              ),
            ],
          ),
        ),
      );
    }

    return LumenPanel(
      children: [
        for (final ext in _installed)
          Builder(
            builder: (context) {
              final avail = availableById[ext.id];
              final hasUpdate = avail != null && _needsUpdate(ext, avail);
              final versionText = hasUpdate && avail.version != ext.version
                  ? 'v${ext.version} → v${avail.version}'
                  : 'v${ext.version}';
              final statusSuffix = ext.enabled ? '' : ' · Nonaktif';
              final subtitle =
                  '${ext.kinds.map(AppController.kindLabel).join(', ')} · $versionText$statusSuffix';
              final fadeDur = LumenMotion.resolve(
                context,
                LumenTokens.motionFast,
              );
              final updateButton = LumenButton(
                label: _installingId == ext.id
                    ? 'Memperbarui...'
                    : 'Perbarui',
                icon: LumenIconName.download,
                ghost: true,
                onPressed: _busy ? null : () => _installOrUpdate(ext.id),
              );
              return Padding(
                padding: const EdgeInsets.all(14),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stackUpdateBelow =
                        hasUpdate && constraints.maxWidth < 460;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AnimatedOpacity(
                              opacity: ext.enabled ? 1.0 : 0.55,
                              duration: fadeDur,
                              child: LumenSourceMark(
                                id: ext.id,
                                name: ext.name,
                                iconUrl: ext.iconUrl,
                                cacheLoader:
                                    widget.controller.backend.cacheCoverImage,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: AnimatedOpacity(
                                opacity: ext.enabled ? 1.0 : 0.55,
                                duration: fadeDur,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            ext.name,
                                            key: ValueKey('ext_title_${ext.id}'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                        ),
                                        if (ext.health == 'degraded') ...[
                                          const SizedBox(width: 8),
                                          _HealthPill(
                                            label: 'Bermasalah',
                                            color: colors.danger,
                                          ),
                                        ],
                                        if (ext.health ==
                                            'needs_app_update') ...[
                                          const SizedBox(width: 8),
                                          _HealthPill(
                                            label: 'Perlu update aplikasi',
                                            color: colors.danger,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitle,
                                      key: ValueKey('ext_subtitle_${ext.id}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (hasUpdate && !stackUpdateBelow) ...[
                              const SizedBox(width: 10),
                              updateButton,
                            ],
                            const SizedBox(width: 6),
                            LumenIconButton(
                              key: ValueKey('ext_settings_btn_${ext.id}'),
                              icon: LumenIconName.settings,
                              tooltip: 'Pengaturan ekstensi',
                              onPressed: () => _openSettings(ext),
                            ),
                          ],
                        ),
                        if (stackUpdateBelow) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(left: 58),
                            child: updateButton,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              );
            },
          ),
      ],
    );
  }

  bool _needsUpdate(
    InstalledExtensionDto installed,
    AvailableExtensionDto available,
  ) {
    if (installed.version != available.version) return true;
    final installedSha = installed.sha256;
    if (installedSha != null &&
        installedSha.isNotEmpty &&
        available.sha256.isNotEmpty &&
        installedSha != available.sha256) {
      return true;
    }
    return false;
  }

  String? _hubCatalogPcName() {
    final named = _hubOverview?.pairedPcName?.trim();
    if (named != null && named.isNotEmpty) return named;
    for (final e in _available) {
      if (e.repoUrl.startsWith('hub://')) {
        final raw = e.repoUrl.substring('hub://'.length).trim();
        if (raw.isNotEmpty) return raw;
      }
    }
    return null;
  }

  Widget _buildManualRepoSection(
    BuildContext context,
    LumenColors colors, {
    required String heading,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(heading, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              LumenIcon(LumenIconName.repo, size: 20, color: colors.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _repoController,
                  onSubmitted: (_) => _addRepo(),
                  decoration: const InputDecoration(
                    hintText: 'URL index.json repo ekstensi',
                    border: InputBorder.none,
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _addRepo,
                child: Text(
                  'Tambah',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.accentInk,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
        ),
        if (_repos.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final r in _repos)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                  ),
                  child: Text(
                    r.name,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAvailableCatalogPanel(
    BuildContext context,
    LumenColors colors,
    Map<String, InstalledExtensionDto> installedById, {
    required bool hubConnected,
  }) {
    if (_available.isEmpty) {
      return LumenNoteBanner(
        text: hubConnected
            ? 'Belum ada ekstensi di katalog PC Hub. Pastikan repo lokal di PC sudah tersedia lalu tekan Muat ulang.'
            : 'Tambahkan URL repo index.json terlebih dahulu untuk melihat daftar ekstensi yang tersedia.',
      );
    }
    return LumenPanel(
      children: [
        for (final entry in _available)
          Builder(
            builder: (context) {
              final installed = installedById[entry.id];
              final hasUpdate =
                  installed != null && _needsUpdate(installed, entry);
              final versionLabel =
                  installed != null && installed.version != entry.version
                      ? 'v${installed.version} → v${entry.version}'
                      : 'v${entry.version}';
              final actionWidget = installed == null
                  ? LumenButton(
                      label: _installingId == entry.id
                          ? 'Memasang...'
                          : 'Pasang',
                      icon: LumenIconName.download,
                      onPressed:
                          _busy ? null : () => _installOrUpdate(entry.id),
                    )
                  : hasUpdate
                      ? LumenButton(
                          label: _installingId == entry.id
                              ? 'Memperbarui...'
                              : 'Perbarui',
                          icon: LumenIconName.download,
                          ghost: true,
                          onPressed:
                              _busy ? null : () => _installOrUpdate(entry.id),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.success.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(
                              LumenTokens.radiusPill,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LumenIcon(
                                LumenIconName.check,
                                size: 16,
                                color: colors.success,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Terpasang',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: colors.success,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        );
              return Padding(
                padding: const EdgeInsets.all(14),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stackActionBelow = constraints.maxWidth < 380;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            LumenSourceMark(
                              id: entry.id,
                              name: entry.name,
                              iconUrl: entry.iconUrl ?? installed?.iconUrl,
                              cacheLoader:
                                  widget.controller.backend.cacheCoverImage,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${entry.kinds.map(AppController.kindLabel).join(', ')} · $versionLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (!stackActionBelow) ...[
                              const SizedBox(width: 10),
                              actionWidget,
                            ],
                          ],
                        ),
                        if (stackActionBelow) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(left: 58),
                            child: actionWidget,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildAvailableList(
    BuildContext context,
    LumenColors colors,
    Map<String, InstalledExtensionDto> installedById,
  ) {
    final explicitOff = widget.controller.settings['hub_enabled'] == 'false';
    final hubConnected = !explicitOff &&
        (_hubOverview?.pairedConnected == true ||
            _available.any((e) => e.repoUrl.startsWith('hub://')));
    final hubPcName = _hubCatalogPcName() ?? 'PC Hub';

    if (hubConnected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LumenPanel(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    LumenIcon(
                      LumenIconName.pc,
                      size: 22,
                      color: colors.accentInk,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Katalog otomatis · $hubPcName',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Ekstensi baru di PC langsung muncul di sini tanpa URL repo. Tekan Pasang untuk memasang.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildAvailableCatalogPanel(
            context,
            colors,
            installedById,
            hubConnected: true,
          ),
          const SizedBox(height: 24),
          _buildManualRepoSection(
            context,
            colors,
            heading: 'Repo eksternal (opsional)',
          ),
        ],
      );
    }

    final showHubPrompt = widget.controller.isHubEnabled &&
        Platform.isAndroid &&
        _hubOverview?.serverRunning != true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHubPrompt) ...[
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
                          LumenIconName.wifi,
                          size: 22,
                          color: colors.accentInk,
                        ),
                        const SizedBox(width: 14),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ambil ekstensi dari PC Hub',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Pasangkan sekali di Wi-Fi lokal agar semua ekstensi dari PC tampil otomatis tanpa URL repo.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    LumenButton(
                      icon: LumenIconName.qr,
                      label: 'Pasangkan PC',
                      onPressed: _busy ? null : _pairWithHub,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        _buildManualRepoSection(context, colors, heading: 'Repo ekstensi'),
        const SizedBox(height: 20),
        _buildAvailableCatalogPanel(
          context,
          colors,
          installedById,
          hubConnected: false,
        ),
      ],
    );
  }
}

class _HealthPill extends StatelessWidget {
  const _HealthPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
      ),
    );
  }
}
