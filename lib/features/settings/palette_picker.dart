import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';

/// Choix de la palette : une vignette par palette, dans le mode affiché.
class PalettePicker extends StatelessWidget {
  const PalettePicker({
    super.key,
    required this.selected,
    required this.onSelected,
  });
  final AppPalette selected;
  final ValueChanged<AppPalette> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      for (final p in AppPalette.values)
        _Swatch(
          palette: p,
          selected: p == selected,
          onTap: () => onSelected(p),
        ),
    ],
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.palette,
    required this.selected,
    required this.onTap,
  });
  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = palette.tones(theme.brightness);
    Widget dot(Color color) => Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: 'Palette ${palette.label}',
      excludeSemantics: true,
      child: Material(
        color: tones.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(
            color: selected ? tones.primary : tones.line,
            width: selected ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 132,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      dot(tones.primary),
                      const SizedBox(width: 6),
                      dot(palette.accent),
                      const SizedBox(width: 6),
                      dot(tones.surfaceHighest),
                      const Spacer(),
                      if (selected)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: tones.primary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    palette.label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: tones.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
