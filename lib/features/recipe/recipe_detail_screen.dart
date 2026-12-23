import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../core/widgets/recipe_image.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/quantity.dart';
import '../../domain/shopping_aggregator.dart';
import '../../domain/thermomix.dart';
import '../assistant/question_dialog.dart';
import 'recipe_actions.dart';

class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  int? _servings;
  double _multiplier = 1;
  final Set<String> _checkedIngredients = {};

  @override
  void initState() {
    super.initState();
    ref.read(servicesProvider).repo.markViewed(widget.id);
  }

  double _factor(Recipe r) {
    if (r.servings != null && r.servings! > 0) return (_servings ?? r.servings!) / r.servings!;
    return _multiplier;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(recipeProvider(widget.id));
    return Scaffold(
      body: AsyncView(
        value: async,
        builder: (r) {
          if (r == null || r.deleted) {
            return EmptyState(
              icon: Icons.no_meals_rounded,
              title: 'Recette introuvable',
              message: 'Elle a peut-être été supprimée.',
              actions: [FilledButton(onPressed: () => context.go('/recettes'), child: const Text('Mes recettes'))],
            );
          }
          return _body(context, r);
        },
      ),
    );
  }

  Widget _body(BuildContext context, Recipe r) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pad = Breakpoints.pagePadding(context);
    final factor = _factor(r);
    final ingredients = _IngredientsPanel(
      recipe: r,
      factor: factor,
      servings: _servings ?? r.servings,
      multiplier: _multiplier,
      checked: _checkedIngredients,
      onServings: (v) => setState(() => _servings = v),
      onMultiplier: (v) => setState(() => _multiplier = v),
      onToggle: (id) => setState(() => _checkedIngredients.contains(id) ? _checkedIngredients.remove(id) : _checkedIngredients.add(id)),
    );
    final steps = _StepsPanel(recipe: r);
    final extras = _Extras(recipe: r);

    if (wide) {
      return SafeArea(
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: PageWidth(
              max: 1240,
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 16, pad, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _TopBar(recipe: r, factor: factor),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      flex: 11,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.xl),
                        child: AspectRatio(aspectRatio: 4 / 3, child: Hero(tag: 'img-${r.id}', child: RecipeImage(recipe: r, iconSize: 64))),
                      ),
                    ),
                    const SizedBox(width: 36),
                    Expanded(flex: 10, child: _Header(recipe: r, factor: factor)),
                  ]),
                  const SizedBox(height: 40),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 380, child: ingredients),
                    const SizedBox(width: 40),
                    Expanded(child: steps),
                  ]),
                  const SizedBox(height: 32),
                  extras,
                  const SizedBox(height: 48),
                ]),
              ),
            ),
          ),
        ]),
      );
    }

    return CustomScrollView(slivers: [
      SliverAppBar(
        expandedHeight: MediaQuery.sizeOf(context).width * 0.8,
        pinned: true,
        stretch: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: _RoundButton(icon: Icons.arrow_back_rounded, tooltip: 'Retour', onTap: () => context.canPop() ? context.pop() : context.go('/recettes')),
        ),
        actions: [
          _RoundButton(
            icon: r.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            tooltip: 'Favori',
            color: r.isFavorite ? Theme.of(context).colorScheme.secondary : null,
            onTap: () => ref.read(servicesProvider).repo.toggleFavorite(r.id),
          ),
          const SizedBox(width: 6),
          _MoreMenu(recipe: r, factor: factor, round: true),
          const SizedBox(width: 10),
        ],
        flexibleSpace: FlexibleSpaceBar(
          stretchModes: const [StretchMode.zoomBackground],
          background: Hero(tag: 'img-${r.id}', child: RecipeImage(recipe: r, iconSize: 56)),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 22, pad, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Header(recipe: r, factor: factor),
            const SizedBox(height: 28),
            ingredients,
            const SizedBox(height: 32),
            steps,
            const SizedBox(height: 28),
            extras,
          ]),
        ),
      ),
    ]);
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap, this.tooltip, this.color});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final Color? color;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(icon, color: color ?? MijoteColors.ink, size: 22),
          onPressed: onTap,
        ),
      );
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.recipe, required this.factor});
  final Recipe recipe;
  final double factor;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(children: [
        TextButton.icon(
          onPressed: () => context.canPop() ? context.pop() : context.go('/recettes'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Retour'),
        ),
        const Spacer(),
        IconButton(
          tooltip: recipe.isFavorite ? 'Retirer des favoris' : 'Ajouter aux favoris',
          icon: Icon(recipe.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: recipe.isFavorite ? Theme.of(context).colorScheme.secondary : null),
          onPressed: () => ref.read(servicesProvider).repo.toggleFavorite(recipe.id),
        ),
        IconButton(
          tooltip: 'Modifier',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => context.push('/recette/${recipe.id}/modifier'),
        ),
        _MoreMenu(recipe: recipe, factor: factor),
      ]);
}

class _MoreMenu extends ConsumerWidget {
  const _MoreMenu({required this.recipe, required this.factor, this.round = false});
  final Recipe recipe;
  final double factor;
  final bool round;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = PopupMenuButton<String>(
      tooltip: 'Plus d\'actions',
      icon: Icon(Icons.more_horiz_rounded, color: round ? MijoteColors.ink : null),
      onSelected: (v) async {
        final repo = ref.read(servicesProvider).repo;
        switch (v) {
          case 'edit':
            context.push('/recette/${recipe.id}/modifier');
          case 'claude':
            await askClaudeDialog(context, recipe: recipe);
          case 'thermomix':
            context.push('/recette/${recipe.id}/thermomix');
          case 'copy':
            await copyRecipeText(context, recipe, factor: factor);
          case 'collections':
            await collectionsDialog(context, ref, recipe);
          case 'delete':
            final ok = await confirm(context,
                title: 'Supprimer cette recette ?',
                message: 'Elle sera placée dans la corbeille (Paramètres › Corbeille), d\'où vous pourrez la restaurer.',
                confirmLabel: 'Supprimer',
                destructive: true);
            if (!ok) return;
            await repo.deleteRecipe(recipe.id);
            if (context.mounted) {
              showMessage(context, 'Recette supprimée.', action: 'Annuler', onAction: () => repo.restoreRecipe(recipe.id));
              context.canPop() ? context.pop() : context.go('/recettes');
            }
        }
      },
      itemBuilder: (c) => [
        const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier'))),
        if (recipe.steps.isNotEmpty && !isThermomixVersion(recipe))
          const PopupMenuItem(
              value: 'thermomix', child: ListTile(leading: Icon(Icons.blender_outlined), title: Text('Adapter pour Thermomix TM7'))),
        if (ref.read(claudeEnabledProvider))
          const PopupMenuItem(
              value: 'claude', child: ListTile(leading: Icon(Icons.question_answer_outlined), title: Text('Demander à Claude'))),
        const PopupMenuItem(value: 'collections', child: ListTile(leading: Icon(Icons.bookmark_add_outlined), title: Text('Collections'))),
        const PopupMenuItem(value: 'copy', child: ListTile(leading: Icon(Icons.copy_rounded), title: Text('Copier la recette'))),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Supprimer'))),
      ],
    );
    if (!round) return menu;
    return Material(color: Colors.white.withValues(alpha: 0.92), shape: const CircleBorder(), child: menu);
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.recipe, required this.factor});
  final Recipe recipe;
  final double factor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = recipe;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final cats = ref.watch(categoriesProvider).value ?? const [];
    final tags = ref.watch(tagsProvider).value ?? const [];
    final counts = ref.watch(cookCountsProvider);
    final last = ref.watch(lastCookedProvider)[r.id];
    final rCats = cats.where((c) => r.categoryIds.contains(c.id)).toList();
    final rTags = tags.where((tg) => r.tagIds.contains(tg.id)).toList();
    final compact = Breakpoints.isCompact(context);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (rCats.isNotEmpty)
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final c in rCats)
            ActionChip(
              avatar: Icon(iconFor(c.icon), size: 16),
              label: Text(c.name),
              onPressed: () => context.go('/recettes?categorie=${c.id}'),
            ),
        ]),
      const SizedBox(height: 12),
      SelectableText(r.title.isEmpty ? 'Recette sans titre' : r.title, style: compact ? t.headlineLarge : t.displaySmall),
      if (r.description != null && r.description!.trim().isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(r.description!, style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant), maxLines: 4, overflow: TextOverflow.ellipsis),
      ],
      const SizedBox(height: 16),
      Row(children: [
        RatingStars(rating: r.rating, size: 26, onChanged: (v) => ref.read(servicesProvider).repo.setRating(r.id, v)),
        const SizedBox(width: 10),
        Text(r.rating == null ? 'Noter' : 'Ma note', style: t.bodySmall),
      ]),
      const SizedBox(height: 20),
      _MetaGrid(recipe: r, factor: factor),
      if (r.extractionStatus == ExtractionStatus.partial || r.extractionStatus == ExtractionStatus.incomplete) ...[
        const SizedBox(height: 18),
        InfoBanner(
          icon: Icons.edit_note_rounded,
          tone: BannerTone.warning,
          title: r.extractionStatus.label,
          message: r.extractionWarnings.isEmpty ? 'Vérifiez et complétez la fiche.' : r.extractionWarnings.join('\n'),
          trailing: TextButton(onPressed: () => context.push('/recette/${r.id}/modifier'), child: const Text('Compléter')),
        ),
      ],
      const SizedBox(height: 22),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
          onPressed: r.steps.isEmpty ? null : () => context.push('/cuisine/${r.id}?facteur=$factor'),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Mode cuisine'),
        ),
        OutlinedButton.icon(
          onPressed: r.ingredients.isEmpty ? null : () => addRecipesToShopping(context, ref, [ShoppingSource(r, factor: factor)]),
          icon: const Icon(Icons.add_shopping_cart_rounded, size: 20),
          label: const Text('Aux courses'),
        ),
        OutlinedButton.icon(
          onPressed: () => planRecipeDialog(context, ref, r),
          icon: const Icon(Icons.event_available_rounded, size: 20),
          label: const Text('Planifier'),
        ),
        OutlinedButton.icon(
          onPressed: () => cookedDialog(context, ref, r),
          icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
          label: const Text('J\'ai cuisiné'),
        ),
      ]),
      const SizedBox(height: 18),
      Wrap(spacing: 16, runSpacing: 6, children: [
        MetaPill(icon: Icons.calendar_today_rounded, label: 'Ajoutée le ${formatDate(r.createdAt)}'),
        if ((counts[r.id] ?? 0) > 0)
          MetaPill(icon: Icons.restaurant_rounded, label: 'Cuisinée ${counts[r.id]} fois · dernière fois ${formatRelative(last!)}'),
      ]),
      if (rTags.isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final tg in rTags)
            ActionChip(
              label: Text('#${tg.name}'),
              visualDensity: VisualDensity.compact,
              onPressed: () => context.go('/recettes?tag=${tg.id}'),
            ),
        ]),
      ],
    ]);
  }
}

class _MetaGrid extends StatelessWidget {
  const _MetaGrid({required this.recipe, required this.factor});
  final Recipe recipe;
  final double factor;
  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final items = <(IconData, String, String)>[
      (Icons.people_alt_outlined, 'Personnes', r.servings == null ? '—' : formatNumber(r.servings! * factor)),
      (Icons.timer_outlined, 'Préparation', formatMinutes(r.prepMinutes)),
      (Icons.local_fire_department_outlined, 'Cuisson', formatMinutes(r.cookMinutes)),
      (Icons.schedule_rounded, 'Total', formatMinutes(r.effectiveTotalMinutes)),
      (Icons.signal_cellular_alt_rounded, 'Difficulté', Difficulty.fromValue(r.difficulty)?.label ?? '—'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Wrap(
        alignment: WrapAlignment.spaceAround,
        runSpacing: 12,
        children: [
          for (final i in items)
            SizedBox(
              width: 96,
              child: Column(children: [
                Icon(i.$1, size: 22, color: scheme.primary),
                const SizedBox(height: 6),
                Text(i.$3, style: t.titleSmall, textAlign: TextAlign.center),
                Text(i.$2, style: t.bodySmall, textAlign: TextAlign.center),
              ]),
            ),
        ],
      ),
    );
  }
}

class _IngredientsPanel extends StatelessWidget {
  const _IngredientsPanel({
    required this.recipe,
    required this.factor,
    required this.servings,
    required this.multiplier,
    required this.checked,
    required this.onServings,
    required this.onMultiplier,
    required this.onToggle,
  });
  final Recipe recipe;
  final double factor;
  final int? servings;
  final double multiplier;
  final Set<String> checked;
  final ValueChanged<int> onServings;
  final ValueChanged<double> onMultiplier;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final r = recipe;
    String? lastSection;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.xl),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Ingrédients', style: t.headlineSmall),
        const SizedBox(height: 14),
        if (r.servings != null && r.servings! > 0)
          _Stepper(
            label: 'personne${(servings ?? 1) > 1 ? 's' : ''}',
            value: servings ?? r.servings!,
            onChanged: onServings,
            original: r.servings!,
          )
        else
          Wrap(spacing: 6, children: [
            for (final m in [0.5, 1.0, 2.0, 3.0])
              ChoiceChip(label: Text('×${formatNumber(m)}'), selected: multiplier == m, onSelected: (_) => onMultiplier(m)),
          ]),
        const SizedBox(height: 14),
        if (r.ingredients.isEmpty)
          Text('Aucun ingrédient renseigné.', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        for (final ing in r.ingredients) ...[
          if (ing.section != null && ing.section != lastSection) ...[
            Builder(builder: (_) {
              lastSection = ing.section;
              return Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 6),
                child: Text(ing.section!.toUpperCase(), style: t.labelSmall?.copyWith(color: scheme.primary)),
              );
            }),
          ],
          _IngredientRow(ingredient: ing, factor: factor, checked: checked.contains(ing.id), onTap: () => onToggle(ing.id)),
        ],
      ]),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.value, required this.onChanged, required this.original});
  final String label;
  final int value;
  final int original;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Row(children: [
      Container(
        decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(40)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Moins', onPressed: value > 1 ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove_rounded)),
          SizedBox(width: 34, child: Text('$value', textAlign: TextAlign.center, style: t.titleLarge)),
          IconButton(tooltip: 'Plus', onPressed: value < 99 ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add_rounded)),
        ]),
      ),
      const SizedBox(width: 12),
      Text(label, style: t.bodyLarge),
      const Spacer(),
      if (value != original) TextButton(onPressed: () => onChanged(original), child: const Text('Rétablir')),
    ]);
  }
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow({required this.ingredient, required this.factor, required this.checked, required this.onTap});
  final Ingredient ingredient;
  final double factor;
  final bool checked;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final qty = formatQuantity(ingredient, factor: factor);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.only(top: 2),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: checked ? scheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: checked ? scheme.primary : scheme.outline, width: 1.5),
            ),
            child: checked ? Icon(Icons.check_rounded, size: 15, color: scheme.onPrimary) : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: checked ? 0.45 : 1,
              child: Text.rich(
                TextSpan(children: [
                  if (qty.isNotEmpty) TextSpan(text: '$qty  ', style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                  TextSpan(text: ingredient.name, style: t.bodyLarge),
                  if (ingredient.note != null) TextSpan(text: ' · ${ingredient.note}', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
                style: TextStyle(decoration: checked ? TextDecoration.lineThrough : null),
              ),
            ),
          ),
          if (ingredient.uncertain)
            Tooltip(
              message: 'Information incertaine : à vérifier',
              child: Icon(Icons.help_outline_rounded, size: 18, color: MijoteColors.honey),
            ),
        ]),
      ),
    );
  }
}

class _StepsPanel extends StatelessWidget {
  const _StepsPanel({required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    String? lastSection;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Préparation', style: t.headlineSmall),
      const SizedBox(height: 18),
      if (recipe.steps.isEmpty)
        Text('Aucune étape renseignée.', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
      for (var i = 0; i < recipe.steps.length; i++) ...[
        if (recipe.steps[i].section != null && recipe.steps[i].section != lastSection)
          Builder(builder: (_) {
            lastSection = recipe.steps[i].section;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12, top: 4),
              child: Text(lastSection!.toUpperCase(), style: t.labelSmall?.copyWith(color: scheme.primary)),
            );
          }),
        Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Text('${i + 1}', style: t.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SelectableText(recipe.steps[i].text, style: t.bodyLarge?.copyWith(height: 1.65)),
                  if (recipe.steps[i].uncertain)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Étape déduite automatiquement : à vérifier', style: t.bodySmall?.copyWith(color: MijoteColors.honey)),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ],
    ]);
  }
}

class _Extras extends ConsumerWidget {
  const _Extras({required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = recipe;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final logs = (ref.watch(cookLogsProvider).value ?? const <CookLog>[]).where((l) => l.recipeId == r.id).toList();
    final blocks = <Widget>[];

    Widget card(String title, IconData icon, Widget child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: scheme.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(icon, size: 20, color: scheme.primary), const SizedBox(width: 10), Text(title, style: t.titleMedium)]),
            const SizedBox(height: 12),
            child,
          ]),
        );

    if ((r.personalComment ?? '').trim().isNotEmpty) {
      blocks.add(card('Mon avis', Icons.rate_review_outlined, SelectableText(r.personalComment!, style: t.bodyLarge)));
    }
    if ((r.notes ?? '').trim().isNotEmpty) {
      blocks.add(card('Notes', Icons.sticky_note_2_outlined, SelectableText(r.notes!, style: t.bodyLarge)));
    }
    if (r.sourceUrl != null || r.videoUrl != null) {
      blocks.add(card(
        'Source',
        platformIcon(r.sourcePlatform),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (r.sourceAuthor != null) Text('${r.sourcePlatform.label} · ${r.sourceAuthor}', style: t.bodyMedium),
          if (r.sourceUrl != null) ...[
            const SizedBox(height: 6),
            SelectableText(r.sourceUrl!, style: t.bodySmall),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(r.sourceUrl!), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(r.videoUrl != null ? 'Voir la vidéo d\'origine' : 'Ouvrir la page d\'origine'),
              ),
            ]),
          ],
        ]),
      ));
    }
    if (logs.isNotEmpty) {
      blocks.add(card(
        'Historique',
        Icons.history_rounded,
        Column(children: [
          for (final l in logs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restaurant_rounded),
              title: Text(formatDay(l.cookedAt)),
              subtitle: l.comment == null ? null : Text(l.comment!),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (l.rating != null) RatingStars(rating: l.rating, size: 14),
                IconButton(
                  tooltip: 'Retirer de l\'historique',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => ref.read(servicesProvider).repo.deleteCookLog(l),
                ),
              ]),
            ),
        ]),
      ));
    }
    if (blocks.isEmpty) return const SizedBox.shrink();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (!wide) {
      return Column(children: [for (final b in blocks) Padding(padding: const EdgeInsets.only(bottom: 14), child: b)]);
    }
    return Wrap(spacing: 16, runSpacing: 16, children: [
      for (final b in blocks) SizedBox(width: (MediaQuery.sizeOf(context).width >= 1400 ? 1160 : 820) / 2 - 8, child: b),
    ]);
  }
}
