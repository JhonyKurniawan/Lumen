import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../player/player_controller.dart';
import '../player/player_engine.dart';
import '../player/player_screen.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/challenge_dialog.dart';
import '../widgets/download_gate.dart';
import '../widgets/expandable_description.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/media_cards.dart';

class VideoPageScreen extends StatefulWidget {
  const VideoPageScreen({
    super.key,
    required this.controller,
    required this.media,
    required this.engineFactory,
    required this.onBack,
    required this.onOpenVideo,
    required this.onMoveToPip,
    this.onEnterFullscreen,
    this.onReclaimFromPip,
    this.onTapTag,
  });

  final AppController controller;
  final MediaRefDto media;
  final PlayerEngineFactory engineFactory;
  final VoidCallback onBack;
  final ValueChanged<MediaRefDto> onOpenVideo;
  final ValueChanged<LumenPlayerController> onMoveToPip;
  final InlineFullscreenCallback? onEnterFullscreen;
  final bool Function(LumenPlayerController controller)? onReclaimFromPip;
  final void Function(String sourceId, String tag)? onTapTag;

  @override
  State<VideoPageScreen> createState() => _VideoPageScreenState();
}

class _VideoPageScreenState extends State<VideoPageScreen> {
  final _primaryScrollCtrl = ScrollController();
  final _relatedScrollCtrl = ScrollController();
  bool _loading = true;
  String? _error;
  MediaDetailsDto? _details;
  List<MediaRefDto> _related = const [];
  bool _inLibrary = false;
  bool _isDownloaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _primaryScrollCtrl.dispose();
    _relatedScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cats = await widget.controller.backend
          .getMediaLibraryCategories(widget.media.sourceId, widget.media.id);
      final downloaded = await widget.controller.backend
          .hasDownloadedFiles(widget.media.sourceId, widget.media.id);
      final cached = await widget.controller.backend
          .getCachedMediaBundle(widget.media.sourceId, widget.media.id);
      if (!mounted) return;

      if (downloaded || (cached.inLibrary && cached.details != null)) {
        // Render cached Library / offline metadata immediately without waiting
        // on network metadata or related-video scrapes.
        setState(() {
          _details = cached.details ??
              MediaDetailsDto(
                reference: widget.media,
                genres: const [],
              );
          _inLibrary = cats != null || cached.inLibrary;
          _isDownloaded = downloaded;
          _loading = false;
        });
        unawaited(_loadRemoteMetadataInBackground());
        return;
      }

      final detailsFuture = widget.controller.backend
          .extDetails(widget.media.sourceId, widget.media.id);
      final relatedFuture = widget.controller.backend
          .extRelated(widget.media.sourceId, widget.media.id)
          .catchError((_) => const <MediaRefDto>[]);
      final details = await detailsFuture;
      final related = await relatedFuture;
      if (!mounted) return;
      setState(() {
        _details = details;
        _related = related;
        _inLibrary = cats != null;
        _isDownloaded = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadRemoteMetadataInBackground() async {
    try {
      final detailsFuture = widget.controller.backend
          .extDetails(widget.media.sourceId, widget.media.id)
          .catchError((_) => _details ?? MediaDetailsDto(reference: widget.media, genres: const []));
      final relatedFuture = widget.controller.backend
          .extRelated(widget.media.sourceId, widget.media.id)
          .catchError((_) => const <MediaRefDto>[]);
      final details = await detailsFuture;
      final related = await relatedFuture;
      if (!mounted) return;
      setState(() {
        _details = details;
        _related = related;
      });
    } catch (_) {
      // Offline playback stays usable with local metadata.
    }
  }

  Future<void> _toggleSave() async {
    final saved = await showCategoryPickerSheet(
      context: context,
      controller: widget.controller,
      media: _details?.reference ?? widget.media,
      details: _details,
    );
    if (saved && mounted) {
      final cats = await widget.controller.backend
          .getMediaLibraryCategories(widget.media.sourceId, widget.media.id);
      if (!mounted) return;
      setState(() => _inLibrary = cats != null);
    }
  }

  Future<void> _downloadVideo() async {
    final ref = _details?.reference ?? widget.media;
    final ep = EpisodeDto(id: ref.id, number: 1, title: ref.title);
    final started = await startGatedDownload(
      context: context,
      controller: widget.controller,
      media: ref,
      episode: ep,
    );
    if (started && mounted) {
      final cats = await widget.controller.backend
          .getMediaLibraryCategories(ref.sourceId, ref.id);
      if (mounted) setState(() => _inLibrary = cats != null);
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

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final twoColumns = size.width >= LumenTokens.breakpointDesktop;
    final pad = LumenTokens.pagePadding(size.width);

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

    if (twoColumns) {
      // Cap inline player height so the title and action buttons stay visible on wide screens.
      final maxPlayerH = (size.height * 0.62).clamp(240.0, 620.0);
      final noAutoScrollbar =
          ScrollConfiguration.of(context).copyWith(scrollbars: false);
      return Padding(
        padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LumenIconButton(
              icon: LumenIconName.back,
              tooltip: 'Kembali',
              onPressed: widget.onBack,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Scrollbar(
                      controller: _primaryScrollCtrl,
                      child: ScrollConfiguration(
                        behavior: noAutoScrollbar,
                        child: SingleChildScrollView(
                          key: const ValueKey('video_primary_scroll'),
                          controller: _primaryScrollCtrl,
                          padding: const EdgeInsets.only(right: 16, bottom: 24),
                          child: _buildPrimary(
                            context,
                            details,
                            maxPlayerHeight: maxPlayerH,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 360,
                    child: _buildRelatedPanel(context, independentScroll: true),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      key: const ValueKey('video_single_scroll'),
      controller: _primaryScrollCtrl,
      padding: EdgeInsets.fromLTRB(pad.left, 8, pad.right, pad.bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LumenIconButton(
            icon: LumenIconName.back,
            tooltip: 'Kembali',
            onPressed: widget.onBack,
          ),
          const SizedBox(height: 6),
          _buildPrimary(context, details, isMobileCompact: true),
          const SizedBox(height: 16),
          _buildRelatedPanel(context, independentScroll: false),
        ],
      ),
    );
  }

  Widget _buildPrimary(
    BuildContext context,
    MediaDetailsDto details, {
    double? maxPlayerHeight,
    bool isMobileCompact = false,
  }) {
    final colors = LumenColors.of(context);
    final videoEpisode = EpisodeDto(
      id: widget.media.id,
      number: 1,
      title: widget.media.title,
    );
    final player = InlinePlayerView(
      key: ValueKey('inline_player:${widget.media.sourceId}:${widget.media.id}'),
      appController: widget.controller,
      media: widget.media,
      episode: videoEpisode,
      engineFactory: widget.engineFactory,
      onMoveToPip: widget.onMoveToPip,
      onEnterFullscreen: widget.onEnterFullscreen,
      onReclaimFromPip: widget.onReclaimFromPip,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (maxPlayerHeight != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
            child: Container(
              width: double.infinity,
              color: LumenTokens.playerBg,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxPlayerHeight),
                child: Center(heightFactor: 1.0, child: player),
              ),
            ),
          )
        else
          player,
        const SizedBox(height: 16),
        Text(
          details.reference.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          [
            if (details.uploader != null) details.uploader!,
            if (details.duration != null) details.duration!,
            details.reference.sourceId,
          ].join(' · '),
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            LumenButton(
              label: _inLibrary ? 'Di Library' : 'Simpan',
              icon: _inLibrary ? LumenIconName.bookmarked : LumenIconName.bookmark,
              ghost: true,
              onPressed: _toggleSave,
            ),
            LumenButton(
              label: _isDownloaded ? 'Tersedia offline' : 'Download',
              icon: _isDownloaded ? LumenIconName.check : LumenIconName.download,
              ghost: true,
              onPressed: _isDownloaded ? null : _downloadVideo,
            ),
          ],
        ),
        if ((details.synopsis != null && details.synopsis!.isNotEmpty) ||
            details.genres.isNotEmpty) ...[
          const SizedBox(height: 12),
          ExpandableDescriptionBox(
            synopsis: details.synopsis,
            tags: details.genres,
            compactMode: isMobileCompact,
            onTapTag: widget.onTapTag == null
                ? null
                : (tag) => widget.onTapTag!(details.reference.sourceId, tag),
          ),
        ],
      ],
    );
  }

  Widget _buildRelatedPanel(
    BuildContext context, {
    required bool independentScroll,
  }) {
    final colors = LumenColors.of(context);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Video terkait',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (_related.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
              ),
              child: Text(
                '${_related.length}',
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: colors.textMuted),
              ),
            ),
        ],
      ),
    );

    final decoration = BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
      border: Border.all(color: colors.line),
    );

    if (!independentScroll) {
      return Container(
        decoration: decoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            Divider(height: 1, thickness: 1, color: colors.line),
            if (_related.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Tidak ada video terkait.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  children: [
                    for (final item in _related) _buildRelatedTile(item),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          Divider(height: 1, thickness: 1, color: colors.line),
          Expanded(
            child: _related.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Tidak ada video terkait.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  )
                : Scrollbar(
                    controller: _relatedScrollCtrl,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: ListView.builder(
                        key: const ValueKey('video_related_scroll'),
                        controller: _relatedScrollCtrl,
                        padding: const EdgeInsets.fromLTRB(6, 6, 14, 12),
                        itemCount: _related.length,
                        itemBuilder: (context, idx) =>
                            _buildRelatedTile(_related[idx]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRelatedTile(MediaRefDto item) {
    return MediaListTile(
      media: item,
      subtitle: item.sourceId,
      cacheLoader: widget.controller.backend.cacheCoverImage,
      onTap: () => widget.onOpenVideo(item),
    );
  }
}
