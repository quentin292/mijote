import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/models.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'common.dart';
import 'icons.dart';
import 'recipe_image.dart';

/// Carte de recette immersive : grande photo, titre, informations clés.
class RecipeCard extends ConsumerWidget {
  const RecipeCard({super.key, required this.recipe, this.footer, this.onTap, this.compact = false, this.selected});
  final Recipe recipe;
  final Widget? footer;
  final VoidCallback? onTap;
  final bool compact;

  /// Mode sélection (liste de courses, planning) : null = pas de sélection.
  final bool? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final total = recipe.effectiveTotalMinutes;
    return HoverLift(
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap ?? () => context.push('/recette/${recipe.id}'),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: selected == true ? scheme.primary : scheme.outlineVariant, width: selected == true ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(
                aspectRatio: compact ? 1.25 : 4 / 3,
                child: Stack(fit: StackFit.expand, children: [
                  Hero(tag: 'img-${recipe.id}', child: RecipeImage(recipe: recipe, cacheWidth: 640)),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: selected != null
                        ? _SelectDot(selected: selected!)
                        : _FavButton(recipe: recipe),
                  ),
                  if (recipe.sourcePlatform != SourcePlatform.manual && recipe.sourcePlatform != SourcePlatform.website)
                    Positioned(
                      left: 10,
                      top: 10,
                      child: _Badge(icon: platformIcon(recipe.sourcePlatform), label: recipe.sourcePlatform.label),
                    ),
                ]),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(14, 12, 14, compact ? 12 : 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    recipe.title.isEmpty ? 'Recette sans titre' : recipe.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: (compact ? t.titleSmall : t.titleMedium)?.copyWith(height: 1.3),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (total != null) MetaPill(icon: Icons.schedule_rounded, label: formatMinutes(total)),
                    if (recipe.rating != null) RatingStars(rating: recipe.rating, size: 14),
                    if (recipe.extractionStatus == ExtractionStatus.incomplete ||
                        recipe.extractionStatus == ExtractionStatus.partial)
                      Tooltip(
                        message: recipe.extractionStatus.label,
                        child: Icon(Icons.edit_note_rounded, size: 18, color: MijoteColors.honey),
                      ),
                  ]),
                  if (footer != null) ...[const SizedBox(height: 8), footer!],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _FavButton extends ConsumerWidget {
  const _FavButton({required this.recipe});
  final Recipe recipe;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
        color: Colors.white.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => ref.read(servicesProvider).repo.toggleFavorite(recipe.id),
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(
                recipe.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                key: ValueKey(recipe.isFavorite),
                size: 19,
                color: recipe.isFavorite ? Theme.of(context).colorScheme.secondary : MijoteColors.ink,
                semanticLabel: recipe.isFavorite ? 'Retirer des favoris' : 'Ajouter aux favoris',
              ),
            ),
          ),
        ),
      );
}

class _SelectDot extends StatelessWidget {
  const _SelectDot({required this.selected});
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? scheme.primary : Colors.white.withValues(alpha: 0.9),
        border: Border.all(color: selected ? scheme.primary : scheme.outline, width: 1.5),
      ),
      child: selected ? Icon(Icons.check_rounded, size: 18, color: scheme.onPrimary) : null,
    );
  }
}

/// Grille responsive de cartes de recettes (sliver).
class RecipeGrid extends StatelessWidget {
  const RecipeGrid({super.key, required this.recipes, this.footerBuilder, this.onTap, this.selectedIds});
  final List<Recipe> recipes;
  final Widget? Function(Recipe)? footerBuilder;
  final void Function(Recipe)? onTap;
  final Set<String>? selectedIds;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final compact = w < Breakpoints.compact;
    final spacing = compact ? 14.0 : 22.0;
    final maxW = compact ? 240.0 : 300.0;
    final hasFooter = footerBuilder != null && recipes.any((r) => footerBuilder!(r) != null);
    return SliverLayoutBuilder(builder: (context, constraints) {
      // Hauteur calculée : photo (ratio fixe) + zone de texte, pour éviter
      // tout débordement quelle que soit la largeur de colonne.
      final avail = constraints.crossAxisExtent;
      final cols = ((avail + spacing) / (maxW + spacing)).ceil().clamp(1, 12);
      final cardW = (avail - (cols - 1) * spacing) / cols;
      final textScale = MediaQuery.textScalerOf(context).scale(1);
      final extent = cardW / (compact ? 1.25 : 4 / 3) + (compact ? 104 : 118) * textScale + (hasFooter ? 48 : 0);
      return SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
          mainAxisExtent: extent,
        ),
        delegate: SliverChildBuilderDelegate(
          (c, i) {
            final r = recipes[i];
            return RecipeCard(
              recipe: r,
              compact: compact,
              footer: footerBuilder?.call(r),
              onTap: onTap == null ? null : () => onTap!(r),
              selected: selectedIds?.contains(r.id),
            );
          },
          childCount: recipes.length,
        ),
      );
    });
  }
}

/// Carrousel horizontal de recettes (accueil).
class RecipeCarousel extends StatelessWidget {
  const RecipeCarousel({super.key, required this.recipes, this.footerBuilder});
  final List<Recipe> recipes;
  final Widget? Function(Recipe)? footerBuilder;

  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.isCompact(context);
    final cardW = compact ? 200.0 : 260.0;
    return SizedBox(
      height: compact ? 262 : 312,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.zero,
        itemCount: recipes.length,
        separatorBuilder: (_, _) => SizedBox(width: compact ? 12 : 18),
        itemBuilder: (c, i) => SizedBox(
          width: cardW,
          child: RecipeCard(recipe: recipes[i], compact: compact, footer: footerBuilder?.call(recipes[i])),
        ),
      ),
    );
  }
}
