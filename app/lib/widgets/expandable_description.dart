import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import 'lumen_icons.dart';
import 'lumen_motion.dart';

/// Displays media description (and optional clickable tags) in a compact
/// collapsible dropdown on mobile so related videos / episodes stay easy to
/// reach without long scrolling.
class ExpandableDescriptionBox extends StatefulWidget {
  const ExpandableDescriptionBox({
    super.key,
    this.synopsis,
    this.tags = const [],
    this.onTapTag,
    this.compactMode = false,
    this.collapsedMaxLines = 2,
    this.collapsedTagLimit = 4,
  });

  final String? synopsis;
  final List<String> tags;
  final ValueChanged<String>? onTapTag;
  final bool compactMode;
  final int collapsedMaxLines;
  final int collapsedTagLimit;

  @override
  State<ExpandableDescriptionBox> createState() =>
      _ExpandableDescriptionBoxState();
}

class _ExpandableDescriptionBoxState extends State<ExpandableDescriptionBox> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.synopsis?.trim() ?? '';
    final tags = widget.tags;
    if (text.isEmpty && tags.isEmpty) return const SizedBox.shrink();

    final colors = LumenColors.of(context);
    final hasLongSynopsis =
        widget.compactMode && (text.length > 85 || text.contains('\n'));
    final hasExtraTags =
        widget.compactMode && tags.length > widget.collapsedTagLimit;
    final needsDropdown = hasLongSynopsis || hasExtraTags;

    final visibleTags = (!needsDropdown || _expanded)
        ? tags
        : tags.take(widget.collapsedTagLimit).toList();
    final hiddenTagCount = tags.length - visibleTags.length;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (text.isNotEmpty)
          Text(
            text,
            maxLines: (!needsDropdown || _expanded)
                ? null
                : widget.collapsedMaxLines,
            overflow: (!needsDropdown || _expanded)
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.textMuted,
                  height: 1.55,
                ),
          ),
        if (visibleTags.isNotEmpty) ...[
          if (text.isNotEmpty) const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in visibleTags)
                _TagChip(
                  label: tag,
                  onTap: widget.onTapTag == null
                      ? null
                      : () => widget.onTapTag!(tag),
                ),
              if (hiddenTagCount > 0 && !_expanded)
                _TagChip(
                  label: '+$hiddenTagCount tag',
                  muted: true,
                  onTap: () => setState(() => _expanded = true),
                ),
            ],
          ),
        ],
        if (needsDropdown) ...[
          const SizedBox(height: 8),
          InkWell(
            key: const ValueKey('description_expand_toggle'),
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _expanded ? 'Lebih sedikit' : 'Selengkapnya',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colors.accentInk,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _expanded ? 0.75 : 0.25,
                    duration: LumenMotion.resolve(context, LumenTokens.motionFast),
                    curve: LumenTokens.motionCurve,
                    child: LumenIcon(
                      LumenIconName.chevron,
                      size: 14,
                      color: colors.accentInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    if (!widget.compactMode) {
      return content;
    }

    return AnimatedSize(
      duration: LumenMotion.resolve(context, LumenTokens.motionNormal),
      curve: LumenTokens.motionCurve,
      alignment: Alignment.topCenter,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          border: Border.all(color: colors.line),
        ),
        child: content,
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.label,
    this.onTap,
    this.muted = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(color: colors.line),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: muted ? colors.textMuted : colors.text,
                ),
          ),
        ),
      ),
    );
  }
}
