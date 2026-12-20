import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/recipe_picker.dart';
import '../../domain/aisles.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/shopping_aggregator.dart';
import '../recipe/recipe_actions.dart';

class ShoppingScreen extends ConsumerStatefulWidget {
  const ShoppingScreen({super.key});
  @override
  ConsumerState<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends ConsumerState<ShoppingScreen> {
  final _add = TextEditingController();
  final _addFocus = FocusNode();

  Future<void> _addManual() async {
    final text = _add.text.trim();
    if (text.isEmpty) return;
    final parsed = parseIngredientLine(text);
    final repo = ref.read(servicesProvider).repo;
    final existing = await repo.loadShopping();
    final item = ShoppingItem(
      name: capitalizeName(parsed.name),
      quantity: parsed.quantity,
      unit: parsed.unit,
      aisle: guessAisle(parsed.name),
      manual: true,
      detail: parsed.note,
    );
    await repo.replaceShopping(mergeIntoList(existing, [item]));
    _add.clear();
    _addFocus.requestFocus();
  }

  String capitalizeName(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Future<void> _fromRecipes() async {
    final picked = await pickRecipes(context, title: 'Ajouter des recettes à la liste');
    if (picked == null || picked.isEmpty || !mounted) return;
    final byId = ref.read(recipeMapProvider);
    final sources = <ShoppingSource>[];
    picked.forEach((id, servings) {
      final r = byId[id];
      if (r == null) return;
      final f = (r.servings != null && servings != null && r.servings! > 0) ? servings / r.servings! : 1.0;
      sources.add(ShoppingSource(r, factor: f));
    });
    await addRecipesToShopping(context, ref, sources);
  }

  Future<void> _copy(List<ShoppingItem> items) async {
    final b = StringBuffer('Liste de courses\n');
    for (final aisle in aisles) {
      final group = items.where((i) => i.aisle == aisle && !i.checked).toList();
      if (group.isEmpty) continue;
      b.writeln('\n$aisle');
      for (final i in group) {
        final q = formatShoppingQuantity(i);
        b.writeln('☐ ${i.name}${q.isEmpty ? '' : ' — $q'}${i.detail == null ? '' : ' ${i.detail}'}');
      }
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (mounted) showMessage(context, 'Liste copiée : collez-la dans un message ou une note.');
  }

  Future<void> _edit(ShoppingItem item) async {
    final name = TextEditingController(text: item.name);
    final qty = TextEditingController(text: formatShoppingQuantity(item));
    var aisle = item.aisle;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Modifier le produit'),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Produit')),
              const SizedBox(height: 12),
              TextField(controller: qty, decoration: const InputDecoration(labelText: 'Quantité', hintText: 'ex. 500 g, 2, 1 boîte')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: aisles.contains(aisle) ? aisle : 'Autres',
                decoration: const InputDecoration(labelText: 'Rayon'),
                items: [for (final a in aisles) DropdownMenuItem(value: a, child: Text(a))],
                onChanged: (v) => setState(() => aisle = v ?? aisle),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final q = parseIngredientLine('${qty.text.trim()} x');
    item
      ..name = name.text.trim().isEmpty ? item.name : name.text.trim()
      ..quantity = qty.text.trim().isEmpty ? null : q.quantity
      ..unit = qty.text.trim().isEmpty ? null : q.unit
      ..aisle = aisle;
    await ref.read(servicesProvider).repo.saveShoppingItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(shoppingProvider);
    final byId = ref.watch(recipeMapProvider);
    final t = Theme.of(context).textTheme;
    final pad = Breakpoints.pagePadding(context);
    final repo = ref.read(servicesProvider).repo;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: async,
          builder: (items) {
            final remaining = items.where((i) => !i.checked).toList();
            final checked = items.where((i) => i.checked).toList();
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: PageWidth(
                  max: 900,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 22, pad, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text('Liste de courses', style: t.headlineLarge)),
                        PopupMenuButton<String>(
                          tooltip: 'Options',
                          onSelected: (v) async {
                            if (v == 'copy') await _copy(items);
                            if (v == 'clearChecked') await repo.deleteShoppingItems(checked);
                            if (v == 'clearAll' && context.mounted) {
                              final ok = await confirm(context, title: 'Vider la liste ?', message: 'Tous les produits seront retirés.', confirmLabel: 'Vider', destructive: true);
                              if (ok) await repo.deleteShoppingItems(items);
                            }
                          },
                          itemBuilder: (c) => [
                            const PopupMenuItem(value: 'copy', child: ListTile(leading: Icon(Icons.copy_rounded), title: Text('Copier la liste'))),
                            PopupMenuItem(enabled: checked.isNotEmpty, value: 'clearChecked', child: const ListTile(leading: Icon(Icons.remove_done_rounded), title: Text('Retirer les produits cochés'))),
                            PopupMenuItem(enabled: items.isNotEmpty, value: 'clearAll', child: const ListTile(leading: Icon(Icons.delete_sweep_outlined), title: Text('Vider la liste'))),
                          ],
                        ),
                      ]),
                      const SizedBox(height: 4),
                      Text(items.isEmpty ? 'Votre liste est vide.' : '${plural(remaining.length, 'produit')} à acheter', style: t.bodyMedium),
                      const SizedBox(height: 18),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _add,
                            focusNode: _addFocus,
                            onSubmitted: (_) => _addManual(),
                            decoration: InputDecoration(
                              hintText: 'Ajouter un produit (ex. 1 kg de pommes)',
                              prefixIcon: const Icon(Icons.add_rounded),
                              suffixIcon: IconButton(tooltip: 'Ajouter', icon: const Icon(Icons.keyboard_return_rounded), onPressed: _addManual),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        OutlinedButton.icon(onPressed: _fromRecipes, icon: const Icon(Icons.menu_book_outlined, size: 19), label: const Text('Depuis des recettes')),
                      ]),
                    ]),
                  ),
                ),
              ),
              if (items.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.shopping_basket_outlined,
                    title: 'Rien à acheter pour l\'instant',
                    message: 'Ajoutez des produits à la main, depuis une recette ou depuis votre planning de la semaine.',
                  ),
                ),
              for (final aisle in aisles)
                if (remaining.any((i) => i.aisle == aisle))
                  _group(context, aisle, remaining.where((i) => i.aisle == aisle).toList(), byId),
              if (checked.isNotEmpty) _group(context, 'Dans le panier', checked, byId, muted: true),
              const SliverToBoxAdapter(child: SizedBox(height: 60)),
            ]);
          },
        ),
      ),
    );
  }

  Widget _group(BuildContext context, String title, List<ShoppingItem> items, Map<String, Recipe> byId, {bool muted = false}) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final repo = ref.read(servicesProvider).repo;
    return CenteredSliver(
      max: 900,
      bottom: 8,
      sliver: SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(title.toUpperCase(), style: t.labelSmall?.copyWith(color: muted ? null : scheme.primary))),
            Container(
              decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: scheme.outlineVariant)),
              child: Column(children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: scheme.outlineVariant),
                  Dismissible(
                    key: ValueKey(items[i].id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      color: MijoteColors.danger.withValues(alpha: 0.12),
                      child: const Icon(Icons.delete_outline_rounded, color: MijoteColors.danger),
                    ),
                    onDismissed: (_) => repo.deleteShoppingItems([items[i]]),
                    child: _ItemTile(
                      item: items[i],
                      recipes: items[i].sourceRecipeIds.map((id) => byId[id]?.title).whereType<String>().toList(),
                      onToggle: () => repo.saveShoppingItem(items[i]..checked = !items[i].checked),
                      onEdit: () => _edit(items[i]),
                      onDelete: () => repo.deleteShoppingItems([items[i]]),
                    ),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.recipes, required this.onToggle, required this.onEdit, required this.onDelete});
  final ShoppingItem item;
  final List<String> recipes;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final q = formatShoppingQuantity(item);
    return InkWell(
      onTap: onToggle,
      onLongPress: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
        child: Row(children: [
          Checkbox(value: item.checked, onChanged: (_) => onToggle()),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: item.name, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  if (q.isNotEmpty) TextSpan(text: '  $q', style: t.bodyLarge?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
                  if (item.detail != null) TextSpan(text: '  ${item.detail}', style: t.bodySmall),
                ]),
                style: TextStyle(decoration: item.checked ? TextDecoration.lineThrough : null, color: item.checked ? scheme.onSurfaceVariant : null),
              ),
              if (recipes.isNotEmpty)
                Text(recipes.join(' · '), style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          IconButton(tooltip: 'Modifier', icon: Icon(Icons.edit_outlined, size: 19, color: scheme.onSurfaceVariant), onPressed: onEdit),
          IconButton(tooltip: 'Supprimer', icon: Icon(Icons.close_rounded, size: 19, color: scheme.onSurfaceVariant), onPressed: onDelete),
        ]),
      ),
    );
  }
}
