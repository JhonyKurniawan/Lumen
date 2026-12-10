import 'package:material_ui/material_ui.dart';

class LumenTokens {
  const LumenTokens._();

  static const double radiusLg = 20;
  static const double radiusMd = 14;
  static const double radiusSm = 10;
  static const double radiusPill = 999;

  static const double breakpointTablet = 768;
  static const double breakpointDesktop = 1100;

  static const double railWidth = 88;
  static const double sidebarWidth = 240;

  static const Duration motionFast = Duration(milliseconds: 160);
  static const Duration motionNormal = Duration(milliseconds: 180);
  static const Curve motionCurve = Cubic(0.22, 1, 0.36, 1);

  static const Color playerBg = Color(0xFF0B0F16);

  static EdgeInsets pagePadding(double width) {
    if (width >= breakpointDesktop) {
      return const EdgeInsets.fromLTRB(40, 32, 40, 48);
    }
    if (width >= breakpointTablet) {
      return const EdgeInsets.fromLTRB(28, 28, 28, 40);
    }
    return const EdgeInsets.fromLTRB(16, 20, 16, 24);
  }

  static EdgeInsets headerPadding(double width) {
    final p = pagePadding(width);
    return EdgeInsets.fromLTRB(p.left, p.top, p.right, 0);
  }

  static EdgeInsets contentPadding(double width) {
    final p = pagePadding(width);
    return EdgeInsets.fromLTRB(p.left, 0, p.right, p.bottom);
  }
}

@immutable
class LumenColors extends ThemeExtension<LumenColors> {
  const LumenColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.line,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.accentInk,
    required this.strong,
    required this.onStrong,
    required this.success,
    required this.successInk,
    required this.danger,
    required this.scrim,
    required this.shadow,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color line;
  final Color text;
  final Color textMuted;
  final Color accent;
  final Color accentInk;
  final Color strong;
  final Color onStrong;
  final Color success;
  final Color successInk;
  final Color danger;
  final Color scrim;
  final Color shadow;

  static const LumenColors light = LumenColors(
    bg: Color(0xFFEAF2F8),
    surface: Color(0xFFF7FAFD),
    surface2: Color(0xFFDCE8F2),
    line: Color(0xFFCCDCEA),
    text: Color(0xFF34495E),
    textMuted: Color(0xFF55697C),
    accent: Color(0xFFAFA3D6),
    accentInk: Color(0xFF5A4E94),
    strong: Color(0xFF34495E),
    onStrong: Color(0xFFFFFFFF),
    success: Color(0xFFA8CDB5),
    successInk: Color(0xFF2F6B48),
    danger: Color(0xFFB54848),
    scrim: Color(0x6134495E),
    shadow: Color(0x5934495E),
  );

  static const LumenColors dark = LumenColors(
    bg: Color(0xFF10161F),
    surface: Color(0xFF172030),
    surface2: Color(0xFF1F2A3C),
    line: Color(0xFF2A3850),
    text: Color(0xFFEAF2F8),
    textMuted: Color(0xFFA3B4C6),
    accent: Color(0xFFAFA3D6),
    accentInk: Color(0xFFC9C0EC),
    strong: Color(0xFFAFA3D6),
    onStrong: Color(0xFF1A1530),
    success: Color(0xFFA8CDB5),
    successInk: Color(0xFFA8CDB5),
    danger: Color(0xFFE08A8A),
    scrim: Color(0x9E05080E),
    shadow: Color(0xB3000000),
  );

  static LumenColors of(BuildContext context) {
    final ext = Theme.of(context).extension<LumenColors>();
    assert(ext != null, 'LumenColors ThemeExtension harus terdaftar di ThemeData');
    return ext ?? light;
  }

  List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: shadow,
          offset: const Offset(0, 10),
          blurRadius: 30,
          spreadRadius: -14,
        ),
      ];

  @override
  LumenColors copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? line,
    Color? text,
    Color? textMuted,
    Color? accent,
    Color? accentInk,
    Color? strong,
    Color? onStrong,
    Color? success,
    Color? successInk,
    Color? danger,
    Color? scrim,
    Color? shadow,
  }) {
    return LumenColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      line: line ?? this.line,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      strong: strong ?? this.strong,
      onStrong: onStrong ?? this.onStrong,
      success: success ?? this.success,
      successInk: successInk ?? this.successInk,
      danger: danger ?? this.danger,
      scrim: scrim ?? this.scrim,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  LumenColors lerp(ThemeExtension<LumenColors>? other, double t) {
    if (other is! LumenColors) return this;
    return LumenColors(
      bg: Color.lerp(bg, other.bg, t) ?? bg,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surface2: Color.lerp(surface2, other.surface2, t) ?? surface2,
      line: Color.lerp(line, other.line, t) ?? line,
      text: Color.lerp(text, other.text, t) ?? text,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentInk: Color.lerp(accentInk, other.accentInk, t) ?? accentInk,
      strong: Color.lerp(strong, other.strong, t) ?? strong,
      onStrong: Color.lerp(onStrong, other.onStrong, t) ?? onStrong,
      success: Color.lerp(success, other.success, t) ?? success,
      successInk: Color.lerp(successInk, other.successInk, t) ?? successInk,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      scrim: Color.lerp(scrim, other.scrim, t) ?? scrim,
      shadow: Color.lerp(shadow, other.shadow, t) ?? shadow,
    );
  }
}

class LumenTheme {
  const LumenTheme._();

  static const String fontFamily = 'Plus Jakarta Sans';

  static ThemeData light() => _build(Brightness.light, LumenColors.light);
  static ThemeData dark() => _build(Brightness.dark, LumenColors.dark);

  static ThemeData _build(Brightness brightness, LumenColors colors) {
    const tabular = [FontFeature.tabularFigures()];
    final baseTextTheme = TextTheme(
      displaySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.56,
        color: colors.text,
        fontFeatures: tabular,
      ),
      headlineSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.44,
        color: colors.text,
        fontFeatures: tabular,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: colors.text,
        fontFeatures: tabular,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: colors.text,
        fontFeatures: tabular,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: colors.textMuted,
        fontFeatures: tabular,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: colors.text,
        fontFeatures: tabular,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: colors.textMuted,
        fontFeatures: tabular,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: colors.bg,
      dividerColor: colors.line,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.strong,
        onPrimary: colors.onStrong,
        secondary: colors.accent,
        onSecondary: colors.text,
        error: colors.danger,
        onError: colors.onStrong,
        surface: colors.surface,
        onSurface: colors.text,
      ),
      textTheme: baseTextTheme,
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return 8;
          }
          return 6;
        }),
        radius: const Radius.circular(LumenTokens.radiusPill),
        crossAxisMargin: 3,
        mainAxisMargin: 6,
        thumbVisibility: const WidgetStatePropertyAll(false),
        trackVisibility: const WidgetStatePropertyAll(false),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) {
            return colors.textMuted.withValues(alpha: 0.62);
          }
          if (states.contains(WidgetState.hovered)) {
            return colors.textMuted.withValues(alpha: 0.48);
          }
          return colors.textMuted.withValues(alpha: 0.28);
        }),
      ),
      extensions: [colors],
    );
  }
}
