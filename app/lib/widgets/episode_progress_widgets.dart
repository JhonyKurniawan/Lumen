import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

String formatEpisodeNumber(double n) =>
    n == n.truncateToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);

String formatWatchedDuration(int ms) {
  if (ms <= 0) return '00:00';
  final totalSeconds = ms ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  return '$mm:$ss';
}

String formatProgressCaption(EpisodeProgressDto progress) {
  final posMs = progress.positionMs.toInt();
  final durMs = progress.durationMs.toInt();
  final pct = progress.progressPercent.clamp(0, 100);
  if (durMs > 0) {
    return '${formatWatchedDuration(posMs)} / ${formatWatchedDuration(durMs)} · $pct%';
  }
  return formatWatchedDuration(posMs);
}

double progressRatio(EpisodeProgressDto progress) {
  if (progress.completed) return 1.0;
  final durMs = progress.durationMs.toInt();
  if (durMs > 0) {
    return (progress.positionMs.toInt() / durMs).clamp(0.0, 1.0);
  }
  return (progress.progressPercent / 100.0).clamp(0.0, 1.0);
}

class EpisodeSortToggle extends StatelessWidget {
  const EpisodeSortToggle({
    super.key,
    required this.newestFirst,
    required this.onToggle,
  });

  final bool newestFirst;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('episode_sort_toggle'),
        onTap: onToggle,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LumenIcon(LumenIconName.sort, size: 15, color: colors.text),
              const SizedBox(width: 6),
              Text(
                newestFirst ? 'Terbaru' : 'Terlama',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EpisodeCompletedBadge extends StatelessWidget {
  const EpisodeCompletedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.success,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LumenIcon(LumenIconName.check, size: 11, color: colors.successInk),
          const SizedBox(width: 3),
          Text(
            'Selesai',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: colors.successInk,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class EpisodeProgressTile extends StatelessWidget {
  const EpisodeProgressTile({
    super.key,
    required this.episode,
    required this.progress,
    required this.isDownloaded,
    required this.onPlay,
    required this.onDownload,
  });

  final EpisodeDto episode;
  final EpisodeProgressDto? progress;
  final bool isDownloaded;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final epNum = formatEpisodeNumber(episode.number);
    final hasProgress =
        progress != null && (progress!.positionMs > 0 || progress!.completed);
    final isCompleted = progress?.completed ?? false;
    final barColor = isCompleted ? colors.successInk : colors.accentInk;

    return InkWell(
      onTap: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isCompleted ? colors.success : colors.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: LumenIcon(
                isCompleted ? LumenIconName.check : LumenIconName.play,
                size: 18,
                color: isCompleted ? colors.successInk : colors.text,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Episode $epNum',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (isCompleted) ...[
                        const SizedBox(width: 8),
                        const EpisodeCompletedBadge(),
                      ],
                    ],
                  ),
                  if (episode.title != null && episode.title!.isNotEmpty)
                    Text(
                      episode.title!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (hasProgress) ...[
                    const SizedBox(height: 5),
                    Text(
                      formatProgressCaption(progress!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: isCompleted
                                ? colors.successInk
                                : colors.textMuted,
                            fontWeight:
                                isCompleted ? FontWeight.w600 : FontWeight.w500,
                          ),
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        key: ValueKey('episode_progress_bar_${episode.id}'),
                        minHeight: 4,
                        value: progressRatio(progress!),
                        backgroundColor: colors.line,
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isDownloaded)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.success,
                  borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                ),
                child: Text(
                  AppController.localBadgeLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.successInk,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              )
            else
              LumenIconButton(
                icon: LumenIconName.download,
                tooltip: 'Download Episode $epNum',
                onPressed: onDownload,
              ),
          ],
        ),
      ),
    );
  }
}

class FilmProgressCard extends StatelessWidget {
  const FilmProgressCard({super.key, required this.progress});

  final EpisodeProgressDto progress;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isCompleted = progress.completed;
    final barColor = isCompleted ? colors.successInk : colors.accentInk;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Container(
        key: const ValueKey('film_progress_card'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          border: Border.all(color: colors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isCompleted ? 'Selesai ditonton' : 'Progress tonton',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (isCompleted) const EpisodeCompletedBadge(),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              formatProgressCaption(progress),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isCompleted ? colors.successInk : colors.textMuted,
                    fontWeight:
                        isCompleted ? FontWeight.w600 : FontWeight.w500,
                  ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                key: const ValueKey('film_progress_bar'),
                minHeight: 6,
                value: progressRatio(progress),
                backgroundColor: colors.line,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
