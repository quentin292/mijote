import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../core/widgets/recipe_card.dart';
import '../../domain/models.dart';
import '../../domain/search.dart';

/// Bibliothèque : toutes les recettes, avec recherche, filtres et tri.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.initialQuery, this.initialCategory, this.initialTag, this.favorites = false});
  final String? initialQuery;
  final String? initialCategory;
  final String? initialTag;
  final bool favorites;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  late SearchFilters _f;
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _f = _fromWidget();
    _ctrl = TextEditingController(text: _f.text);
  }

  SearchFilters _fromWidget() => SearchFilters(
        text: widget.initialQuery ?? '',
        categoryIds: {if (widget.initialCategory != null) widget.initialCategory!},
        tagIds: {if (widget.initialTag != null) widget.initialTag!},
        favoritesOnly: widget.favorites,
        sort: (widget.initialQuery ?? '').isNotEmpty ? SortMode.relevance : SortMode.recent,
      );

  @override
  void didUpdateWidget(covariant LibraryScreen old) {
    super.didUpdateWidget(old);
    if (old.initialQuery != widget.initialQuery || old.initialCategory != widget.initialCategory ||
        old.favorites != widget.favorites || old.initialTag != widget.initialTag) {
      setState(() {
        _f = _fromWidget();
        _ctrl.text = _f.text;
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _update(void Function(SearchFilters f) change) => setState(() => change(_f));

  @override
  Widget build(BuildContext context) {
    final recipes = ref.watch(recipesProvider);
    final ctx = ref.watch(searchContextProvider);
    final cats = ref.watch(categoriesProvider).value ?? const [];
    final pad = Breakpoints.pagePadding(context);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      floatingActionButton: Breakpoints.isCompact(context)
          ? FloatingActionButton(
              tooltip: 'Ajouter une recette',
              onPressed: () => context.push('/importer'),
              child: const Icon(Icons.add_rounded),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: recipes,
          builder: (all) {
            final results = searchRecipes(all, _f, ctx);
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: PageWidth(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(_f.favoritesOnly ? 'Mes favoris' : 'Mes recettes', style: t.headlineLarge)),
                        if (!Breakpoints.isCompact(context)) ...[
                          OutlinedButton.icon(
                            onPressed: () => context.push('/nouvelle'),
                            icon: const Icon(Icons.edit_outlined, size: 19),
                            label: const Text('Écrire une recette'),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 16),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _ctrl,
                            onChanged: (v) => _update((f) {
                              f.text = v;
                              if (v.isNotEmpty) f.sort = SortMode.relevance;
                            }),
                            decoration: InputDecoration(
                              hintText: 'Nom, ingrédient, tag, source…',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _ctrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Effacer',
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () {
                                        _ctrl.clear();
                                        _update((f) => f.text = '');
                                      },
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Badge(
                          isLabelVisible: _f.activeCount - _f.categoryIds.length - (_f.favoritesOnly ? 1 : 0) > 0,
                          label: Text('${_f.activeCount - _f.categoryIds.length - (_f.favoritesOnly ? 1 : 0)}'),
                          child: IconButton.outlined(
                            tooltip: 'Filtres',
                            style: IconButton.styleFrom(minimumSize: const Size(50, 50), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                            onPressed: () => _openFilters(context),
                            icon: const Icon(Icons.tune_rounded),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _SortMenu(value: _f.sort, onChanged: (s) => _update((f) => f.sort = s)),
                      ]),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 42,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          _chip('Toutes', _f.categoryIds.isEmpty && !_f.favoritesOnly, () => _update((f) {
                                f.categoryIds.clear();
                                f.favoritesOnly = false;
                              })),
                          _chip('Favoris', _f.favoritesOnly, () => _update((f) => f.favoritesOnly = !f.favoritesOnly), icon: Icons.favorite_rounded),
                          for (final c in cats)
                            _chip(c.name, _f.categoryIds.contains(c.id), () => _update((f) {
                                  f.categoryIds.contains(c.id) ? f.categoryIds.remove(c.id) : f.categoryIds.add(c.id);
                                }), icon: iconFor(c.icon)),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      _ActiveFilters(filters: _f, onChanged: () => setState(() {})),
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 14),
                        child: Text(plural(results.length, 'recette'), style: t.bodySmall),
                      ),
                    ]),
                  ),
                ),
              ),
              if (all.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.menu_book_rounded,
                    title: 'Votre carnet est vide',
                    message: 'Importez une recette depuis un lien ou écrivez la vôtre.',
                    actions: [
                      FilledButton.icon(onPressed: () => context.push('/importer'), icon: const Icon(Icons.add_link_rounded), label: const Text('Importer')),
                      OutlinedButton(onPressed: () => context.push('/nouvelle'), child: const Text('Écrire une recette')),
                    ],
                  ),
                )
              else if (results.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Aucune recette ne correspond',
                    message: 'Essayez d\'autres mots ou retirez des filtres.',
                    actions: [
                      OutlinedButton(
                        onPressed: () => setState(() {
                          _f = SearchFilters();
                          _ctrl.clear();
                        }),
                        child: const Text('Réinitialiser'),
                      ),
                    ],
                  ),
                )
              else
                CenteredSliver(sliver: RecipeGrid(recipes: results.map((r) => r.recipe).toList())),
            ]);
          },
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          selected: selected,
          onSelected: (_) => onTap(),
          avatar: icon == null ? null : Icon(icon, size: 17),
          label: Text(label),
        ),
      );

  Future<void> _openFilters(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (c) => FilterSheet(filters: _f, onChanged: () => setState(() {})),
    );
    setState(() {});
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.value, required this.onChanged});
  final SortMode value;
  final ValueChanged<SortMode> onChanged;
  static const labels = {
    SortMode.relevance: 'Pertinence',
    SortMode.recent: 'Plus récentes',
    SortMode.alphabetical: 'Alphabétique',
    SortMode.rating: 'Mieux notées',
    SortMode.quickest: 'Plus rapides',
  };
  @override
  Widget build(BuildContext context) => PopupMenuButton<SortMode>(
        tooltip: 'Trier',
        initialValue: value,
        onSelected: onChanged,
        itemBuilder: (c) => [
          for (final e in labels.entries)
            PopupMenuItem(value: e.key, child: Row(children: [
              SizedBox(width: 28, child: e.key == value ? const Icon(Icons.check_rounded, size: 18) : null),
              Text(e.value),
            ])),
        ],
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.sort_rounded, size: 20),
            if (!Breakpoints.isCompact(context)) ...[const SizedBox(width: 8), Text(labels[value]!)],
          ]),
        ),
      );
}

class _ActiveFilters extends ConsumerWidget {
  const _ActiveFilters({required this.filters, required this.onChanged});
  final SearchFilters filters;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = {for (final t in ref.watch(tagsProvider).value ?? const <Tag>[]) t.id: t.name};
    final cols = {for (final c in ref.watch(collectionsProvider).value ?? const <RecipeCollection>[]) c.id: c.name};
    final chips = <Widget>[];
    void add(String label, VoidCallback remove) => chips.add(InputChip(
          label: Text(label),
          onDeleted: () {
            remove();
            onChanged();
          },
          deleteIcon: const Icon(Icons.close_rounded, size: 16),
        ));
    for (final t in filters.tagIds) {
      add('#${tags[t] ?? t}', () => filters.tagIds.remove(t));
    }
    if (filters.collectionId != null) add('Collection : ${cols[filters.collectionId] ?? ''}', () => filters.collectionId = null);
    if (filters.maxTotalMinutes != null) add('≤ ${filters.maxTotalMinutes} min', () => filters.maxTotalMinutes = null);
    if (filters.difficulty != null) add(Difficulty.fromValue(filters.difficulty)!.label, () => filters.difficulty = null);
    if (filters.minRating != null) add('${filters.minRating}★ et plus', () => filters.minRating = null);
    if (filters.cookedOnly) add('Déjà cuisinées', () => filters.cookedOnly = false);
    if (filters.addedWithinDays != null) add('Ajoutées depuis ${filters.addedWithinDays} j', () => filters.addedWithinDays = null);
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: chips);
  }
}

/// Panneau de filtres avancés.
class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({super.key, required this.filters, required this.onChanged});
  final SearchFilters filters;
  final VoidCallback onChanged;
  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<FilterSheet> {
  SearchFilters get f => widget.filters;
  void _set(VoidCallback c) {
    setState(c);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final tags = ref.watch(tagsProvider).value ?? const [];
    final cols = ref.watch(collectionsProvider).value ?? const [];
    Widget title(String s) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 10), child: Text(s, style: t.titleSmall));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (c, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(24, 0, 24, 32), children: [
        Row(children: [
          Expanded(child: Text('Filtres', style: t.headlineSmall)),
          TextButton(
            onPressed: () => _set(() {
              f.tagIds.clear();
              f.collectionId = null;
              f.maxTotalMinutes = null;
              f.difficulty = null;
              f.minRating = null;
              f.cookedOnly = false;
              f.addedWithinDays = null;
            }),
            child: const Text('Tout effacer'),
          ),
        ]),
        title('Temps total'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in [15, 30, 45, 60, 90])
            ChoiceChip(
              label: Text('≤ ${formatMinutes(m)}'),
              selected: f.maxTotalMinutes == m,
              onSelected: (s) => _set(() => f.maxTotalMinutes = s ? m : null),
            ),
        ]),
        title('Difficulté'),
        Wrap(spacing: 8, children: [
          for (final d in Difficulty.values)
            ChoiceChip(label: Text(d.label), selected: f.difficulty == d.value, onSelected: (s) => _set(() => f.difficulty = s ? d.value : null)),
        ]),
        title('Ma note'),
        Wrap(spacing: 8, children: [
          for (final n in [3, 4, 5])
            ChoiceChip(label: Text('$n★ et plus'), selected: f.minRating == n, onSelected: (s) => _set(() => f.minRating = s ? n : null)),
        ]),
        title('Historique'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilterChip(label: const Text('Déjà cuisinées'), selected: f.cookedOnly, onSelected: (s) => _set(() => f.cookedOnly = s)),
          for (final d in [7, 30, 90])
            ChoiceChip(
              label: Text('Ajoutées depuis $d jours'),
              selected: f.addedWithinDays == d,
              onSelected: (s) => _set(() => f.addedWithinDays = s ? d : null),
            ),
        ]),
        if (cols.isNotEmpty) ...[
          title('Collection'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in cols)
              ChoiceChip(label: Text(c.name), selected: f.collectionId == c.id, onSelected: (s) => _set(() => f.collectionId = s ? c.id : null)),
          ]),
        ],
        if (tags.isNotEmpty) ...[
          title('Tags'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final tg in tags)
              FilterChip(
                label: Text(tg.name),
                selected: f.tagIds.contains(tg.id),
                onSelected: (s) => _set(() => s ? f.tagIds.add(tg.id) : f.tagIds.remove(tg.id)),
              ),
          ]),
        ],
        const SizedBox(height: 24),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Afficher les recettes')),
      ]),
    );
  }
}
