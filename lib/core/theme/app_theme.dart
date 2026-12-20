import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Palette Clairemomix : naturelle, chaleureuse, apaisée.
class MijoteColors {
  static const cream = Color(0xFFF7F3EC);
  static const creamDeep = Color(0xFFEFE8DC);
  static const sand = Color(0xFFE6D9C3);
  static const beige = Color(0xFFF1E9DC);
  static const green = Color(0xFF4E7D5B);
  static const greenDark = Color(0xFF2F5A3D);
  static const greenSoft = Color(0xFFDDE9DF);
  static const sage = Color(0xFF8FB39A);
  static const ink = Color(0xFF2B2F2C);
  static const inkMuted = Color(0xFF6B706A);
  static const line = Color(0xFFE5DED2);
  static const terracotta = Color(0xFFC0714F);
  static const honey = Color(0xFFC8963E);
  static const honeySoft = Color(0xFFF6EBD5);
  static const danger = Color(0xFFB0483B);

  // Mode sombre
  static const nightBg = Color(0xFF161916);
  static const nightSurface = Color(0xFF1F2420);
  static const nightSurfaceHigh = Color(0xFF29302A);
  static const nightInk = Color(0xFFECE7DE);
  static const nightMuted = Color(0xFFA7ACA4);
  static const nightLine = Color(0xFF343B35);
  static const nightGreen = Color(0xFF93BF9F);
}

class Radii {
  static const sm = 10.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 28.0;
}

class Gaps {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
}

const _display = 'DMSerifDisplay';
const _body = 'Inter';

TextTheme _textTheme(Color ink, Color muted) => TextTheme(
      displayLarge: TextStyle(fontFamily: _display, fontSize: 52, height: 1.08, color: ink, letterSpacing: -0.5),
      displayMedium: TextStyle(fontFamily: _display, fontSize: 42, height: 1.1, color: ink, letterSpacing: -0.3),
      displaySmall: TextStyle(fontFamily: _display, fontSize: 34, height: 1.15, color: ink),
      headlineLarge: TextStyle(fontFamily: _display, fontSize: 30, height: 1.18, color: ink),
      headlineMedium: TextStyle(fontFamily: _display, fontSize: 26, height: 1.2, color: ink),
      headlineSmall: TextStyle(fontFamily: _display, fontSize: 22, height: 1.25, color: ink),
      titleLarge: TextStyle(fontFamily: _body, fontSize: 19, fontWeight: FontWeight.w600, height: 1.3, color: ink, letterSpacing: -0.2),
      titleMedium: TextStyle(fontFamily: _body, fontSize: 16, fontWeight: FontWeight.w600, height: 1.35, color: ink, letterSpacing: -0.1),
      titleSmall: TextStyle(fontFamily: _body, fontSize: 14, fontWeight: FontWeight.w600, height: 1.35, color: ink),
      bodyLarge: TextStyle(fontFamily: _body, fontSize: 16, height: 1.55, color: ink),
      bodyMedium: TextStyle(fontFamily: _body, fontSize: 14.5, height: 1.5, color: ink),
      bodySmall: TextStyle(fontFamily: _body, fontSize: 12.5, height: 1.45, color: muted),
      labelLarge: TextStyle(fontFamily: _body, fontSize: 14.5, fontWeight: FontWeight.w600, color: ink, letterSpacing: 0.1),
      labelMedium: TextStyle(fontFamily: _body, fontSize: 12.5, fontWeight: FontWeight.w500, color: muted, letterSpacing: 0.2),
      labelSmall: TextStyle(fontFamily: _body, fontSize: 11, fontWeight: FontWeight.w600, color: muted, letterSpacing: 0.6),
    );

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? MijoteColors.nightBg : MijoteColors.cream;
  final surface = dark ? MijoteColors.nightSurface : Colors.white;
  final surfaceHigh = dark ? MijoteColors.nightSurfaceHigh : MijoteColors.beige;
  final ink = dark ? MijoteColors.nightInk : MijoteColors.ink;
  final muted = dark ? MijoteColors.nightMuted : MijoteColors.inkMuted;
  final line = dark ? MijoteColors.nightLine : MijoteColors.line;
  final primary = dark ? MijoteColors.nightGreen : MijoteColors.green;

  final scheme = ColorScheme(
    brightness: b,
    primary: primary,
    onPrimary: dark ? MijoteColors.nightBg : Colors.white,
    primaryContainer: dark ? const Color(0xFF2B3D30) : MijoteColors.greenSoft,
    onPrimaryContainer: dark ? MijoteColors.nightInk : MijoteColors.greenDark,
    secondary: MijoteColors.terracotta,
    onSecondary: Colors.white,
    secondaryContainer: dark ? const Color(0xFF3B2E25) : MijoteColors.sand,
    onSecondaryContainer: ink,
    tertiary: MijoteColors.honey,
    onTertiary: Colors.white,
    tertiaryContainer: dark ? const Color(0xFF3A3121) : MijoteColors.honeySoft,
    onTertiaryContainer: dark ? MijoteColors.nightInk : const Color(0xFF6B4D14),
    error: MijoteColors.danger,
    onError: Colors.white,
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: muted,
    surfaceContainerLowest: surface,
    surfaceContainerLow: dark ? const Color(0xFF1B1F1C) : const Color(0xFFFBF8F3),
    surfaceContainer: surfaceHigh,
    surfaceContainerHigh: dark ? const Color(0xFF2F3630) : MijoteColors.creamDeep,
    surfaceContainerHighest: dark ? const Color(0xFF363E37) : MijoteColors.sand,
    outline: dark ? const Color(0xFF4A524B) : const Color(0xFFCFC6B6),
    outlineVariant: line,
    shadow: Colors.black,
    inverseSurface: dark ? MijoteColors.nightInk : MijoteColors.ink,
    onInverseSurface: dark ? MijoteColors.nightBg : Colors.white,
    inversePrimary: MijoteColors.sage,
  );
  final text = _textTheme(ink, muted);

  final roundedMd = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    fontFamily: _body,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: ink,
      titleTextStyle: text.titleLarge,
      systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg), side: BorderSide(color: line)),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: roundedMd,
        textStyle: text.labelLarge,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: roundedMd,
        side: BorderSide(color: line, width: 1.2),
        foregroundColor: ink,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: roundedMd,
        foregroundColor: primary,
        textStyle: text.labelLarge,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: text.bodyMedium?.copyWith(color: muted),
      labelStyle: text.bodyMedium?.copyWith(color: muted),
      floatingLabelStyle: text.bodyMedium?.copyWith(color: primary, fontWeight: FontWeight.w600),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: primary, width: 1.6)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: const BorderSide(color: MijoteColors.danger)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surface,
      selectedColor: scheme.primaryContainer,
      side: BorderSide(color: line),
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w500, fontSize: 13.5),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      showCheckmark: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelMedium?.copyWith(
            color: s.contains(WidgetState.selected) ? ink : muted,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : muted,
            size: 24,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: muted),
      selectedLabelTextStyle: text.labelMedium?.copyWith(color: ink, fontWeight: FontWeight.w600),
      unselectedLabelTextStyle: text.labelMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
      titleTextStyle: text.headlineSmall,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? MijoteColors.nightInk : MijoteColors.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: dark ? MijoteColors.nightBg : Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      iconColor: muted,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.bodySmall,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : null),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: scheme.primaryContainer,
        selectedForegroundColor: scheme.onPrimaryContainer,
        side: BorderSide(color: line),
        textStyle: text.labelLarge?.copyWith(fontSize: 13.5),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: line),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: dark ? MijoteColors.nightInk : MijoteColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: text.bodySmall?.copyWith(color: dark ? MijoteColors.nightBg : Colors.white),
      waitDuration: const Duration(milliseconds: 400),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
  );
}

/// Ombre discrète des cartes.
List<BoxShadow> softShadow(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return [
    BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.06), blurRadius: 18, offset: const Offset(0, 6)),
    BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.2 : 0.03), blurRadius: 4, offset: const Offset(0, 1)),
  ];
}
