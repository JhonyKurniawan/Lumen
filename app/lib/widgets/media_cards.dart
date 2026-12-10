import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import 'lumen_icons.dart';
import 'lumen_motion.dart';

typedef CoverCacheLoader = Future<String?> Function(String url);

class CachedCoverImage extends StatefulWidget {
  const CachedCoverImage({
    super.key,
    required this.title,
    this.url,
    this.cacheLoader,
    this.aspectRatio = 2 / 3,
    this.borderRadius = LumenTokens.radiusMd,
  });

  final String title;
  final String? url;
  final CoverCacheLoader? cacheLoader;
  final double aspectRatio;
  final double borderRadius;

  @override
  State<CachedCoverImage> createState() => _CachedCoverImageState();
}

class _CachedCoverImageState extends State<CachedCoverImage> {
  static final Map<String, String> _memoryPaths = {};
  String? _localPath;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant CachedCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _localPath = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final url = widget.url;
    if (url == null || url.isEmpty) return;
    if (_memoryPaths.containsKey(url)) {
      if (mounted) setState(() => _localPath = _memoryPaths[url]);
      return;
    }
    final loader = widget.cacheLoader;
    if (loader == null) return;
    try {
      final path = await loader(url);
      if (path != null && path.isNotEmpty) {
        _memoryPaths[url] = path;
        if (mounted) setState(() => _localPath = path);
      }
    } catch (_) {
      // Fallback gradient remains displayed when cover download fails.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final local = _localPath;
    final hasFile = local != null && File(local).existsSync();

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: hasFile
            ? Image.file(
                File(local),
                fit: BoxFit.cover,
                frameBuilder: LumenMotion.fadeImageFrame,
                errorBuilder: (_, _, _) => _PlaceholderArt(
                  title: widget.title,
                  colors: colors,
                ),
              )
            : _PlaceholderArt(title: widget.title, colors: colors),
      ),
    );
  }
}

class _PlaceholderArt extends StatelessWidget {
  const _PlaceholderArt({required this.title, required this.colors});

  final String title;
  final LumenColors colors;

  @override
  Widget build(BuildContext context) {
    final seed = title.codeUnits.fold<int>(0, (a, b) => a + b);
    final t = (seed % 3) / 2.0;
    final start = Color.lerp(colors.surface2, colors.accent, 0.25 + t * 0.2)!;
    final end = Color.lerp(colors.surface2, colors.success, 0.25 + (1 - t) * 0.2)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(
            title.isNotEmpty ? title[0].toUpperCase() : 'L',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: colors.text.withValues(alpha: 0.35),
                ),
          ),
        ),
      ),
    );
  }
}

class MediaPosterCard extends StatelessWidget {
  const MediaPosterCard({
    super.key,
    required this.media,
    required this.onTap,
    this.onLongPress,
    this.meta,
    this.progressPercent,
    this.downloadedBadge,
    this.inLibrary = false,
    this.selectionMode = false,
    this.selected = false,
    this.cacheLoader,
  });

  final MediaRefDto media;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? meta;
  final int? progressPercent;
  final String? downloadedBadge;
  final bool inLibrary;
  final bool selectionMode;
  final bool selected;
  final CoverCacheLoader? cacheLoader;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isVideo = media.kind == 'video';
    final duration = isVideo ? media.duration?.trim() : null;
    final hasProgress = progressPercent != null && progressPercent! > 0;

    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);

    return LumenPressScale(
      pressScale: 0.97,
      hoverScale: 1.02,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          hoverColor: Colors.transparent,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                    boxShadow: colors.cardShadow,
                  ),
                  child: CachedCoverImage(
                    title: media.title,
                    url: media.coverUrl,
                    cacheLoader: cacheLoader,
                    aspectRatio: isVideo ? 16 / 9 : 2 / 3,
                  ),
                ),
                if (inLibrary)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.42),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: selected ? 1.0 : 0.0,
                      duration: dur,
                      curve: LumenTokens.motionCurve,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.accent.withValues(alpha: 0.18),
                          borderRadius:
                              BorderRadius.circular(LumenTokens.radiusMd),
                          border: Border.all(color: colors.accentInk, width: 2.5),
                        ),
                      ),
                    ),
                  ),
                ),
              if (inLibrary && downloadedBadge == null)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.accentInk,
                      borderRadius:
                          BorderRadius.circular(LumenTokens.radiusPill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LumenIcon(
                          LumenIconName.bookmarked,
                          size: 12,
                          color: colors.bg,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Di Library',
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                fontSize: 11,
                                color: colors.bg,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (downloadedBadge != null)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.success,
                      borderRadius:
                          BorderRadius.circular(LumenTokens.radiusPill),
                    ),
                    child: Text(
                      downloadedBadge!,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colors.onStrong,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
              if (duration != null && duration.isNotEmpty)
                Positioned(
                  right: 6,
                  bottom: hasProgress ? 8 : 6,
                  child: VideoDurationBadge(duration: duration),
                ),
              if (hasProgress)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(LumenTokens.radiusMd),
                    ),
                    child: LinearProgressIndicator(
                      value: (progressPercent! / 100).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.45),
                      valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
                    ),
                  ),
                ),
              if (selectionMode)
                Positioned(
                  top: 8,
                  right: 8,
                  child: _SelectionCheckBadge(
                    key: ValueKey('select_badge_${media.sourceId}:${media.id}'),
                    selected: selected,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            media.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  height: 1.25,
                  color: inLibrary ? colors.textMuted : null,
                ),
          ),
          if (meta != null && meta!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              meta!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
        ),
      ),
    );
  }
}

class MediaListTile extends StatelessWidget {
  const MediaListTile({
    super.key,
    required this.media,
    required this.onTap,
    this.onLongPress,
    this.subtitle,
    this.trailing,
    this.selectionMode = false,
    this.selected = false,
    this.cacheLoader,
  });

  final MediaRefDto media;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? subtitle;
  final Widget? trailing;
  final bool selectionMode;
  final bool selected;
  final CoverCacheLoader? cacheLoader;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isVideo = media.kind == 'video';
    final duration = isVideo ? media.duration?.trim() : null;
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);
    return LumenPressScale(
      pressScale: 0.985,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          hoverColor: colors.surface2,
          child: AnimatedContainer(
          duration: dur,
          curve: LumenTokens.motionCurve,
          decoration: BoxDecoration(
            color: selected
                ? colors.accent.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          ),
          padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            if (selectionMode) ...[
              _SelectionCheckBadge(
                key: ValueKey('select_badge_${media.sourceId}:${media.id}'),
                selected: selected,
                onPoster: false,
              ),
              const SizedBox(width: 12),
            ],
            SizedBox(
              width: isVideo ? 96 : 56,
              child: Stack(
                children: [
                  CachedCoverImage(
                    title: media.title,
                    url: media.coverUrl,
                    cacheLoader: cacheLoader,
                    aspectRatio: isVideo ? 16 / 9 : 2 / 3,
                    borderRadius: LumenTokens.radiusSm,
                  ),
                  if (duration != null && duration.isNotEmpty)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: VideoDurationBadge(
                        duration: duration,
                        compact: true,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    media.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ] else
              LumenIcon(LumenIconName.chevron, size: 20, color: colors.textMuted),
          ],
        ),
      ),
        ),
      ),
    );
  }
}

class _SelectionCheckBadge extends StatelessWidget {
  const _SelectionCheckBadge({
    super.key,
    required this.selected,
    this.onPoster = true,
  });

  final bool selected;
  final bool onPoster;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);
    return AnimatedContainer(
      duration: dur,
      curve: LumenTokens.motionCurve,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: selected
            ? colors.accentInk
            : (onPoster
                ? Colors.black.withValues(alpha: 0.45)
                : Colors.transparent),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: selected
              ? colors.accentInk
              : (onPoster ? Colors.white : colors.line),
          width: 2,
        ),
      ),
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.0,
        duration: dur,
        curve: LumenTokens.motionCurve,
        child: const Center(
          child: LumenIcon(
            LumenIconName.check,
            size: 14,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class VideoDurationBadge extends StatelessWidget {
  const VideoDurationBadge({
    super.key,
    required this.duration,
    this.compact = false,
  });

  final String duration;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color: LumenTokens.playerBg.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
      ),
      child: Text(
        duration,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Colors.white,
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w700,
              height: 1.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}
