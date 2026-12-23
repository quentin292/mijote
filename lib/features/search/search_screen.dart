import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/utils/text.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/recipe_card.dart';
import '../../core/widgets/recipe_image.dart';
import '../../domain/search.dart';
import '../assistant/question_dialog.dart';

/// « Que cuisiner ? » : recherche par ingrédients disponibles ou par phrase.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  bool _natural = false;
  final List<String> _have = [];
  final _ingCtrl = TextEditingController();
  final _ingFocus = FocusNode();
  late final _queryCtrl = TextEditingController(text: widget.initialQuery);
  NaturalQuery? _nq;

  @override
  void initState() {
    super.initState();
    if ((widget.initialQuery ?? '').isNotEmpty) {
      _natural = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _runNatural());
    }
  }

  void _addIngredient(String v) {
    final s = v.trim();
    if (s.isEmpty) return;
    setState(() {
      if (!_have.any((h) => ingredientKey(h) == ingredientKey(s))) _have.add(s);
      _ingCtrl.clear();
    });
    _ingFocus.requestFocus();
  }

  void _runNatural() {
    final q = _queryCtrl.text.trim();
    if (q.isEmpty) {
      setState(() => _nq = null);
      return;
    }
    final ctx = ref.read(searchContextProvider);
    setState(() => _nq = parseNaturalQuery(
          q,
          knownIngredients: ref.read(knownIngredientsProvider),
          categoryNames: ctx.categoryNames,
          tagNames: ctx.tagNames,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final pad = Breakpoints.pagePadding(context);
    final recipes = ref.watch(recipesProvider).value ?? const [];
    final ctx = ref.watch(searchContextProvider);

    List<SearchResult> results = const [];
    if (!_natural && _have.isNotEmpty) {
      results = searchRecipes(recipes, SearchFilters(ingredients: _have), ctx);
    } else if (_natural && _nq != null) {
      results = searchRecipes(recipes, _nq!.filters, ctx);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: PageWidth(
              max: 1100,
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Que cuisiner ?', style: t.headlineLarge),
                  const SizedBox(height: 6),
                  Text('Trouvez une idée parmi vos recettes enregistrées.', style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 18),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, icon: Icon(Icons.kitchen_outlined), label: Text('Avec mes ingrédients')),
                      ButtonSegment(value: true, icon: Icon(Icons.chat_bubble_outline_rounded), label: Text('En une phrase')),
                    ],
                    selected: {_natural},
                    onSelectionChanged: (v) => setState(() => _natural = v.first),
                  ),
                  const SizedBox(height: 20),
                  if (!_natural) _ingredientInput(context) else _naturalInput(context),
                  const SizedBox(height: 14),
                  Row(children: [
                    Icon(Icons.lock_outline_rounded, size: 15, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('Résultats issus uniquement de votre bibliothèque. Aucune recette n\'est inventée.', style: t.bodySmall),
                    ),
                  ]),
                  if (ref.watch(claudeEnabledProvider))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => askClaudeDialog(context),
                        icon: const Icon(Icons.question_answer_outlined),
                        label: const Text('Demander à Claude'),
                      ),
                    ),
                  const SizedBox(height: 18),
                ]),
              ),
            ),
          ),
          if ((!_natural && _have.isEmpty) || (_natural && _nq == null))
            SliverToBoxAdapter(
              child: EmptyState(
                compact: true,
                icon: _natural ? Icons.chat_bubble_outline_rounded : Icons.kitchen_outlined,
                title: _natural ? 'Décrivez votre envie' : 'Qu\'avez-vous sous la main ?',
                message: _natural
                    ? 'Exemple : « Je cherche une recette rapide avec du poulet et de la crème ».'
                    : 'Ajoutez quelques ingrédients : Clairemomix classe vos recettes selon ce qu\'il vous manque.',
              ),
            )
          else if (recipes.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(compact: true, icon: Icons.menu_book_rounded, title: 'Bibliothèque vide', message: 'Importez d\'abord quelques recettes.'),
            )
          else if (results.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                compact: true,
                icon: Icons.search_off_rounded,
                title: 'Aucune recette trouvée',
                message: 'Aucune de vos recettes ne correspond. Essayez avec moins de critères.',
              ),
            )
          else if (!_natural)
            CenteredSliver(
              max: 1100,
              sliver: SliverList.separated(
                itemCount: results.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (c, i) => _MatchTile(result: results[i]),
              ),
            )
          else ...[
            CenteredSliver(
              max: 1100,
              bottom: 12,
              sliver: SliverToBoxAdapter(child: Text('${plural(results.length, 'recette')} dans votre bibliothèque', style: t.titleSmall)),
            ),
            CenteredSliver(max: 1100, sliver: RecipeGrid(recipes: results.map((r) => r.recipe).toList())),
          ],
        ]),
      ),
    );
  }

  Widget _ingredientInput(BuildContext context) {
    final known = ref.watch(knownIngredientsProvider);
    final typed = _ingCtrl.text.trim().toLowerCase();
    final suggestions = typed.isEmpty
        ? <String>[]
        : known.where((k) => foldText(k).contains(foldText(typed)) && !_have.contains(k)).take(8).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: _ingCtrl,
        focusNode: _ingFocus,
        onChanged: (_) => setState(() {}),
        onSubmitted: _addIngredient,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: 'Ajouter un ingrédient (œufs, riz, poulet…)',
          prefixIcon: const Icon(Icons.add_rounded),
          suffixIcon: IconButton(tooltip: 'Ajouter', icon: const Icon(Icons.keyboard_return_rounded), onPressed: () => _addIngredient(_ingCtrl.text)),
        ),
      ),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final s in suggestions) ActionChip(label: Text(s), onPressed: () => _addIngredient(s)),
        ]),
      ],
      if (_have.isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final h in _have)
            InputChip(
              label: Text(h),
              selected: true,
              onDeleted: () => setState(() => _have.remove(h)),
            ),
          TextButton(onPressed: () => setState(_have.clear), child: const Text('Tout effacer')),
        ]),
      ],
    ]);
  }

  Widget _naturalInput(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _queryCtrl,
          onSubmitted: (_) => _runNatural(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Je cherche une recette rapide avec du poulet et de la crème…',
            prefixIcon: const Icon(Icons.auto_awesome_outlined),
            suffixIcon: IconButton(tooltip: 'Chercher', icon: const Icon(Icons.search_rounded), onPressed: _runNatural),
          ),
        ),
        if (_nq != null && _nq!.understood.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Compris : ', style: Theme.of(context).textTheme.bodySmall),
            for (final u in _nq!.understood) Chip(label: Text(u), visualDensity: VisualDensity.compact),
          ]),
        ],
      ]);
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.result});
  final SearchResult result;
  @override
  Widget build(BuildContext context) {
    final r = result.recipe;
    final m = result.ingredientMatch!;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final complete = m.missing.isEmpty;
    return HoverLift(
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/recette/${r.id}'),
          child: Ink(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: scheme.outlineVariant)),
            child: Row(children: [
              SizedBox(width: 128, height: 118, child: RecipeImage(recipe: r, iconSize: 28, cacheWidth: 300)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.title, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(value: m.coverage, minHeight: 7, color: complete ? scheme.primary : MijoteColors.honey),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text('${m.matched.length}/${m.total}', style: t.labelLarge),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      complete ? 'Vous avez tout ce qu\'il faut !' : 'Manque : ${m.missing.join(', ')}',
                      style: t.bodySmall?.copyWith(color: complete ? scheme.primary : null),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
