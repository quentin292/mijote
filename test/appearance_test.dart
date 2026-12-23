import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/core/theme/app_palette.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/features/settings/palette_picker.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final palette in AppPalette.values) {
    for (final b in Brightness.values) {
      test('palette ${palette.label} (${b.name}) : textes lisibles', () {
        final theme = buildTheme(b, palette);
        final s = theme.colorScheme;
        final bg = theme.scaffoldBackgroundColor;
        final pairs = {
          'texte sur fond': (s.onSurface, bg),
          'texte sur carte': (s.onSurface, s.surface),
          'texte discret sur fond': (s.onSurfaceVariant, bg),
          'texte discret sur carte': (s.onSurfaceVariant, s.surface),
          'bouton principal': (s.onPrimary, s.primary),
          'pastille': (s.onPrimaryContainer, s.primaryContainer),
          'lien sur carte': (s.primary, s.surface),
        };
        pairs.forEach((name, p) {
          expect(
            _contrast(p.$1, p.$2),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        });
      });
    }
  }

  test('réglage absent ou inconnu : palette Sauge', () {
    expect(AppPalette.fromName(null), AppPalette.sage);
    expect(AppPalette.fromName('inconnue'), AppPalette.sage);
    expect(AppPalette.fromName('ocean'), AppPalette.ocean);
  });

  test('la palette vient du réglage ui.palette', () async {
    final c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => Stream.value({'ui.palette': 'plum'}),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(paletteProvider, (_, _) {});
    await c.read(settingsProvider.future);
    expect(c.read(paletteProvider), AppPalette.plum);
  });

  testWidgets('choisir une palette', (tester) async {
    AppPalette? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: PalettePicker(
            selected: AppPalette.sage,
            onSelected: (p) => picked = p,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Océan'));
    expect(picked, AppPalette.ocean);
  });
}
