import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/media_cards.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({
    super.key,
    required this.controller,
    required this.onBack,
  });

  final AppController controller;
  final VoidCallback onBack;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late ContentKind _kind = widget.controller.activeKind;
  bool _loading = true;
  bool _pollInFlight = false;
  int _pollTick = 0;
  int _lastDoneCount = 0;
  String? _error;
  List<DownloadItemDto> _items = const [];
  final Set<int> _busyIds = {};
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        _pollTick++;
        if (_pollInFlight) return;
        if (_hasActiveJobs || (_isPairedHub && _pollTick % 2 == 0)) {
          unawaited(_load(silent: true));
        }
      },
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  bool get _isPairedHub =>
      widget.controller.isHubEnabled &&
      (widget.controller.settings['hub_paired_host'] ?? '').trim().isNotEmpty;

  bool get _hasActiveJobs => _items.any(
        (i) => i.state == 'queued' || i.state == 'downloading',
      );

  Future<void> _load({bool silent = false}) async {
    if (silent && _pollInFlight) return;
    _pollInFlight = true;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final kindKey = AppController.kindKey(_kind);
      final list = await widget.controller.backend.listDownloads(kind: kindKey);
      List<DownloadItemDto> remote = const [];
      if (_isPairedHub) {
        try {
          final allRemote =
              await widget.controller.backend.hubListRemoteDownloads();
          remote = allRemote.where((d) => d.media.kind == kindKey).toList();
        } catch (_) {
          // PC Hub unreachable right now; keep local & waiting_pc list.
        }
      }
      if (!mounted) return;
      final merged = [...list];
      for (final r in remote) {
        final dup = merged.any(
          (l) =>
              l.media.sourceId == r.media.sourceId &&
              l.media.id == r.media.id &&
              l.episodeId == r.episodeId &&
              l.location == r.location,
        );
        if (!dup) merged.add(r);
      }
      final doneCount = merged.where((d) => d.state == 'done').length;
      final newlyCompleted = silent && doneCount > _lastDoneCount;
      _lastDoneCount = doneCount;
      setState(() {
        _items = merged;
        _loading = false;
        _error = null;
      });
      if (newlyCompleted) {
        widget.controller.bumpLibraryRevision();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    } finally {
      _pollInFlight = false;
    }
  }

  Future<void> _togglePause(DownloadItemDto item) async {
    if (_busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    try {
      if (item.state == 'paused' || item.state == 'failed') {
        await widget.controller.backend.resumeDownload(item.id);
      } else {
        await widget.controller.backend.pauseDownload(item.id);
      }
      widget.controller.bumpLibraryRevision();
      await _load(silent: true);
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengubah status: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  Future<void> _cancel(DownloadItemDto item) async {
    if (_busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    try {
      await widget.controller.backend.cancelDownload(item.id);
      widget.controller.bumpLibraryRevision();
      await _load(silent: true);
      if (mounted) showLumenToast(context, 'Unduhan dihapus');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal membatalkan: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final contentPad = LumenTokens.contentPadding(width);
    final kinds = widget.controller.visibleKinds;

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
                  LumenIconButton(
                    icon: LumenIconName.back,
                    tooltip: 'Kembali',
                    onPressed: widget.onBack,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Antrean download',
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                  ),
                  if (_items.any((i) => i.state == 'waiting_pc'))
                    LumenButton(
                      icon: LumenIconName.pc,
                      label: 'Kirim ke PC',
                      onPressed: () async {
                        try {
                          final n = await widget.controller.backend
                              .hubFlushWaitingDownloads();
                          await _load(silent: true);
                          if (context.mounted) {
                            showLumenToast(
                              context,
                              n > 0
                                  ? '$n unduhan dikirim ke PC Hub'
                                  : 'Tidak ada antrean terkirim',
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            showLumenToast(context, 'PC belum terjangkau: $e');
                          }
                        }
                      },
                    ),
                  LumenIconButton(
                    icon: LumenIconName.refresh,
                    tooltip: 'Muat ulang',
                    onPressed: () => _load(silent: true),
                  ),
                ],
              ),
              if (kinds.length > 1) ...[
                const SizedBox(height: 12),
                LumenSegmentedTabs<ContentKind>(
                  options: [
                    for (final k in kinds) LumenSegmentedOption(k, k.label),
                  ],
                  selected: _kind,
                  onSelect: (k) {
                    setState(() => _kind = k);
                    _load();
                  },
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Yang sudah selesai bisa diputar langsung dari Library ${_kind.label}, tanpa internet.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted),
              ),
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
                          padding: contentPad,
                          child:
                              LumenErrorView(message: _error!, onRetry: _load),
                        )
                      : _items.isEmpty
                          ? Center(
                              child: Text(
                                'Tidak ada download yang berjalan.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: colors.textMuted),
                              ),
                            )
                          : ListView.separated(
                              padding: contentPad,
                              itemCount: _items.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, idx) => _DownloadTile(
                                item: _items[idx],
                                cacheLoader:
                                    widget.controller.backend.cacheCoverImage,
                                onTogglePause: () => _togglePause(_items[idx]),
                                onCancel: () => _cancel(_items[idx]),
                              ),
                            ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({
    required this.item,
    required this.cacheLoader,
    required this.onTogglePause,
    required this.onCancel,
  });

  final DownloadItemDto item;
  final CoverCacheLoader cacheLoader;
  final VoidCallback onTogglePause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isDone = item.state == 'done';
    final isPaused = item.state == 'paused';
    final isFailed = item.state == 'failed';
    final isWaitingPc = item.state == 'waiting_pc';
    final isDownloading = item.state == 'downloading';
    final isRemotePc = item.id < 0 || (Platform.isAndroid && item.location == 'pc');
    final isVideo = item.media.kind == 'video';
    final total = item.bytesTotal;
    final hasKnownTotal = total != null && total > 0;
    final pct = isDone
        ? 100
        : (hasKnownTotal
            ? ((item.bytesDone * 100) ~/ total).clamp(0, 100)
            : 0);
    final sizeDetail = hasKnownTotal
        ? '${_fmtBytes(item.bytesDone)} / ${_fmtBytes(total)}'
        : (item.bytesDone > 0 ? _fmtBytes(item.bytesDone) : '');
    final remoteTag = isRemotePc ? ' (Di PC)' : '';

    final (icon, statusText) = switch (item.state) {
      'done' => (
          LumenIconName.check,
          isRemotePc ? 'Selesai di PC, siap diputar' : 'Selesai, tersedia offline'
        ),
      'paused' => (
          LumenIconName.pause,
          'Dijeda$remoteTag · $pct%${sizeDetail.isNotEmpty ? ' · $sizeDetail' : ''}'
        ),
      'queued' => (LumenIconName.clock, 'Menunggu antrean$remoteTag'),
      'waiting_pc' => (LumenIconName.clock, 'Menunggu satu jaringan dengan PC'),
      'failed' => (
          LumenIconName.info,
          'Gagal$remoteTag: ${item.error ?? "kesalahan tidak diketahui"}'
        ),
      _ => (
          item.location == 'hp' ? LumenIconName.phone : LumenIconName.pc,
          '${item.location == 'hp' ? 'Mengunduh di HP' : 'Mengunduh di PC'}'
              '${hasKnownTotal ? ' · $pct%' : ''}'
              '${sizeDetail.isNotEmpty ? ' · $sizeDetail' : ''}'
        ),
    };

    final epLabel = item.media.kind == 'anime'
        ? ' · Ep ${_fmtEp(item.episodeNumber)}'
        : '';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: isVideo ? 96 : 52,
            child: CachedCoverImage(
              title: item.media.title,
              url: item.media.coverUrl,
              cacheLoader: cacheLoader,
              aspectRatio: isVideo ? 16 / 9 : 2 / 3,
              borderRadius: LumenTokens.radiusSm,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.media.title}$epLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    LumenIcon(
                      icon,
                      size: 16,
                      color: isDone
                          ? colors.successInk
                          : (isFailed ? colors.danger : colors.textMuted),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isFailed ? colors.danger : colors.textMuted,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                  child: LinearProgressIndicator(
                    value: (isDownloading && !hasKnownTotal)
                        ? null
                        : (pct / 100).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: colors.surface2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isDone ? colors.success : colors.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!isDone && !isWaitingPc)
            LumenIconButton(
              icon: (isPaused || isFailed)
                  ? LumenIconName.play
                  : LumenIconName.pause,
              tooltip: (isPaused || isFailed) ? 'Lanjutkan' : 'Jeda',
              onPressed: onTogglePause,
            ),
          LumenIconButton(
            icon: isDone ? LumenIconName.trash : LumenIconName.close,
            tooltip: isDone ? 'Hapus unduhan' : 'Batalkan',
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }

  String _fmtEp(double n) =>
      n == n.truncateToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);

  String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const kb = 1024.0;
    const mb = kb * 1024.0;
    const gb = mb * 1024.0;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    if (bytes >= kb) return '${(bytes / kb).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}
