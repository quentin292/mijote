import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../domain/models.dart';
import 'recipe_editor.dart';

class RecipeEditorScreen extends ConsumerWidget {
  const RecipeEditorScreen.create({super.key}) : id = null;
  const RecipeEditorScreen.edit({super.key, required String this.id});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void close() => context.canPop() ? context.pop() : context.go(id == null ? '/recettes' : '/recette/$id');
    final appBar = AppBar(
      title: Text(id == null ? 'Nouvelle recette' : 'Modifier la recette'),
      leading: IconButton(tooltip: 'Fermer', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).maybePop()),
    );
    if (id == null) {
      return Scaffold(
        appBar: appBar,
        body: RecipeEditor(
          initial: Recipe(extractionStatus: ExtractionStatus.manual),
          onSaved: (r) => context.go('/recette/${r.id}'),
          onCancel: close,
        ),
      );
    }
    final async = ref.watch(recipeProvider(id!));
    return Scaffold(
      appBar: appBar,
      body: switch (async) {
        AsyncData(:final value) when value != null => RecipeEditor(
            key: ValueKey(value.id),
            initial: value,
            isNew: false,
            onSaved: (r) {
              showMessage(context, 'Recette enregistrée.');
              close();
            },
            onCancel: close,
          ),
        AsyncError(:final error) => EmptyState(icon: Icons.error_outline_rounded, title: 'Erreur', message: '$error'),
        AsyncData() => const EmptyState(icon: Icons.no_meals_rounded, title: 'Recette introuvable', message: 'Elle a peut-être été supprimée.'),
        _ => const Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      },
    );
  }
}
