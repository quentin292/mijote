import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/dish_drawing.dart';

/// Fonds des dessins : francs mais assez doux pour rester à côté des photos.
const _backgrounds = [
  Color(0xFFF6C9A8), Color(0xFFBFDDB9), Color(0xFFF7DE9C), Color(0xFFF3BDB5),
  Color(0xFFB9DAE3), Color(0xFFD6C8E8), Color(0xFFCFE0A6), Color(0xFFF2C6D4),
];

/// Dessin 2D d'un plat : une assiette claire sur un fond coloré, le plat au
/// centre et quelques ingrédients autour.
class DishDrawingView extends StatelessWidget {
  const DishDrawingView({super.key, required this.drawing, required this.seed});
  final DishDrawing drawing;

  /// Donne toujours la même couleur à la même recette.
  final String seed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = _backgrounds[seed.codeUnits.fold<int>(0, (a, b) => a + b) % _backgrounds.length];
    final color = dark ? Color.lerp(base, Colors.black, 0.35)! : base;
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : 160.0;
      final h = box.maxHeight.isFinite ? box.maxHeight : w * 0.75;
      final side = math.min(w, h);
      // Trop petit pour les ingrédients : le plat seul reste lisible.
      final small = side < 70;
      final plate = side * 0.8;
      final food = side * (small ? 0.62 : 0.52);
      final extra = side * 0.23;
      final dx = math.min(w / 2 - extra * 0.6, side * 0.55);
      // Le coin en haut à droite est pris par le cœur des favoris.
      final spots = [Offset(-dx, side * 0.3), Offset(dx, side * 0.3), Offset(-dx, -side * 0.28)];
      Widget at(Offset o, double size, Widget child) =>
          Positioned(left: w / 2 + o.dx - size / 2, top: h / 2 + o.dy - size / 2, width: size, height: size, child: child);
      return ColoredBox(
        color: color,
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          at(
            Offset.zero,
            plate,
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: dark ? 0.75 : 0.85),
                border: Border.all(color: Color.lerp(base, Colors.white, 0.45)!, width: side * 0.035),
              ),
            ),
          ),
          at(Offset.zero, food, DrawingImage(drawing.main)),
          if (!small)
            for (final (i, s) in drawing.sides.take(spots.length).indexed)
              at(spots[i], extra, Transform.rotate(angle: const [-0.2, 0.18, -0.12][i], child: DrawingImage(s))),
        ]),
      );
    });
  }
}

class DrawingImage extends StatelessWidget {
  const DrawingImage(this.name, {super.key});
  final String name;

  static ImageProvider provider(String name) => AssetImage('assets/dessins/$name.webp');

  @override
  Widget build(BuildContext context) =>
      Image(image: provider(name), filterQuality: FilterQuality.medium, gaplessPlayback: true, excludeFromSemantics: true);
}
