import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import 'lumen_icons.dart';
import 'lumen_motion.dart';

class LumenDropdownOption<T> {
  const LumenDropdownOption(this.value, this.label, {this.subtitle});

  final T value;
  final String label;
  final String? subtitle;
}

class LumenDropdown<T> extends StatefulWidget {
  const LumenDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.expanded = false,
    this.minWidth = 104,
    this.maxMenuHeight = 360,
  });

  final T value;
  final List<LumenDropdownOption<T>> options;
  final ValueChanged<T> onChanged;
  final bool expanded;
  final double minWidth;
  final double maxMenuHeight;

  @override
  State<LumenDropdown<T>> createState() => _LumenDropdownState<T>();
}

class _LumenDropdownState<T> extends State<LumenDropdown<T>> {
  final GlobalKey _triggerKey = GlobalKey();
  bool _open = false;

  String get _selectedLabel {
    for (final opt in widget.options) {
      if (opt.value == widget.value) return opt.label;
    }
    return widget.options.isNotEmpty ? widget.options.first.label : '';
  }

  Future<void> _openMenu() async {
    if (_open || widget.options.isEmpty) return;
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final triggerRect = origin & box.size;
    final screenW = MediaQuery.sizeOf(context).width;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final barrierLabel =
        MaterialLocalizations.of(context).modalBarrierDismissLabel;

    setState(() => _open = true);
    final selected = await Navigator.of(context).push<T>(
      _LumenDropdownRoute<T>(
        triggerRect: triggerRect,
        options: widget.options,
        selectedValue: widget.value,
        minMenuWidth: math.max(triggerRect.width, 168),
        maxMenuHeight: widget.maxMenuHeight,
        preferRightAlign: !widget.expanded && triggerRect.center.dx > screenW / 2,
        reduced: reduced,
        barrierLabelText: barrierLabel,
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (selected != null && selected != widget.value) {
      widget.onChanged(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);

    final labelWidget = Text(
      _selectedLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.text,
          ),
    );

    final trigger = Semantics(
      button: true,
      label: _selectedLabel,
      child: LumenPressScale(
        pressScale: 0.97,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: _triggerKey,
            onTap: _openMenu,
            borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
            hoverColor: colors.surface2,
            child: AnimatedContainer(
              duration: dur,
              curve: LumenTokens.motionCurve,
              constraints: BoxConstraints(
                minHeight: 40,
                minWidth: widget.expanded ? 0 : widget.minWidth,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: _open ? colors.surface : colors.surface2,
                borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                border: Border.all(
                  color: _open ? colors.accentInk : colors.line,
                  width: _open ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisSize:
                    widget.expanded ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.expanded)
                    Expanded(child: labelWidget)
                  else
                    Flexible(child: labelWidget),
                  const SizedBox(width: 10),
                  AnimatedRotation(
                    turns: _open ? -0.25 : 0.25,
                    duration: dur,
                    curve: LumenTokens.motionCurve,
                    child: LumenIcon(
                      LumenIconName.chevron,
                      size: 15,
                      color: _open ? colors.accentInk : colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return widget.expanded
        ? SizedBox(width: double.infinity, child: trigger)
        : trigger;
  }
}

class _LumenDropdownRoute<T> extends PopupRoute<T> {
  _LumenDropdownRoute({
    required this.triggerRect,
    required this.options,
    required this.selectedValue,
    required this.minMenuWidth,
    required this.maxMenuHeight,
    required this.preferRightAlign,
    required this.reduced,
    required this.barrierLabelText,
  });

  final Rect triggerRect;
  final List<LumenDropdownOption<T>> options;
  final T selectedValue;
  final double minMenuWidth;
  final double maxMenuHeight;
  final bool preferRightAlign;
  final bool reduced;
  final String barrierLabelText;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => barrierLabelText;

  @override
  Duration get transitionDuration =>
      reduced ? Duration.zero : LumenTokens.motionNormal;

  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : LumenTokens.motionFast;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final colors = LumenColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spaceBelow =
        media.size.height - media.padding.bottom - triggerRect.bottom - 18.0;
    final spaceAbove = triggerRect.top - media.padding.top - 18.0;
    final estHeight = (options.length * 42.0 + 16.0).clamp(96.0, maxMenuHeight);
    final openAbove = spaceBelow < estHeight && spaceAbove > spaceBelow;

    final menuCard = Material(
      key: const ValueKey('lumen_dropdown_menu'),
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
          border: Border.all(color: colors.line),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: isDark ? 0.55 : 0.22),
              offset: const Offset(0, 14),
              blurRadius: 32,
              spreadRadius: -8,
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView.separated(
          padding: const EdgeInsets.all(6),
          shrinkWrap: true,
          itemCount: options.length,
          separatorBuilder: (_, _) => const SizedBox(height: 2),
          itemBuilder: (ctx, index) {
            final opt = options[index];
            final selected = opt.value == selectedValue;
            return Material(
              color: selected
                  ? colors.accent.withValues(alpha: isDark ? 0.24 : 0.28)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
              child: InkWell(
                onTap: () => Navigator.of(ctx).pop(opt.value),
                borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
                hoverColor: colors.surface2,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontSize: 14,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? colors.accentInk
                                          : colors.text,
                                    ),
                              ),
                              if (opt.subtitle != null &&
                                  opt.subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  opt.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 10),
                          LumenIcon(
                            LumenIconName.check,
                            size: 16,
                            color: colors.accentInk,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );

    Widget animatedMenu = menuCard;
    if (!reduced) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: LumenTokens.motionCurve,
        reverseCurve: Curves.easeInCubic,
      );
      animatedMenu = FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(0, openAbove ? 0.04 : -0.04),
            end: Offset.zero,
          ).animate(curved),
          child: ScaleTransition(
            alignment:
                openAbove ? Alignment.bottomCenter : Alignment.topCenter,
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: menuCard,
          ),
        ),
      );
    }

    return CustomSingleChildLayout(
      delegate: _DropdownMenuLayoutDelegate(
        triggerRect: triggerRect,
        viewPadding: media.padding,
        minMenuWidth: minMenuWidth,
        maxMenuHeight: maxMenuHeight,
        preferRightAlign: preferRightAlign,
      ),
      child: animatedMenu,
    );
  }
}

class _DropdownMenuLayoutDelegate extends SingleChildLayoutDelegate {
  _DropdownMenuLayoutDelegate({
    required this.triggerRect,
    required this.viewPadding,
    required this.minMenuWidth,
    required this.maxMenuHeight,
    required this.preferRightAlign,
  });

  final Rect triggerRect;
  final EdgeInsets viewPadding;
  final double minMenuWidth;
  final double maxMenuHeight;
  final bool preferRightAlign;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final screenW = constraints.maxWidth;
    final screenH = constraints.maxHeight;
    final maxAllowedW = math.max(132.0, screenW - 24.0);
    final menuW = math.max(triggerRect.width, minMenuWidth).clamp(
      132.0,
      maxAllowedW,
    );
    final topSafe = viewPadding.top + 12.0;
    final bottomSafe = screenH - viewPadding.bottom - 12.0;
    final spaceBelow = math.max(0.0, bottomSafe - triggerRect.bottom - 6.0);
    final spaceAbove = math.max(0.0, triggerRect.top - topSafe - 6.0);
    final availH = math.max(spaceBelow, spaceAbove).clamp(96.0, maxMenuHeight);
    return BoxConstraints(
      minWidth: menuW,
      maxWidth: menuW,
      maxHeight: availH,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final topSafe = viewPadding.top + 12.0;
    final bottomSafe = size.height - viewPadding.bottom - 12.0;
    final spaceBelow = math.max(0.0, bottomSafe - triggerRect.bottom - 6.0);
    final spaceAbove = math.max(0.0, triggerRect.top - topSafe - 6.0);
    final openAbove = spaceBelow < childSize.height && spaceAbove > spaceBelow;

    final rawDx = preferRightAlign
        ? triggerRect.right - childSize.width
        : triggerRect.left;
    final maxDx = math.max(12.0, size.width - childSize.width - 12.0);
    final dx = rawDx.clamp(12.0, maxDx);

    final rawDy = openAbove
        ? triggerRect.top - childSize.height - 6.0
        : triggerRect.bottom + 6.0;
    final maxDy = math.max(topSafe, bottomSafe - childSize.height);
    final dy = rawDy.clamp(topSafe, maxDy);
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _DropdownMenuLayoutDelegate oldDelegate) {
    return oldDelegate.triggerRect != triggerRect ||
        oldDelegate.viewPadding != viewPadding ||
        oldDelegate.minMenuWidth != minMenuWidth ||
        oldDelegate.maxMenuHeight != maxMenuHeight ||
        oldDelegate.preferRightAlign != preferRightAlign;
  }
}
