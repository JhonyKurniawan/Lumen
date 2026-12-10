import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import 'player_controller.dart';
import 'player_engine.dart';

const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

Future<void> showPlayerSpeedSheet(
  BuildContext context,
  LumenPlayerController controller,
) {
  return showLumenSheet<void>(
    context: context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Kecepatan putar', style: Theme.of(ctx).textTheme.headlineSmall),
        const SizedBox(height: 12),
        for (final rate in _speedOptions)
          _RadioRow(
            label: _formatRate(rate),
            selected: (controller.rate - rate).abs() < 0.01,
            onTap: () {
              controller.setPlaybackRate(rate);
              Navigator.of(ctx).pop();
            },
          ),
      ],
    ),
  );
}

Future<void> showPlayerQualitySheet(
  BuildContext context,
  LumenPlayerController controller,
) {
  final sources = controller.sources;
  return showLumenSheet<void>(
    context: context,
    builder: (ctx) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kualitas & server',
            style: Theme.of(ctx).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          if (sources.isEmpty)
            Text(
              'Tidak ada daftar server lain.',
              style: Theme.of(ctx).textTheme.bodySmall,
            )
          else
            for (var i = 0; i < sources.length; i++)
              _RadioRow(
                label: sources[i].quality != null && sources[i].quality!.isNotEmpty
                    ? '${sources[i].server} · ${sources[i].quality}'
                    : sources[i].server,
                subtitle: sources[i].kind.toUpperCase(),
                selected: i == controller.selectedSourceIndex,
                onTap: () {
                  controller.switchSource(i);
                  Navigator.of(ctx).pop();
                },
              ),
        ],
      ),
    ),
  );
}

Future<void> showPlayerSubtitleSheet(
  BuildContext context,
  LumenPlayerController controller,
) {
  final subs = controller.activeSource?.subtitles ?? const <SubtitleDto>[];
  return showLumenSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Subtitle', style: Theme.of(ctx).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text('Trek', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 6),
            _RadioRow(
              label: 'Mati',
              selected: controller.activeSubtitle == null,
              onTap: () async {
                await controller.setSubtitle(null);
                setModalState(() {});
              },
            ),
            for (final sub in subs)
              _RadioRow(
                label: sub.label.isNotEmpty ? sub.label : sub.lang,
                subtitle: sub.lang,
                selected: controller.activeSubtitle?.url == sub.url,
                onTap: () async {
                  await controller.setSubtitle(sub);
                  setModalState(() {});
                },
              ),
            const SizedBox(height: 14),
            Text('Ukuran teks', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            LumenSegmentedTabs<double>(
              options: const [
                LumenSegmentedOption(18.0, 'Kecil'),
                LumenSegmentedOption(22.0, 'Sedang'),
                LumenSegmentedOption(28.0, 'Besar'),
              ],
              selected: controller.subtitleFontSize,
              onSelect: (size) {
                controller.setSubtitleFontSize(size);
                setModalState(() {});
              },
            ),
            const SizedBox(height: 14),
            Text('Gaya latar', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            LumenSegmentedTabs<SubtitleStylePreset>(
              options: [
                for (final preset in SubtitleStylePreset.values)
                  LumenSegmentedOption(preset, preset.label),
              ],
              selected: controller.subtitleStyle,
              onSelect: (preset) {
                controller.setSubtitleStyle(preset);
                setModalState(() {});
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _RadioRow extends StatelessWidget {
  const _RadioRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.strong : Colors.transparent,
                border: Border.all(
                  color: selected ? colors.strong : colors.line,
                  width: 1.8,
                ),
              ),
              alignment: Alignment.center,
              child: selected
                  ? LumenIcon(LumenIconName.check, size: 14, color: colors.onStrong)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodyMedium),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatRate(double r) {
  if (r == r.truncateToDouble()) return '${r.toInt()}x';
  return '${r}x';
}
