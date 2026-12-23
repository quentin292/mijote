import 'package:material_ui/material_ui.dart';

/// Teintes d'une palette pour un mode (clair ou sombre).
class PaletteTones {
  const PaletteTones({
    required this.background,
    required this.surface,
    required this.surfaceLow,
    required this.surfaceMid,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.ink,
    required this.muted,
    required this.line,
    required this.outline,
    required this.primary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
  });
  final Color background;
  final Color surface;
  final Color surfaceLow;
  final Color surfaceMid;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color ink;
  final Color muted;
  final Color line;
  final Color outline;
  final Color primary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
}

/// Palettes proposées dans Paramètres → Apparence.
enum AppPalette {
  sage(
    'Sauge',
    accent: Color(0xFFC0714F),
    inversePrimary: Color(0xFF8FB39A),
    light: PaletteTones(
      background: Color(0xFFF7F3EC),
      surface: Color(0xFFFFFFFF),
      surfaceLow: Color(0xFFFBF8F3),
      surfaceMid: Color(0xFFF1E9DC),
      surfaceHigh: Color(0xFFEFE8DC),
      surfaceHighest: Color(0xFFE6D9C3),
      ink: Color(0xFF2B2F2C),
      muted: Color(0xFF6B706A),
      line: Color(0xFFE5DED2),
      outline: Color(0xFFCFC6B6),
      primary: Color(0xFF4E7D5B),
      primaryContainer: Color(0xFFDDE9DF),
      onPrimaryContainer: Color(0xFF2F5A3D),
    ),
    dark: PaletteTones(
      background: Color(0xFF161916),
      surface: Color(0xFF1F2420),
      surfaceLow: Color(0xFF1B1F1C),
      surfaceMid: Color(0xFF29302A),
      surfaceHigh: Color(0xFF2F3630),
      surfaceHighest: Color(0xFF363E37),
      ink: Color(0xFFECE7DE),
      muted: Color(0xFFA7ACA4),
      line: Color(0xFF343B35),
      outline: Color(0xFF4A524B),
      primary: Color(0xFF93BF9F),
      primaryContainer: Color(0xFF2B3D30),
      onPrimaryContainer: Color(0xFFECE7DE),
    ),
  ),
  terracotta(
    'Terracotta',
    accent: Color(0xFFB0632A),
    inversePrimary: Color(0xFFE9A98B),
    light: PaletteTones(
      background: Color(0xFFF7F1EC),
      surface: Color(0xFFFFFFFF),
      surfaceLow: Color(0xFFFBF7F3),
      surfaceMid: Color(0xFFF2E6DB),
      surfaceHigh: Color(0xFFEFE5DC),
      surfaceHighest: Color(0xFFE7D3C2),
      ink: Color(0xFF2F2D2B),
      muted: Color(0xFF706D6A),
      line: Color(0xFFE5DBD2),
      outline: Color(0xFFD0C2B5),
      primary: Color(0xFFA9512F),
      primaryContainer: Color(0xFFF6E0D5),
      onPrimaryContainer: Color(0xFF7A3518),
    ),
    dark: PaletteTones(
      background: Color(0xFF1A1715),
      surface: Color(0xFF25211E),
      surfaceLow: Color(0xFF201D1A),
      surfaceMid: Color(0xFF312C28),
      surfaceHigh: Color(0xFF37322E),
      surfaceHighest: Color(0xFF3F3A35),
      ink: Color(0xFFEFE4DB),
      muted: Color(0xFFADA8A3),
      line: Color(0xFF3C3733),
      outline: Color(0xFF534E49),
      primary: Color(0xFFE9A98B),
      primaryContainer: Color(0xFF4A2C1E),
      onPrimaryContainer: Color(0xFFEFE4DB),
    ),
  ),
  ocean(
    'Océan',
    accent: Color(0xFFB9653F),
    inversePrimary: Color(0xFF8CC3DE),
    light: PaletteTones(
      background: Color(0xFFEDF2F6),
      surface: Color(0xFFFFFFFF),
      surfaceLow: Color(0xFFF4F8FA),
      surfaceMid: Color(0xFFDEE8EF),
      surfaceHigh: Color(0xFFDEE7ED),
      surfaceHighest: Color(0xFFC6D7E2),
      ink: Color(0xFF2B2D2F),
      muted: Color(0xFF6B6D6F),
      line: Color(0xFFD4DDE3),
      outline: Color(0xFFB8C4CC),
      primary: Color(0xFF2F6F8F),
      primaryContainer: Color(0xFFD6E7EF),
      onPrimaryContainer: Color(0xFF1D4C64),
    ),
    dark: PaletteTones(
      background: Color(0xFF15181A),
      surface: Color(0xFF1D2226),
      surfaceLow: Color(0xFF191E21),
      surfaceMid: Color(0xFF262E33),
      surfaceHigh: Color(0xFF2C3439),
      surfaceHighest: Color(0xFF333B41),
      ink: Color(0xFFD9E7F1),
      muted: Color(0xFFA1A9AF),
      line: Color(0xFF31393E),
      outline: Color(0xFF474F55),
      primary: Color(0xFF8CC3DE),
      primaryContainer: Color(0xFF1F3A48),
      onPrimaryContainer: Color(0xFFD9E7F1),
    ),
  ),
  plum(
    'Prune',
    accent: Color(0xFFB5653F),
    inversePrimary: Color(0xFFD6A0C6),
    light: PaletteTones(
      background: Color(0xFFF5EEF2),
      surface: Color(0xFFFFFFFF),
      surfaceLow: Color(0xFFFAF4F7),
      surfaceMid: Color(0xFFEEDFE6),
      surfaceHigh: Color(0xFFECDFE6),
      surfaceHighest: Color(0xFFE1C8D4),
      ink: Color(0xFF2E2C2D),
      muted: Color(0xFF6F6B6D),
      line: Color(0xFFE2D5DC),
      outline: Color(0xFFCBBAC2),
      primary: Color(0xFF80456F),
      primaryContainer: Color(0xFFF0DDEA),
      onPrimaryContainer: Color(0xFF5A2C4D),
    ),
    dark: PaletteTones(
      background: Color(0xFF1A1518),
      surface: Color(0xFF251E22),
      surfaceLow: Color(0xFF201A1D),
      surfaceMid: Color(0xFF32272C),
      surfaceHigh: Color(0xFF382D33),
      surfaceHighest: Color(0xFF40343A),
      ink: Color(0xFFF0DAE5),
      muted: Color(0xFFAEA2A8),
      line: Color(0xFF3D3238),
      outline: Color(0xFF54484E),
      primary: Color(0xFFD6A0C6),
      primaryContainer: Color(0xFF43283B),
      onPrimaryContainer: Color(0xFFF0DAE5),
    ),
  ),
  slate(
    'Ardoise',
    accent: Color(0xFFA8683F),
    inversePrimary: Color(0xFFA6B7D4),
    light: PaletteTones(
      background: Color(0xFFF0F1F3),
      surface: Color(0xFFFFFFFF),
      surfaceLow: Color(0xFFF6F7F8),
      surfaceMid: Color(0xFFE3E5EA),
      surfaceHigh: Color(0xFFE2E4E9),
      surfaceHighest: Color(0xFFCED2DB),
      ink: Color(0xFF2C2D2E),
      muted: Color(0xFF6C6D6E),
      line: Color(0xFFD8DADF),
      outline: Color(0xFFBEC1C7),
      primary: Color(0xFF4A5A75),
      primaryContainer: Color(0xFFDEE4EE),
      onPrimaryContainer: Color(0xFF323F55),
    ),
    dark: PaletteTones(
      background: Color(0xFF161719),
      surface: Color(0xFF202123),
      surfaceLow: Color(0xFF1B1C1F),
      surfaceMid: Color(0xFF2A2C2F),
      surfaceHigh: Color(0xFF303235),
      surfaceHighest: Color(0xFF37393D),
      ink: Color(0xFFE0E3EA),
      muted: Color(0xFFA5A7AB),
      line: Color(0xFF35373A),
      outline: Color(0xFF4B4D51),
      primary: Color(0xFFA6B7D4),
      primaryContainer: Color(0xFF2C3546),
      onPrimaryContainer: Color(0xFFE0E3EA),
    ),
  );

  const AppPalette(
    this.label, {
    required this.accent,
    required this.inversePrimary,
    required this.light,
    required this.dark,
  });

  final String label;

  /// Couleur secondaire (favoris, touches d'accent).
  final Color accent;
  final Color inversePrimary;
  final PaletteTones light;
  final PaletteTones dark;

  PaletteTones tones(Brightness b) => b == Brightness.dark ? dark : light;

  static AppPalette fromName(String? s) => AppPalette.values.firstWhere(
    (p) => p.name == s,
    orElse: () => AppPalette.sage,
  );
}
