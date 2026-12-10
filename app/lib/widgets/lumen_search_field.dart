import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import 'lumen_icons.dart';
import 'lumen_motion.dart';

/// Rounded Lumen search bar with an instant clear (`X`) button that appears
/// only while the field is focused and contains text.
class LumenSearchField extends StatefulWidget {
  const LumenSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onSubmitted,
    this.onChanged,
    this.onCleared,
    this.height = 46,
    this.iconSize = 18,
    this.fieldKey,
    this.clearButtonKey,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onCleared;
  final double height;
  final double iconSize;
  final Key? fieldKey;
  final Key? clearButtonKey;

  @override
  State<LumenSearchField> createState() => _LumenSearchFieldState();
}

class _LumenSearchFieldState extends State<LumenSearchField> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_refresh);
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant LumenSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_refresh);
    widget.controller.removeListener(_refresh);
    _focusNode.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    widget.onCleared?.call();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);
    final showClear = _focusNode.hasFocus && widget.controller.text.isNotEmpty;

    return AnimatedContainer(
      duration: dur,
      curve: LumenTokens.motionCurve,
      height: widget.height,
      padding: EdgeInsets.only(left: 14, right: showClear ? 6 : 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        border: Border.all(
          color: _focusNode.hasFocus ? colors.accentInk : colors.line,
        ),
      ),
      child: Row(
        children: [
          LumenIcon(
            LumenIconName.search,
            size: widget.iconSize,
            color: _focusNode.hasFocus ? colors.accentInk : colors.textMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: widget.fieldKey,
              controller: widget.controller,
              focusNode: _focusNode,
              onSubmitted: widget.onSubmitted,
              onChanged: widget.onChanged,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: widget.hintText,
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: dur,
            switchInCurve: LumenTokens.motionCurve,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.75, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: showClear
                ? Tooltip(
                    key: const ValueKey('search_clear_visible'),
                    message: 'Hapus pencarian',
                    child: InkWell(
                      key: widget.clearButtonKey ??
                          const ValueKey('search_clear_btn'),
                      canRequestFocus: false,
                      onTap: _clear,
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        width: 32,
                        height: 32,
                        child: Center(
                          child: LumenIcon(
                            LumenIconName.close,
                            size: 16,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('search_clear_hidden')),
          ),
        ],
      ),
    );
  }
}
