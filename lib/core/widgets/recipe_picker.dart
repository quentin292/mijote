import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/models.dart';
import '../../domain/search.dart';
import 'recipe_image.dart';

/// Sélecteur de recettes (une ou plusieurs), avec recherche et portions.
/// Renvoie recetteId → nombre de personnes (null si non applicable).
Future<Map<String, int?>?> pickRecipes(BuildContext context, {bool multiple = true, String title = 'Choisir des recettes', String confirm = 'Ajouter'}) {
  return showDialog<Map<String, int?>>(
    context: context,
    builder: (c) => _PickerDialog(multiple: multiple, title: title, confirm: confirm),
  );
}

class _PickerDialog extends ConsumerStatefulWidget {
  const _PickerDialog({required this.multiple, required this.title, required this.confirm});
  final bool multiple;
  final String title;
  final String confirm;
  @override
  ConsumerState<_PickerDialog> createState() => _PickerDialogState();
}

class _PickerDialogState extends ConsumerState<_PickerDialog> {
  String _q = '';
  final Map<String, int?> _selected = {};

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(recipesProvider).value ?? const <Recipe>[];
    final ctx = ref.watch(searchContextProvider);
    final list = searchRecipes(all, SearchFilters(text: _q, sort: _q.isEmpty ? SortMode.alphabetical : SortMode.relevance), ctx)
        .map((r) => r.recipe)
        .toList();
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.85),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
            child: Row(children: [
              Expanded(child: Text(widget.title, style: t.headlineSmall)),
              IconButton(tooltip: 'Fermer', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(hintText: 'Rechercher…', prefixIcon: Icon(Icons.search_rounded), isDense: true),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text(all.isEmpty ? 'Aucune recette dans votre carnet.' : 'Aucun résultat.', style: t.bodyMedium))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: list.length,
                    itemBuilder: (c, i) {
                      final r = list[i];
                      final sel = _selected.containsKey(r.id);
                      return ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(width: 48, height: 48, child: RecipeImage(recipe: r, iconSize: 18, cacheWidth: 140)),
                        ),
                        title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: sel && widget.multiple && r.servings != null
                            ? Row(children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Moins',
                                  icon: const Icon(Icons.remove_rounded, size: 18),
                                  onPressed: (_selected[r.id] ?? 1) > 1 ? () => setState(() => _selected[r.id] = (_selected[r.id] ?? r.servings!) - 1) : null,
                                ),
                                Text('${_selected[r.id]} pers.'),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Plus',
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  onPressed: () => setState(() => _selected[r.id] = (_selected[r.id] ?? r.servings!) + 1),
                                ),
                              ])
                            : (r.servings != null ? Text('${r.servings} personnes') : null),
                        trailing: widget.multiple
                            ? Checkbox(value: sel, onChanged: (_) => _toggle(r))
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          if (widget.multiple) {
                            _toggle(r);
                          } else {
                            Navigator.pop(context, {r.id: r.servings});
                          }
                        },
                      );
                    },
                  ),
          ),
          if (widget.multiple)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(children: [
                Text('${_selected.length} sélectionnée${_selected.length > 1 ? 's' : ''}', style: t.bodyMedium),
                const Spacer(),
                FilledButton(onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected), child: Text(widget.confirm)),
              ]),
            ),
        ]),
      ),
    );
  }

  void _toggle(Recipe r) => setState(() => _selected.containsKey(r.id) ? _selected.remove(r.id) : _selected[r.id] = r.servings);
}
