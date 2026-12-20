import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../domain/models.dart';
import 'collection_dialogs.dart';
import 'settings_widgets.dart';

const _categoryIconKeys = [
  'entree', 'plat', 'dessert', 'breakfast', 'aperitif', 'side', 'sauce', 'drink', 'pastry', 'veggie',
  'restaurant', 'burger', 'ramen', 'fish', 'egg', 'pizza', 'cookie', 'grill', 'cake', 'tea', 'kebab',
];

Future<(String, String)?> _categoryDialog(BuildContext context, {Category? existing}) {
  final name = TextEditingController(text: existing?.name ?? '');
  var icon = existing?.icon ?? 'restaurant';
  return showDialog<(String, String)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(existing == null ? 'Nouvelle catégorie' : 'Modifier la catégorie'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Nom', hintText: 'ex. Soupes')),
            const SizedBox(height: 16),
            Text('Icône', style: Theme.of(c).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in _categoryIconKeys)
                ChoiceChip(
                  showCheckmark: false,
                  label: Icon(iconFor(k), size: 20),
                  selected: icon == k,
                  onSelected: (_) => setState(() => icon = k),
                ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              Navigator.pop(c, (name.text.trim(), icon));
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}

/// Gestion des catégories : ajout, renommage, icône, ordre, suppression.
class CategoriesSection extends ConsumerWidget {
  const CategoriesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final recipes = ref.watch(recipesProvider).value ?? const <Recipe>[];
    final repo = ref.read(servicesProvider).repo;
    int countFor(String id) => recipes.where((r) => r.categoryIds.contains(id)).length;

    return SettingsCard(
      title: 'Catégories',
      subtitle: 'Faites glisser pour changer l\'ordre d\'affichage sur l\'accueil.',
      trailing: FilledButton.tonalIcon(
        onPressed: () async {
          final r = await _categoryDialog(context);
          if (r == null) return;
          await repo.saveCategory(Category(name: r.$1, icon: r.$2, position: cats.length));
        },
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Ajouter'),
      ),
      children: [
        if (cats.isEmpty) const HelpText('Aucune catégorie. Ajoutez-en pour classer vos recettes.'),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: cats.length,
          onReorderItem: (oldIndex, newIndex) async {
            final list = [...cats];
            final item = list.removeAt(oldIndex);
            list.insert(newIndex, item);
            await repo.reorderCategories(list);
          },
          itemBuilder: (c, i) {
            final cat = cats[i];
            final n = countFor(cat.id);
            return ListTile(
              key: ValueKey(cat.id),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: tintFor(context, cat.id), child: Icon(iconFor(cat.icon), size: 20)),
              title: Text(cat.name),
              subtitle: Text(n == 0 ? 'Aucune recette' : plural(n, 'recette')),
              onTap: () => context.go('/recettes?categorie=${cat.id}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Modifier',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () async {
                    final r = await _categoryDialog(context, existing: cat);
                    if (r == null) return;
                    cat
                      ..name = r.$1
                      ..icon = r.$2;
                    await repo.saveCategory(cat);
                  },
                ),
                IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  onPressed: () async {
                    final ok = await confirm(context,
                        title: 'Supprimer « ${cat.name} » ?',
                        message: n == 0
                            ? 'La catégorie sera retirée.'
                            : 'Les ${plural(n, 'recette')} de cette catégorie sont conservées : elles n\'y seront simplement plus rangées.',
                        confirmLabel: 'Supprimer',
                        destructive: true);
                    if (ok) await repo.deleteCategory(cat.id);
                  },
                ),
                ReorderableDragStartListener(
                  index: i,
                  child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_indicator_rounded)),
                ),
              ]),
            );
          },
        ),
      ],
    );
  }
}

/// Gestion des étiquettes.
class TagsSection extends ConsumerWidget {
  const TagsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = [...(ref.watch(tagsProvider).value ?? const <Tag>[])]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final recipes = ref.watch(recipesProvider).value ?? const <Recipe>[];
    final repo = ref.read(servicesProvider).repo;
    int countFor(String id) => recipes.where((r) => r.tagIds.contains(id)).length;

    return SettingsCard(
      title: 'Étiquettes',
      subtitle: 'Les étiquettes (Poulet, Rapide, Épicé…) affinent la recherche. Touchez une étiquette pour la modifier.',
      trailing: FilledButton.tonalIcon(
        onPressed: () async {
          final name = await promptText(context, title: 'Nouvelle étiquette', hint: 'ex. Sans gluten');
          if (name != null && name.trim().isNotEmpty) await repo.ensureTag(name.trim());
        },
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Ajouter'),
      ),
      children: [
        if (tags.isEmpty) const HelpText('Aucune étiquette.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final tag in tags)
            InputChip(
              label: Text('${tag.name}  ·  ${countFor(tag.id)}'),
              onPressed: () async {
                final name = await promptText(context, title: 'Renommer l\'étiquette', initial: tag.name);
                if (name == null || name.trim().isEmpty) return;
                tag.name = name.trim();
                await repo.saveTag(tag);
              },
              deleteButtonTooltipMessage: 'Supprimer',
              onDeleted: () async {
                final n = countFor(tag.id);
                final ok = await confirm(context,
                    title: 'Supprimer « ${tag.name} » ?',
                    message: n == 0 ? 'L\'étiquette sera retirée.' : 'Elle sera retirée de ${plural(n, 'recette')}. Les recettes sont conservées.',
                    confirmLabel: 'Supprimer',
                    destructive: true);
                if (ok) await repo.deleteTag(tag.id);
              },
            ),
        ]),
      ],
    );
  }
}

/// Gestion des collections personnalisées.
class CollectionsSection extends ConsumerWidget {
  const CollectionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cols = ref.watch(collectionsProvider).value ?? const <RecipeCollection>[];
    final byId = ref.watch(recipeMapProvider);
    final repo = ref.read(servicesProvider).repo;

    return SettingsCard(
      title: 'Collections',
      subtitle: 'Regroupez vos recettes à votre façon : « Recettes rapides », « Pour recevoir », « À tester »…',
      trailing: FilledButton.tonalIcon(
        onPressed: () => editCollectionDialog(context, ref),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Créer'),
      ),
      children: [
        if (cols.isEmpty) const HelpText('Aucune collection pour l\'instant.'),
        for (final col in cols)
          Builder(builder: (context) {
            final n = col.recipeIds.where(byId.containsKey).length;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: tintFor(context, col.id), child: Icon(iconFor(col.icon), size: 20)),
              title: Text(col.name),
              subtitle: Text([n == 0 ? 'Vide' : plural(n, 'recette'), if ((col.description ?? '').isNotEmpty) col.description!].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => context.go('/collection/${col.id}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Modifier',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => editCollectionDialog(context, ref, col),
                ),
                IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  onPressed: () async {
                    final ok = await confirm(context,
                        title: 'Supprimer la collection « ${col.name} » ?',
                        message: 'Les recettes qu\'elle contient ne sont pas supprimées.',
                        confirmLabel: 'Supprimer',
                        destructive: true);
                    if (ok) await repo.deleteCollection(col.id);
                  },
                ),
              ]),
            );
          }),
      ],
    );
  }
}
