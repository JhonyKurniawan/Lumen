import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';
import 'media_cards.dart';

enum _DuplicateChoice { cancel, compare, proceed }

/// Prompts the user to verify when adding a title that matches an existing
/// Library item from another source (exact, punctuation/format, or alt title).
/// Returns `true` if the user chooses to proceed with adding, `false` to abort.
Future<bool> confirmDuplicateBeforeSave({
  required BuildContext context,
  required AppController controller,
  required MediaRefDto media,
  MediaDetailsDto? details,
  int? episodeCount,
  required List<LibraryDuplicateMatchDto> matches,
}) async {
  if (matches.isEmpty) return true;
  final colors = LumenColors.of(context);

  final choice = await showDialog<_DuplicateChoice>(
    context: context,
    barrierColor: colors.scrim,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('Judul serupa sudah ada di Library'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"${media.title}" (${media.sourceId}) mirip dengan judul yang sudah tersimpan di Library:',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final m in matches) ...[
                _MatchSummaryTile(
                  match: m,
                  cacheLoader: controller.backend.cacheCoverImage,
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(_DuplicateChoice.cancel),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: 'Bandingkan',
          ghost: true,
          onPressed: () => Navigator.of(ctx).pop(_DuplicateChoice.compare),
        ),
        LumenButton(
          label: 'Tetap tambahkan',
          onPressed: () => Navigator.of(ctx).pop(_DuplicateChoice.proceed),
        ),
      ],
    ),
  );

  if (choice == _DuplicateChoice.proceed) return true;
  if (choice != _DuplicateChoice.compare || !context.mounted) return false;

  final proceedAfterCompare = await showDialog<bool>(
    context: context,
    barrierColor: colors.scrim,
    builder: (ctx) => _DuplicateCompareDialog(
      controller: controller,
      incomingMedia: media,
      incomingDetails: details,
      incomingEpisodeCount: episodeCount,
      matches: matches,
    ),
  );
  return proceedAfterCompare ?? false;
}

class _MatchSummaryTile extends StatelessWidget {
  const _MatchSummaryTile({
    required this.match,
    required this.cacheLoader,
  });

  final LibraryDuplicateMatchDto match;
  final CoverCacheLoader cacheLoader;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: CachedCoverImage(
              title: match.media.title,
              url: match.media.coverUrl,
              cacheLoader: cacheLoader,
              aspectRatio: match.media.kind == 'video' ? 16 / 9 : 2 / 3,
              borderRadius: LumenTokens.radiusSm,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  match.media.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  '${match.media.sourceId} · ${match.matchReason} (${match.similarityPercent}%)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.accentInk,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DuplicateCompareDialog extends StatefulWidget {
  const _DuplicateCompareDialog({
    required this.controller,
    required this.incomingMedia,
    this.incomingDetails,
    this.incomingEpisodeCount,
    required this.matches,
  });

  final AppController controller;
  final MediaRefDto incomingMedia;
  final MediaDetailsDto? incomingDetails;
  final int? incomingEpisodeCount;
  final List<LibraryDuplicateMatchDto> matches;

  @override
  State<_DuplicateCompareDialog> createState() =>
      _DuplicateCompareDialogState();
}

class _DuplicateCompareDialogState extends State<_DuplicateCompareDialog> {
  int _selectedIdx = 0;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 680;
    final existing = widget.matches[_selectedIdx];

    final newCard = _CompareCard(
      badge: 'Akan ditambahkan',
      badgeColor: colors.accentInk,
      media: widget.incomingMedia,
      details: widget.incomingDetails,
      episodeCount: widget.incomingEpisodeCount,
      cacheLoader: widget.controller.backend.cacheCoverImage,
    );
    final oldCard = _CompareCard(
      badge: 'Sudah di Library',
      badgeColor: colors.success,
      media: existing.media,
      details: existing.details,
      episodeCount: existing.episodeCount,
      matchNote: '${existing.matchReason} (${existing.similarityPercent}%)',
      cacheLoader: widget.controller.backend.cacheCoverImage,
    );

    return AlertDialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('Bandingkan judul'),
      content: SizedBox(
        width: wide ? 640 : 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.matches.length > 1) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < widget.matches.length; i++)
                      LumenCategoryChip(
                        label: widget.matches[i].media.sourceId,
                        selected: i == _selectedIdx,
                        onTap: () => setState(() => _selectedIdx = i),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: newCard),
                    const SizedBox(width: 12),
                    Expanded(child: oldCard),
                  ],
                )
              else ...[
                newCard,
                const SizedBox(height: 12),
                oldCard,
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: 'Tetap tambahkan',
          icon: LumenIconName.bookmark,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _CompareCard extends StatelessWidget {
  const _CompareCard({
    required this.badge,
    required this.badgeColor,
    required this.media,
    this.details,
    this.episodeCount,
    this.matchNote,
    required this.cacheLoader,
  });

  final String badge;
  final Color badgeColor;
  final MediaRefDto media;
  final MediaDetailsDto? details;
  final int? episodeCount;
  final String? matchNote;
  final CoverCacheLoader cacheLoader;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final meta = <String>[
      media.sourceId,
      if (details?.year != null) '${details!.year}',
      if (details?.status != null) details!.status!,
      if (details?.rating != null) 'Skor ${details!.rating!.toStringAsFixed(1)}',
      if (episodeCount != null && episodeCount! > 0 && media.kind == 'anime')
        '$episodeCount episode',
      if ((details?.duration ?? media.duration) != null)
        (details?.duration ?? media.duration)!,
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            ),
            child: Text(
              badge,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: badgeColor,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 64,
                child: CachedCoverImage(
                  title: media.title,
                  url: media.coverUrl,
                  cacheLoader: cacheLoader,
                  aspectRatio: media.kind == 'video' ? 16 / 9 : 2 / 3,
                  borderRadius: LumenTokens.radiusSm,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta.join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (matchNote != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        matchNote!,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: colors.accentInk,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (details?.synopsis != null &&
              details!.synopsis!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              details!.synopsis!.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textMuted,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
