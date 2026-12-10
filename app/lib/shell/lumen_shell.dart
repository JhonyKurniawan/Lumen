import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import 'navigation_model.dart';

class LumenShell extends StatelessWidget {
  const LumenShell({
    super.key,
    required this.destination,
    required this.libraryKind,
    required this.onSelectDestination,
    required this.onSelectLibraryKind,
    required this.body,
  });

  final NavDestination destination;
  final ContentKind libraryKind;
  final ValueChanged<NavDestination> onSelectDestination;
  final ValueChanged<ContentKind> onSelectLibraryKind;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: colors.surface,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        reducedMotion ? Duration.zero : LumenTokens.motionNormal;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isDesktop = width >= LumenTokens.breakpointDesktop;
        final isTablet = width >= LumenTokens.breakpointTablet;

        if (!isTablet) {
          return Scaffold(
            backgroundColor: colors.bg,
            body: SafeArea(
              bottom: false,
              child: body,
            ),
            bottomNavigationBar: _BottomNavBar(
              destination: destination,
              onSelect: onSelectDestination,
              animDuration: animDuration,
            ),
          );
        }

        return Scaffold(
          backgroundColor: colors.bg,
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SideNavigation(
                expanded: isDesktop,
                destination: destination,
                libraryKind: libraryKind,
                onSelectDestination: onSelectDestination,
                onSelectLibraryKind: onSelectLibraryKind,
                animDuration: animDuration,
              ),
              Expanded(
                child: SafeArea(
                  left: false,
                  child: body,
                ),
              ),
            ],
          ),
        );
      },
    ),
    );
  }
}

class _BottomNavBar extends StatelessWidget {
  const _BottomNavBar({
    required this.destination,
    required this.onSelect,
    required this.animDuration,
  });

  static const double _pillWidth = 56;
  static const double _pillHeight = 32;
  static const double _itemTopPad = 4;

  final NavDestination destination;
  final ValueChanged<NavDestination> onSelect;
  final Duration animDuration;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = NavDestination.values;
    final activeIndex = items.indexOf(destination).clamp(0, items.length - 1);
    final alignX = items.length > 1
        ? -1.0 + 2.0 * (activeIndex / (items.length - 1))
        : 0.0;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: _itemTopPad,
                height: _pillHeight,
                child: IgnorePointer(
                  child: AnimatedAlign(
                    key: const ValueKey('bottom_nav_sliding_pill'),
                    duration: animDuration,
                    curve: LumenTokens.motionCurve,
                    alignment: Alignment(alignX, 0.0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / items.length,
                      heightFactor: 1.0,
                      child: Center(
                        child: Container(
                          key: const ValueKey('bottom_nav_sliding_pill_box'),
                          width: _pillWidth,
                          height: _pillHeight,
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(
                              alpha: isDark ? 0.28 : 0.42,
                            ),
                            borderRadius: BorderRadius.circular(
                              LumenTokens.radiusPill,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in items)
                    Expanded(
                      child: _BottomNavItem(
                        item: item,
                        active: item == destination,
                        onTap: () => onSelect(item),
                        animDuration: animDuration,
                        pillWidth: _pillWidth,
                        pillHeight: _pillHeight,
                        topPad: _itemTopPad,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.item,
    required this.active,
    required this.onTap,
    required this.animDuration,
    required this.pillWidth,
    required this.pillHeight,
    required this.topPad,
  });

  final NavDestination item;
  final bool active;
  final VoidCallback onTap;
  final Duration animDuration;
  final double pillWidth;
  final double pillHeight;
  final double topPad;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final iconFg = active ? colors.accentInk : colors.textMuted;
    final labelFg = active ? colors.text : colors.textMuted;
    final labelStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 12,
          color: labelFg,
          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
        );
    return LumenPressScale(
      pressScale: 0.94,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          child: Padding(
            padding: EdgeInsets.only(top: topPad, bottom: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: pillWidth,
                  height: pillHeight,
                  child: Center(
                    child: AnimatedScale(
                      scale: active ? 1.06 : 1.0,
                      duration: animDuration,
                      curve: LumenTokens.motionCurve,
                      child: LumenIcon(item.icon, size: 22, color: iconFg),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedDefaultTextStyle(
                  duration: animDuration,
                  curve: LumenTokens.motionCurve,
                  style: labelStyle ?? TextStyle(color: labelFg, fontSize: 12),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.expanded,
    required this.destination,
    required this.libraryKind,
    required this.onSelectDestination,
    required this.onSelectLibraryKind,
    required this.animDuration,
  });

  final bool expanded;
  final NavDestination destination;
  final ContentKind libraryKind;
  final ValueChanged<NavDestination> onSelectDestination;
  final ValueChanged<ContentKind> onSelectLibraryKind;
  final Duration animDuration;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = expanded ? LumenTokens.sidebarWidth : LumenTokens.railWidth;
    final padding = expanded
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 24)
        : const EdgeInsets.symmetric(horizontal: 10, vertical: 20);

    return Container(
      width: width,
      height: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(right: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
        crossAxisAlignment:
            expanded ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: expanded ? 10 : 0,
              bottom: 18,
            ),
            child: Row(
              mainAxisAlignment:
                  expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                const LumenLogo(size: 34),
                if (expanded) ...[
                  const SizedBox(width: 10),
                  Text(
                    'Lumen',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                  ),
                ],
              ],
            ),
          ),
          for (final item in NavDestination.values) ...[
            _SideNavLink(
              item: item,
              expanded: expanded,
              active: item == destination,
              onTap: () => onSelectDestination(item),
              animDuration: animDuration,
            ),
            if (expanded && item == NavDestination.library)
              _LibrarySubMenu(
                selectedKind:
                    destination == NavDestination.library ? libraryKind : null,
                onSelectKind: (kind) {
                  onSelectDestination(NavDestination.library);
                  onSelectLibraryKind(kind);
                },
              ),
            const SizedBox(height: 4),
          ],
        ],
      ),
      ),
    );
  }
}

class _SideNavLink extends StatelessWidget {
  const _SideNavLink({
    required this.item,
    required this.expanded,
    required this.active,
    required this.onTap,
    required this.animDuration,
  });

  final NavDestination item;
  final bool expanded;
  final bool active;
  final VoidCallback onTap;
  final Duration animDuration;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final fg = active ? colors.text : colors.textMuted;
    final bg = active
        ? colors.accent.withValues(alpha: 0.35)
        : Colors.transparent;

    return LumenPressScale(
      pressScale: 0.97,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          hoverColor: colors.surface2,
          child: AnimatedContainer(
            duration: animDuration,
            curve: LumenTokens.motionCurve,
            width: double.infinity,
            padding: expanded
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
            ),
            child: expanded
                ? Row(
                    children: [
                      AnimatedScale(
                        scale: active ? 1.06 : 1.0,
                        duration: animDuration,
                        curve: LumenTokens.motionCurve,
                        child: LumenIcon(item.icon, size: 22, color: fg),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AnimatedDefaultTextStyle(
                          duration: animDuration,
                          curve: LumenTokens.motionCurve,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                color: fg,
                              ) ??
                              TextStyle(color: fg),
                          child: Text(item.label),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedScale(
                        scale: active ? 1.06 : 1.0,
                        duration: animDuration,
                        curve: LumenTokens.motionCurve,
                        child: LumenIcon(item.icon, size: 22, color: fg),
                      ),
                      const SizedBox(height: 4),
                      AnimatedDefaultTextStyle(
                        duration: animDuration,
                        curve: LumenTokens.motionCurve,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: fg,
                            ) ??
                            TextStyle(color: fg),
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _LibrarySubMenu extends StatelessWidget {
  const _LibrarySubMenu({
    required this.selectedKind,
    required this.onSelectKind,
  });

  final ContentKind? selectedKind;
  final ValueChanged<ContentKind> onSelectKind;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 4, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in ContentKind.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: LumenPressScale(
                pressScale: 0.97,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onSelectKind(kind),
                    borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
                    hoverColor: colors.surface2,
                    child: AnimatedContainer(
                      duration: dur,
                      curve: LumenTokens.motionCurve,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: selectedKind == kind
                            ? colors.surface2
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: dur,
                        curve: LumenTokens.motionCurve,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: selectedKind == kind
                                  ? colors.accentInk
                                  : colors.textMuted,
                            ) ??
                            const TextStyle(),
                        child: Text(kind.label),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
