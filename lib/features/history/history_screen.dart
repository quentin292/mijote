import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/recipe_image.dart';
import '../../domain/models.dart';

/// Historique de cuisine : chaque fois qu'une recette a été réalisée,
/// avec la note et le commentaire laissés à ce moment-là.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(cookLogsProvider);
    final recipes = ref.watch(recipeMapProvider);
    final counts = ref.watch(cookCountsProvider);
    final t = Theme.of(context).textTheme;
    final pad = Breakpoints.pagePadding(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: async,
          builder: (all) {
            // On ne montre que les entrées dont la recette existe encore.
            final logs = all.where((l) => recipes.containsKey(l.recipeId)).toList()
              ..sort((a, b) => b.cookedAt.compareTo(a.cookedAt));
            final now = DateTime.now();
            final thisMonth = logs.where((l) => l.cookedAt.year == now.year && l.cookedAt.month == now.month).length;
            final distinct = logs.map((l) => l.recipeId).toSet().length;
            final top = counts.entries.where((e) => recipes.containsKey(e.key) && e.value > 1).toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            // Regroupement par mois.
            final groups = <String, List<CookLog>>{};
            for (final l in logs) {
              groups.putIfAbsent(formatMonth(l.cookedAt), () => []).add(l);
            }

            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: PageWidth(
                  max: 900,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 22, pad, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Historique', style: t.headlineLarge),
                      const SizedBox(height: 4),
                      Text('Les recettes que vous avez cuisinées, avec vos notes.', style: t.bodyMedium),
                      if (logs.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Wrap(spacing: 12, runSpacing: 12, children: [
                          _Stat(value: '${logs.length}', label: logs.length > 1 ? 'fois en cuisine' : 'fois en cuisine'),
                          _Stat(value: '$distinct', label: distinct > 1 ? 'recettes testées' : 'recette testée'),
                          _Stat(value: '$thisMonth', label: 'ce mois-ci'),
                        ]),
                      ],
                    ]),
                  ),
                ),
              ),
              if (logs.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.history_rounded,
                    title: 'Pas encore d\'historique',
                    message: 'Quand vous cuisinez une recette, touchez « J\'ai cuisiné cette recette » '
                        'ou terminez le mode cuisine : elle apparaîtra ici avec votre note.',
                    actions: [
                      FilledButton.icon(
                        onPressed: () => context.go('/recettes'),
                        icon: const Icon(Icons.menu_book_rounded),
                        label: const Text('Voir mes recettes'),
                      ),
                    ],
                  ),
                )
              else ...[
                if (top.isNotEmpty)
                  SliverToBoxAdapter(
                    child: PageWidth(
                      max: 900,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(pad, 18, pad, 0),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Vos classiques', style: t.titleLarge),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 64,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: top.length.clamp(0, 10),
                              separatorBuilder: (_, _) => const SizedBox(width: 10),
                              itemBuilder: (c, i) {
                                final r = recipes[top[i].key]!;
                                return _ClassicChip(recipe: r, count: top[i].value);
                              },
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                for (final entry in groups.entries) ...[
                  SliverToBoxAdapter(
                    child: PageWidth(
                      max: 900,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(pad, 26, pad, 8),
                        child: Text(entry.key, style: t.titleLarge),
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: entry.value.length,
                    itemBuilder: (c, i) => PageWidth(
                      max: 900,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 5),
                        child: _LogTile(log: entry.value[i], recipe: recipes[entry.value[i].recipeId]!),
                      ),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 60)),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(Radii.md), boxShadow: softShadow(context)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: t.headlineSmall?.copyWith(color: cs.primary)),
        Text(label, style: t.bodySmall),
      ]),
    );
  }
}

class _ClassicChip extends StatelessWidget {
  const _ClassicChip({required this.recipe, required this.count});
  final Recipe recipe;
  final int count;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () => context.push('/recette/${recipe.id}'),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sm),
              child: SizedBox(width: 48, height: 48, child: RecipeImage(recipe: recipe, iconSize: 20, cacheWidth: 120)),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(recipe.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                Text('Cuisinée $count fois', style: t.bodySmall),
              ]),
            ),
            const SizedBox(width: 6),
          ]),
        ),
      ),
    );
  }
}

class _LogTile extends ConsumerWidget {
  const _LogTile({required this.log, required this.recipe});
  final CookLog log;
  final Recipe recipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () => context.push('/recette/${recipe.id}'),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sm),
              child: SizedBox(width: 72, height: 72, child: RecipeImage(recipe: recipe, iconSize: 26, cacheWidth: 200)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(recipe.title, style: t.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${formatDay(log.cookedAt)} · ${formatRelative(log.cookedAt)}', style: t.bodySmall),
                if (log.rating != null) ...[
                  const SizedBox(height: 4),
                  RatingStars(rating: log.rating, size: 16),
                ],
                if ((log.comment ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('« ${log.comment!.trim()} »', style: t.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
                ],
              ]),
            ),
            IconButton(
              tooltip: 'Retirer de l\'historique',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () async {
                final ok = await confirm(context,
                    title: 'Retirer cette entrée ?',
                    message: 'La recette reste dans votre bibliothèque ; seule cette ligne d\'historique est retirée.',
                    confirmLabel: 'Retirer');
                if (ok) await ref.read(servicesProvider).repo.deleteCookLog(log);
              },
            ),
          ]),
        ),
      ),
    );
  }
}
