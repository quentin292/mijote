import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/dish_drawing.dart';
import '../../domain/models.dart';
import 'dish_drawing_view.dart';
import 'icons.dart';

/// Photo gardée par le navigateur (page web), où il n'y a pas de fichier.
final _webPhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>(
    (ref, name) => ref.watch(servicesProvider).images.read(name));

/// Photo d'une recette (fichier local) ou dessin du plat si absente.
class RecipeImage extends ConsumerWidget {
  const RecipeImage({super.key, required this.recipe, this.fit = BoxFit.cover, this.cacheWidth});
  final Recipe recipe;
  final BoxFit fit;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = recipe.imageFile;
    if (name != null) {
      final ImageProvider source;
      if (kIsWeb) {
        final photo = ref.watch(_webPhotoProvider(name));
        final bytes = photo.value;
        // Fond uni pendant la lecture : le dessin ne doit pas clignoter avant la photo.
        if (bytes == null) return photo.isLoading ? ColoredBox(color: tintFor(context, recipe.id)) : RecipePlaceholder(recipe: recipe);
        source = MemoryImage(bytes);
      } else {
        source = FileImage(ref.watch(servicesProvider).images.file(name));
      }
      return Image(
        image: ResizeImage.resizeIfNeeded(cacheWidth, null, source),
        fit: fit,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, sync) => sync
            ? child
            : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 280), child: child),
        errorBuilder: (_, _, _) => RecipePlaceholder(recipe: recipe),
      );
    }
    return RecipePlaceholder(recipe: recipe);
  }
}

class RecipePlaceholder extends StatelessWidget {
  const RecipePlaceholder({super.key, required this.recipe});
  final Recipe recipe;

  @override
  Widget build(BuildContext context) => DishDrawingView(drawing: drawingFor(recipe), seed: recipe.id);
}

/// Image d'un fichier choisi (aperçu dans l'éditeur).
Widget fileImage(File f, {BoxFit fit = BoxFit.cover}) => Image.file(f, fit: fit, gaplessPlayback: true);
