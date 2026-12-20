import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../core/widgets/recipe_card.dart';
import '../../domain/models.dart';
import '../settings/collection_dialogs.dart';

class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cols = ref.watch(collectionsProvider);
    final byId = ref.watch(recipeMapProvider);
    final pad = Breakpoints.pagePadding(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: cols,
          builder: (list) {
            final col = list.where((c) => c.id == id).firstOrNull;
            if (col == null) {
              return EmptyState(
                icon: Icons.bookmark_remove_rounded,
                title: 'Collection introuvable',
                message: 'Elle a peut-être été supprimée.',
                actions: [FilledButton(onPressed: () => context.go('/recettes'), child: const Text('Mes recettes'))],
              );
            }
            final recipes = col.recipeIds.map((i) => byId[i]).whereType<Recipe>().toList();
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: PageWidth(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 16, pad, 20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (Navigator.of(context).canPop() || Breakpoints.isCompact(context))
                        IconButton(
                          tooltip: 'Retour',
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => context.canPop() ? context.pop() : context.go('/recettes'),
                        ),
                      const SizedBox(height: 6),
                      Row(children: [
                        CircleAvatar(radius: 24, backgroundColor: tintFor(context, col.id), child: Icon(iconFor(col.icon))),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(col.name, style: t.headlineLarge),
                            Text(plural(recipes.length, 'recette'), style: t.bodySmall),
                          ]),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Options',
                          onSelected: (v) async {
                            if (v == 'edit') await editCollectionDialog(context, ref, col);
                            if (v == 'delete' && context.mounted) {
                              final ok = await confirm(context,
                                  title: 'Supprimer « ${col.name} » ?',
                                  message: 'Les recettes ne sont pas supprimées, seulement la collection.',
                                  confirmLabel: 'Supprimer',
                                  destructive: true);
                              if (ok) {
                                await ref.read(servicesProvider).repo.deleteCollection(col.id);
                                if (context.mounted) context.go('/recettes');
                              }
                            }
                          },
                          itemBuilder: (c) => const [
                            PopupMenuItem(value: 'edit', child: Text('Renommer / modifier')),
                            PopupMenuItem(value: 'delete', child: Text('Supprimer la collection')),
                          ],
                        ),
                      ]),
                      if (col.description != null && col.description!.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(col.description!, style: t.bodyLarge),
                      ],
                    ]),
                  ),
                ),
              ),
              if (recipes.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.bookmark_add_outlined,
                    title: 'Collection vide',
                    message: 'Ouvrez une recette puis choisissez « Ajouter à une collection ».',
                  ),
                )
              else
                CenteredSliver(sliver: RecipeGrid(recipes: recipes)),
            ]);
          },
        ),
      ),
    );
  }
}
