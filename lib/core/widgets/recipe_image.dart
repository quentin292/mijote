import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/models.dart';
import 'icons.dart';

/// Photo gardée par le navigateur (page web), où il n'y a pas de fichier.
final _webPhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>(
    (ref, name) => ref.watch(servicesProvider).images.read(name));

/// Photo d'une recette (fichier local) ou illustration sobre si absente.
class RecipeImage extends ConsumerWidget {
  const RecipeImage({super.key, required this.recipe, this.fit = BoxFit.cover, this.iconSize = 40, this.cacheWidth});
  final Recipe recipe;
  final BoxFit fit;
  final double iconSize;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = recipe.imageFile;
    if (name != null) {
      final ImageProvider source;
      if (kIsWeb) {
        final bytes = ref.watch(_webPhotoProvider(name)).value;
        if (bytes == null) return RecipePlaceholder(recipe: recipe, iconSize: iconSize);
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
        errorBuilder: (_, _, _) => RecipePlaceholder(recipe: recipe, iconSize: iconSize),
      );
    }
    return RecipePlaceholder(recipe: recipe, iconSize: iconSize);
  }
}

class RecipePlaceholder extends StatelessWidget {
  const RecipePlaceholder({super.key, required this.recipe, this.iconSize = 40});
  final Recipe recipe;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tint = tintFor(context, recipe.id);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint, Color.lerp(tint, scheme.surfaceContainerHigh, 0.6)!],
        ),
      ),
      child: Center(
        child: Icon(Icons.restaurant_rounded, size: iconSize, color: scheme.onSurfaceVariant.withValues(alpha: 0.45)),
      ),
    );
  }
}

/// Image d'un fichier choisi (aperçu dans l'éditeur).
Widget fileImage(File f, {BoxFit fit = BoxFit.cover}) => Image.file(f, fit: fit, gaplessPlayback: true);
