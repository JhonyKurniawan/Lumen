import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../player/player_screen.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/challenge_dialog.dart';
import '../widgets/download_gate.dart';
import '../widgets/episode_progress_widgets.dart';
import '../widgets/expandable_description.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/media_cards.dart';

class DetailScreen extends StatefulWidget {
  const DetailScreen({
    super.key,
    required this.controller,
    required this.media,
    required this.onBack,
    required this.onPlay,
    this.onTapTag,
  });

  final AppController controller;
  final MediaRefDto media;
  final VoidCallback onBack;
  final ValueChanged<PlayerLaunchRequest> onPlay;
  final void Function(String sourceId, String tag)? onTapTag;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  bool _loading = true;
  String? _error;
  MediaDetailsDto? _details;
  List<EpisodeDto> _episodes = const [];
  List<int>? _libraryCatIds;
  List<CategoryDto> _allCategories = const [];
  Set<String> _downloadedEpIds = const {};
  Map<String, EpisodeProgressDto> _episodeProgress = const {};
  bool _newestFirst = true;
  bool _offlineFallback = false;
  late int _lastLibraryRevision;

  @override
  void initState() {
    super.initState();
    _lastLibraryRevision = widget.controller.libraryRevision;
    widget.controller.addListener(_onControllerChanged);
    _load();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final rev = widget.controller.libraryRevision;
    if (rev != _lastLibraryRevision) {
      _lastLibraryRevision = rev;
      unawaited(_refreshProgressAndStatus());
    }
  }

  List<EpisodeDto> _normalizeChronological(List<EpisodeDto> raw) {
    final indexed = <(int, EpisodeDto)>[
      for (var i = 0; i < raw.length; i++) (i, raw[i]),
    ];
    indexed.sort((a, b) {
      final cmp = a.$2.number.compareTo(b.$2.number);
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });
    return [for (final item in indexed) item.$2];
  }

  Future<Map<String, EpisodeProgressDto>> _fetchProgressMap() async {
    try {
      final list = await widget.controller.backend
          .getMediaEpisodeProgress(widget.media.sourceId, widget.media.id);
      return {for (final p in list) p.episodeId: p};
    } catch (_) {
      return const {};
    }
  }

  Future<void> _refreshProgressAndStatus() async {
    try {
      final progressMap = await _fetchProgressMap();
      final downloadedIds = await widget.controller.backend
          .getDownloadedEpisodes(widget.media.sourceId, widget.media.id);
      final libCats = await widget.controller.backend
          .getMediaLibraryCategories(widget.media.sourceId, widget.media.id);
      if (!mounted) return;
      setState(() {
        _episodeProgress = progressMap;
        _downloadedEpIds = downloadedIds.toSet();
        _libraryCatIds = libCats;
      });
    } catch (_) {
      // Keep existing state if background refresh fails.
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final libCats = await widget.controller.backend
          .getMediaLibraryCategories(widget.media.sourceId, widget.media.id);
      final allCats =
          await widget.controller.backend.listCategories(widget.media.kind);
      final downloadedIds = await widget.controller.backend
          .getDownloadedEpisodes(widget.media.sourceId, widget.media.id);
      final progressMap = await _fetchProgressMap();
      final cached = await widget.controller.backend
          .getCachedMediaBundle(widget.media.sourceId, widget.media.id);
      if (!mounted) return;

      // Saved Library items render cached metadata and episodes immediately
      // with zero blocking loader, then refresh quietly in the background.
      if (cached.inLibrary && cached.details != null) {
        setState(() {
          _details = cached.details;
          _episodes = _normalizeChronological(cached.episodes);
          _libraryCatIds = libCats;
          _allCategories = allCats;
          _downloadedEpIds = downloadedIds.toSet();
          _episodeProgress = progressMap;
          _offlineFallback = false;
          _loading = false;
        });
        unawaited(_refreshOnlineInBackground());
        return;
      }

      try {
        final details = await widget.controller.backend
            .extDetails(widget.media.sourceId, widget.media.id);
        final episodes = await widget.controller.backend
            .extEpisodes(widget.media.sourceId, widget.media.id);
        if (!mounted) return;
        setState(() {
          _details = details;
          _episodes = _normalizeChronological(episodes);
          _libraryCatIds = libCats;
          _allCategories = allCats;
          _downloadedEpIds = downloadedIds.toSet();
          _episodeProgress = progressMap;
          _offlineFallback = false;
          _loading = false;
        });
      } catch (netErr) {
        if (!mounted) return;
        if (cached.details != null) {
          setState(() {
            _details = cached.details;
            _episodes = _normalizeChronological(cached.episodes);
            _libraryCatIds = libCats;
            _allCategories = allCats;
            _downloadedEpIds = downloadedIds.toSet();
            _episodeProgress = progressMap;
            _offlineFallback = true;
            _loading = false;
          });
          return;
        }
        final allDownloads = await widget.controller.backend
            .listDownloads(kind: widget.media.kind);
        final localEps = _normalizeChronological(
          allDownloads
              .where(
                (d) =>
                    d.state == 'done' &&
                    d.media.sourceId == widget.media.sourceId &&
                    d.media.id == widget.media.id,
              )
              .map(
                (d) => EpisodeDto(
                  id: d.episodeId,
                  number: d.episodeNumber,
                  title: d.episodeTitle,
                ),
              )
              .toList(),
        );
        if (!mounted) return;
        if (localEps.isNotEmpty) {
          setState(() {
            _details = MediaDetailsDto(
              reference: widget.media,
              genres: const [],
            );
            _episodes = localEps;
            _libraryCatIds = libCats;
            _allCategories = allCats;
            _downloadedEpIds = localEps.map((e) => e.id).toSet();
            _episodeProgress = progressMap;
            _offlineFallback = true;
            _loading = false;
          });
        } else {
          setState(() {
            _error = netErr.toString();
            _loading = false;
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _refreshOnlineInBackground() async {
    try {
      final details = await widget.controller.backend
          .extDetails(widget.media.sourceId, widget.media.id);
      final episodes = await widget.controller.backend
          .extEpisodes(widget.media.sourceId, widget.media.id);
      if (!mounted) return;
      setState(() {
        _details = details;
        if (episodes.isNotEmpty) {
          _episodes = _normalizeChronological(episodes);
        }
        _offlineFallback = false;
      });
    } catch (_) {
      // Offline or site temporarily unavailable: keep cached Library metadata cleanly visible.
    }
  }

  Future<void> _refreshLibraryStatus() async {
    final libCats = await widget.controller.backend
        .getMediaLibraryCategories(widget.media.sourceId, widget.media.id);
    final allCats =
        await widget.controller.backend.listCategories(widget.media.kind);
    if (!mounted) return;
    setState(() {
      _libraryCatIds = libCats;
      _allCategories = allCats;
    });
  }

  Future<void> _openLibraryPicker() async {
    final targetMedia = _details?.reference ?? widget.media;
    final changed = await showCategoryPickerSheet(
      context: context,
      controller: widget.controller,
      media: targetMedia,
      details: _details,
      episodeCount: _episodes.length,
    );
    if (changed && mounted) {
      await _refreshLibraryStatus();
      if (!mounted) return;
      final inLib = _libraryCatIds != null;
      showLumenToast(
        context,
        inLib
            ? (_libraryCatIds!.isEmpty
                ? 'Disimpan ke Favorit (sementara)'
                : 'Kategori Library diperbarui')
            : 'Dihapus dari Library',
      );
    }
  }

  String _libraryButtonLabel() {
    final ids = _libraryCatIds;
    if (ids == null) return 'Tambah ke Library';
    if (ids.isEmpty) return 'Favorit';
    final names = _allCategories
        .where((c) => ids.contains(c.id))
        .map((c) => c.name)
        .toList();
    return names.isEmpty ? 'Di Library' : names.join(', ');
  }

  Future<void> _downloadEpisode(EpisodeDto ep) async {
    final targetMedia = _details?.reference ?? widget.media;
    final started = await startGatedDownload(
      context: context,
      controller: widget.controller,
      media: targetMedia,
      episode: ep,
    );
    if (started && mounted) {
      await _refreshLibraryStatus();
      final downloadedIds = await widget.controller.backend
          .getDownloadedEpisodes(widget.media.sourceId, widget.media.id);
      if (mounted) {
        setState(() => _downloadedEpIds = downloadedIds.toSet());
      }
    }
  }

  Future<void> _solveChallenge() async {
    final ok = await runChallengeVerificationFlow(
      context: context,
      controller: widget.controller,
      sourceId: widget.media.sourceId,
      fallbackUrl: widget.media.url,
    );
    if (ok && mounted) {
      unawaited(_load());
    }
  }

  void _playEpisodeAt(int index) {
    final targetMedia = _details?.reference ?? widget.media;
    final list = _episodes.isNotEmpty
        ? _episodes
        : [EpisodeDto(id: targetMedia.id, number: 1, title: targetMedia.title)];
    widget.onPlay(
      PlayerLaunchRequest(
        media: targetMedia,
        episodes: list,
        initialEpisodeIndex: index.clamp(0, list.length - 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= LumenTokens.breakpointTablet;
    final pad = LumenTokens.pagePadding(width);

    if (_loading) {
      return Padding(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LumenIconButton(
              icon: LumenIconName.back,
              tooltip: 'Kembali',
              onPressed: widget.onBack,
            ),
            const Expanded(child: Center(child: CircularProgressIndicator())),
          ],
        ),
      );
    }

    if (_error != null) {
      return Padding(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LumenIconButton(
              icon: LumenIconName.back,
              tooltip: 'Kembali',
              onPressed: widget.onBack,
            ),
            Expanded(
              child: LumenErrorView(
                message: _error!,
                onRetry: _load,
                secondaryLabel: isChallengeError(_error)
                    ? 'Verifikasi di WebView'
                    : null,
                onSecondaryAction: isChallengeError(_error)
                    ? () => unawaited(_solveChallenge())
                    : null,
              ),
            ),
          ],
        ),
      );
    }

    final details = _details!;
    final ref = details.reference;
    final isAnime = ref.kind == 'anime';
    final hasEpisodeList = isAnime || _episodes.length > 1;
    final inLib = _libraryCatIds != null;
    final (primaryLabel, primaryIndex) = _resolvePrimaryAction(
      ref,
      hasEpisodeList: hasEpisodeList,
    );
    final singleFilmProgress =
        !hasEpisodeList ? _resolveSingleItemProgress(ref) : null;
    final completedEpisodeCount = _episodes
        .where((ep) => _episodeProgress[ep.id]?.completed ?? false)
        .length;
    final displayEntries = _newestFirst
        ? [
            for (var i = _episodes.length - 1; i >= 0; i--) (i, _episodes[i]),
          ]
        : [
            for (var i = 0; i < _episodes.length; i++) (i, _episodes[i]),
          ];
    final metaParts = <String>[
      ref.sourceId,
      if (details.year != null) '${details.year}',
      if (details.status != null) details.status!,
      if (details.duration != null) details.duration!,
      if (details.rating != null) 'Skor ${details.rating!.toStringAsFixed(2)}',
    ];

    return SingleChildScrollView(
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LumenIconButton(
            icon: LumenIconName.back,
            tooltip: 'Kembali',
            onPressed: widget.onBack,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: isWide ? 176 : 118,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                    boxShadow: colors.cardShadow,
                  ),
                  child: CachedCoverImage(
                    title: ref.title,
                    url: ref.coverUrl,
                    cacheLoader: widget.controller.backend.cacheCoverImage,
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ref.title,
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            fontSize: isWide ? 32 : 24,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      metaParts.join(' · '),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colors.textMuted,
                          ),
                    ),
                    if (details.genres.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final genre in details.genres)
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: widget.onTapTag == null
                                    ? null
                                    : () => widget.onTapTag!(
                                          ref.sourceId,
                                          genre,
                                        ),
                                borderRadius: BorderRadius.circular(
                                  LumenTokens.radiusPill,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surface2,
                                    borderRadius: BorderRadius.circular(
                                      LumenTokens.radiusPill,
                                    ),
                                    border: Border.all(color: colors.line),
                                  ),
                                  child: Text(
                                    genre,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(color: colors.text),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              LumenButton(
                label: primaryLabel,
                icon: LumenIconName.play,
                onPressed: () => _playEpisodeAt(primaryIndex),
              ),
              LumenButton(
                label: _libraryButtonLabel(),
                icon: inLib ? LumenIconName.bookmarked : LumenIconName.bookmark,
                ghost: true,
                onPressed: _openLibraryPicker,
              ),
              if (!hasEpisodeList)
                LumenButton(
                  label: _downloadedEpIds.isNotEmpty
                      ? AppController.localBadgeLabel
                      : 'Download',
                  icon: _downloadedEpIds.isNotEmpty
                      ? LumenIconName.check
                      : LumenIconName.download,
                  ghost: true,
                  onPressed: () => _downloadEpisode(
                    _episodes.isNotEmpty
                        ? _episodes.first
                        : EpisodeDto(id: ref.id, number: 1, title: ref.title),
                  ),
                ),
            ],
          ),
          if (singleFilmProgress != null &&
              (singleFilmProgress.positionMs > 0 ||
                  singleFilmProgress.completed)) ...[
            const SizedBox(height: 14),
            FilmProgressCard(progress: singleFilmProgress),
          ],
          if (_offlineFallback) ...[
            const SizedBox(height: 14),
            const LumenNoteBanner(
              text:
                  'Mode offline · menampilkan episode yang sudah diunduh di perangkat ini.',
            ),
          ],
          if (details.synopsis != null && details.synopsis!.isNotEmpty) ...[
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ExpandableDescriptionBox(
                synopsis: details.synopsis,
                compactMode: !isWide,
                collapsedMaxLines: 3,
              ),
            ),
          ],
          if (hasEpisodeList) ...[
            const SizedBox(height: 26),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${_episodes.length} episode',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      if (completedEpisodeCount > 0)
                        Text(
                          '$completedEpisodeCount selesai',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.successInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                    ],
                  ),
                ),
                if (_episodes.length > 1)
                  EpisodeSortToggle(
                    newestFirst: _newestFirst,
                    onToggle: () => setState(() => _newestFirst = !_newestFirst),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_episodes.isEmpty)
              Text(
                'Belum ada daftar episode.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              LumenPanel(
                children: [
                  for (final (chronoIdx, ep) in displayEntries)
                    EpisodeProgressTile(
                      episode: ep,
                      progress: _episodeProgress[ep.id],
                      isDownloaded: _downloadedEpIds.contains(ep.id),
                      onPlay: () => _playEpisodeAt(chronoIdx),
                      onDownload: () => _downloadEpisode(ep),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  (String, int) _resolvePrimaryAction(
    MediaRefDto ref, {
    required bool hasEpisodeList,
  }) {
    if (!hasEpisodeList) {
      final p = _resolveSingleItemProgress(ref);
      final inProgress = p != null && !p.completed && p.positionMs > 0;
      return (inProgress ? 'Lanjutkan' : 'Putar', 0);
    }
    if (_episodes.isEmpty) return ('Putar', 0);

    // Prefer the highest-numbered in-progress unwatched episode.
    for (var i = _episodes.length - 1; i >= 0; i--) {
      final p = _episodeProgress[_episodes[i].id];
      if (p != null && !p.completed && p.positionMs > 0) {
        return ('Lanjutkan Ep ${formatEpisodeNumber(_episodes[i].number)}', i);
      }
    }

    // Otherwise, if some episodes are already completed, suggest the next unwatched one.
    var highestCompleted = -1;
    for (var i = 0; i < _episodes.length; i++) {
      if (_episodeProgress[_episodes[i].id]?.completed ?? false) {
        highestCompleted = i;
      }
    }
    if (highestCompleted >= 0 && highestCompleted + 1 < _episodes.length) {
      final nextIdx = highestCompleted + 1;
      return (
        'Tonton Ep ${formatEpisodeNumber(_episodes[nextIdx].number)}',
        nextIdx,
      );
    }

    return ('Tonton Ep ${formatEpisodeNumber(_episodes.first.number)}', 0);
  }

  EpisodeProgressDto? _resolveSingleItemProgress(MediaRefDto ref) {
    if (_episodes.isNotEmpty) {
      final byEp = _episodeProgress[_episodes.first.id];
      if (byEp != null) return byEp;
    }
    final byRef = _episodeProgress[ref.id];
    if (byRef != null) return byRef;
    if (_episodeProgress.isNotEmpty) return _episodeProgress.values.first;
    return null;
  }
}
