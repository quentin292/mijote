import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/update_service.dart';
import '../../app/shell.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../core/widgets/recipe_card.dart';
import '../../core/widgets/recipe_image.dart';
import '../../domain/models.dart';
import '../settings/backup_actions.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipesAsync = ref.watch(recipesProvider);
    final pad = Breakpoints.pagePadding(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: recipesAsync,
          builder: (recipes) => CustomScrollView(slivers: [
            SliverToBoxAdapter(child: PageWidth(child: Padding(padding: EdgeInsets.fromLTRB(pad, 18, pad, 0), child: const _Header()))),
            SliverToBoxAdapter(child: PageWidth(child: Padding(padding: EdgeInsets.fromLTRB(pad, 0, pad, 0), child: const _UpdateNotice()))),
            SliverToBoxAdapter(
              child: PageWidth(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(pad, 20, pad, 8),
                  child: recipes.isEmpty ? const _Onboarding() : _Hero(recipes: recipes),
                ),
              ),
            ),
            if (recipes.isNotEmpty) ..._sections(context, ref, recipes, pad),
            SliverToBoxAdapter(
              child: PageWidth(child: Padding(padding: EdgeInsets.fromLTRB(pad, 28, pad, 40), child: const _Categories())),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, List<Recipe> recipes, double pad) {
    final byId = {for (final r in recipes) r.id: r};
    final views = ref.watch(viewsProvider).value ?? const [];
    final recentViewed = views.map((v) => byId[v.recipeId]).whereType<Recipe>().take(12).toList();
    final latest = [...recipes]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final favorites = recipes.where((r) => r.isFavorite).toList()..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final suggestions = _suggest(recipes, ref.watch(lastCookedProvider), ref.watch(cookCountsProvider), views.map((v) => v.recipeId).take(3).toSet());
    final today = dayKey(DateTime.now());
    final todayPlan = ref.watch(planProvider((today, today))).value ?? const [];

    Widget section(String title, Widget child, {String? subtitle, String? action, VoidCallback? onAction}) => SliverToBoxAdapter(
          child: PageWidth(
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, 30, pad, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SectionHeader(title: title, subtitle: subtitle, action: action, onAction: onAction),
                child,
              ]),
            ),
          ),
        );

    return [
      if (todayPlan.isNotEmpty)
        section('Au menu aujourd\'hui', _TodayPlan(entries: todayPlan, byId: byId), action: 'Planning', onAction: () => context.go('/planning')),
      if (recentViewed.isNotEmpty) section('Récemment consultées', RecipeCarousel(recipes: recentViewed)),
      section('Dernières recettes enregistrées', RecipeCarousel(recipes: latest.take(12).toList()),
          action: 'Tout voir', onAction: () => context.go('/recettes')),
      if (favorites.isNotEmpty)
        section('Mes favoris', RecipeCarousel(recipes: favorites.take(12).toList()),
            action: 'Tout voir', onAction: () => context.go('/recettes?favoris=1')),
      if (collections.isNotEmpty) section('Mes collections', _CollectionsRow(collections: collections, byId: byId)),
      if (suggestions.isNotEmpty)
        section(
          'Suggestions pour vous',
          RecipeCarousel(
            recipes: suggestions.map((s) => s.$1).toList(),
            footerBuilder: (r) {
              final reason = suggestions.firstWhere((s) => s.$1.id == r.id).$2;
              return Text(reason, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.primary));
            },
          ),
          subtitle: 'Choisies parmi vos propres recettes',
        ),
    ];
  }

  /// Suggestions issues uniquement de la bibliothèque, avec leur raison.
  List<(Recipe, String)> _suggest(List<Recipe> recipes, Map<String, DateTime> lastCooked, Map<String, int> counts, Set<String> justViewed) {
    if (recipes.length < 3) return [];
    final now = DateTime.now();
    final favTags = <String>{for (final r in recipes.where((r) => r.isFavorite)) ...r.tagIds};
    final scored = <(Recipe, double, String)>[];
    final rnd = Random(now.year * 1000 + now.month * 50 + now.day);
    for (final r in recipes) {
      if (justViewed.contains(r.id)) continue;
      final last = lastCooked[r.id];
      if (last != null && now.difference(last).inDays < 14) continue;
      var score = rnd.nextDouble();
      String reason;
      if ((counts[r.id] ?? 0) > 0 && (r.rating ?? 0) >= 4) {
        score += 4;
        reason = 'Valeur sûre · ${r.rating}★';
      } else if (r.isFavorite) {
        score += 3;
        reason = 'Dans vos favoris';
      } else if ((counts[r.id] ?? 0) == 0 && now.difference(r.createdAt).inDays >= 7) {
        score += 2;
        reason = 'Pas encore testée';
      } else if (r.tagIds.any(favTags.contains)) {
        score += 1.5;
        reason = 'Proche de vos favoris';
      } else {
        reason = last == null ? 'À redécouvrir' : 'Pas cuisinée depuis ${now.difference(last).inDays} jours';
      }
      if (last != null && now.difference(last).inDays > 45) score += 1;
      scored.add((r, score, reason));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.take(10).map((s) => (s.$1, s.$3)).toList();
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.isCompact(context);
    final expanded = Breakpoints.isExpanded(context);
    final search = _SearchField(onSubmit: (q) => context.go('/recettes?q=${Uri.encodeComponent(q)}'));
    if (compact) {
      return Column(children: [
        Row(children: [
          const AppLogoTitle(),
          const Spacer(),
          IconButton(tooltip: 'Historique', icon: const Icon(Icons.history_rounded), onPressed: () => context.go('/historique')),
          IconButton(tooltip: 'Paramètres', icon: const Icon(Icons.settings_outlined), onPressed: () => context.go('/parametres')),
        ]),
        const SizedBox(height: 14),
        search,
      ]);
    }
    return Row(children: [
      if (!expanded) ...[const AppLogoTitle(), const SizedBox(width: 24)],
      Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: search))),
      const SizedBox(width: 16),
      FilledButton.tonalIcon(
        onPressed: () => context.push('/importer'),
        icon: const Icon(Icons.add_link_rounded, size: 20),
        label: const Text('Importer'),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: 'Profil et paramètres',
        onPressed: () => context.go('/parametres'),
        icon: CircleAvatar(
          radius: 18,
          backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
          child: Icon(Icons.person_rounded, size: 20, color: Theme.of(context).colorScheme.onSecondaryContainer),
        ),
      ),
    ]);
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.onSubmit});
  final ValueChanged<String> onSubmit;
  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _ctrl = TextEditingController();
  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _ctrl,
        textInputAction: TextInputAction.search,
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) widget.onSubmit(v.trim());
        },
        decoration: InputDecoration(
          hintText: 'Rechercher une recette, un ingrédient…',
          prefixIcon: const Icon(Icons.search_rounded),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.6)),
        ),
      );
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.recipes});
  final List<Recipe> recipes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final compact = Breakpoints.isCompact(context);
    final withPhotos = ([...recipes]..sort((a, b) => b.createdAt.compareTo(a.createdAt))).where((r) => r.imageFile != null).take(3).toList();
    final cooked = ref.watch(cookCountsProvider).length;
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('${greeting()} !', style: t.titleMedium?.copyWith(color: scheme.primary)),
      const SizedBox(height: 6),
      Text('Qu\'est-ce qu\'on cuisine aujourd\'hui ?', style: compact ? t.headlineMedium : t.displaySmall),
      const SizedBox(height: 10),
      Text(
        '${plural(recipes.length, 'recette')} dans votre carnet'
        '${cooked > 0 ? ' · ${plural(cooked, 'déjà testée', 'déjà testées')}' : ''}.',
        style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: 20),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
          onPressed: () => context.push('/importer'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Ajouter une recette'),
        ),
        OutlinedButton.icon(
          onPressed: () => context.go('/chercher'),
          icon: const Icon(Icons.kitchen_outlined),
          label: const Text('Avec ce que j\'ai'),
        ),
      ]),
    ]);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 22 : 34),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.xl),
      ),
      child: compact || withPhotos.isEmpty
          ? text
          : Row(children: [
              Expanded(flex: 5, child: text),
              const SizedBox(width: 28),
              Expanded(flex: 4, child: _Mosaic(recipes: withPhotos)),
            ]),
    );
  }
}

class _Mosaic extends StatelessWidget {
  const _Mosaic({required this.recipes});
  final List<Recipe> recipes;
  @override
  Widget build(BuildContext context) {
    Widget tile(Recipe r) => ClipRRect(
          borderRadius: BorderRadius.circular(Radii.lg),
          child: InkWell(onTap: () => context.push('/recette/${r.id}'), child: RecipeImage(recipe: r, cacheWidth: 600)),
        );
    return SizedBox(
      height: 240,
      child: recipes.length == 1
          ? tile(recipes[0])
          : Row(children: [
              Expanded(flex: 3, child: tile(recipes[0])),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(children: [
                  Expanded(child: tile(recipes[1])),
                  if (recipes.length > 2) ...[const SizedBox(height: 12), Expanded(child: tile(recipes[2]))],
                ]),
              ),
            ]),
    );
  }
}

class _Onboarding extends ConsumerWidget {
  const _Onboarding();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final compact = Breakpoints.isCompact(context);
    Widget card(IconData icon, String title, String text, VoidCallback onTap) => Expanded(
          flex: compact ? 0 : 1,
          child: HoverLift(
            child: Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(Radii.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.lg),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(radius: 22, backgroundColor: scheme.primaryContainer, child: Icon(icon, color: scheme.onPrimaryContainer)),
                    const SizedBox(height: 14),
                    Text(title, style: t.titleMedium),
                    const SizedBox(height: 4),
                    Text(text, style: t.bodySmall),
                  ]),
                ),
              ),
            ),
          ),
        );
    final cards = [
      card(Icons.add_link_rounded, 'Coller un lien', 'Instagram, TikTok, YouTube, Pinterest ou un site de recettes.', () => context.push('/importer')),
      card(Icons.edit_note_rounded, 'Écrire une recette', 'Notez la recette de famille ou celle d\'un livre.', () => context.push('/nouvelle')),
      card(Icons.settings_backup_restore_rounded, 'Restaurer une sauvegarde', 'Récupérez vos recettes depuis un autre appareil.', () => restoreBackupFlow(context, ref)),
    ];
    return Container(
      padding: EdgeInsets.all(compact ? 22 : 36),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(Radii.xl)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Bienvenue dans Clairemomix', style: t.titleMedium?.copyWith(color: scheme.primary)),
        const SizedBox(height: 6),
        Text('Votre carnet de recettes, rien qu\'à vous.', style: compact ? t.headlineMedium : t.displaySmall),
        const SizedBox(height: 10),
        Text(
          'Enregistrez les recettes trouvées en ligne, organisez-les et retrouvez-les en un instant. '
          'Tout reste sur vos appareils.',
          style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        if (compact)
          Column(children: [for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 12), child: (c as Expanded).child)])
        else
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              cards[0], const SizedBox(width: 14), cards[1], const SizedBox(width: 14), cards[2],
            ]),
          ),
      ]),
    );
  }
}

class _Categories extends ConsumerWidget {
  const _Categories();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider).value ?? const [];
    final recipes = ref.watch(recipesProvider).value ?? const [];
    final t = Theme.of(context).textTheme;
    if (cats.isEmpty) return const SizedBox.shrink();
    final compact = Breakpoints.isCompact(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(
        title: 'Catégories',
        action: 'Personnaliser',
        onAction: () => context.go('/parametres?section=categories'),
      ),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: compact ? 180 : 220,
          mainAxisExtent: 76,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: cats.length,
        itemBuilder: (c, i) {
          final cat = cats[i];
          final n = recipes.where((r) => r.categoryIds.contains(cat.id)).length;
          return HoverLift(
            child: Material(
              color: tintFor(context, cat.icon + cat.name),
              borderRadius: BorderRadius.circular(Radii.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.lg),
                onTap: () => context.go('/recettes?categorie=${cat.id}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(children: [
                    Icon(iconFor(cat.icon), size: 26, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(cat.name, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(n == 0 ? 'Aucune recette' : plural(n, 'recette'), style: t.bodySmall),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }
}

class _CollectionsRow extends StatelessWidget {
  const _CollectionsRow({required this.collections, required this.byId});
  final List<RecipeCollection> collections;
  final Map<String, Recipe> byId;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 170,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: collections.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (c, i) {
          final col = collections[i];
          final items = col.recipeIds.map((id) => byId[id]).whereType<Recipe>().toList();
          final cover = items.where((r) => r.imageFile != null).firstOrNull;
          return SizedBox(
            width: 250,
            child: HoverLift(
              child: Material(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(Radii.lg),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.go('/collection/${col.id}'),
                  child: Stack(fit: StackFit.expand, children: [
                    if (cover != null) RecipeImage(recipe: cover, cacheWidth: 500) else Container(color: tintFor(context, col.id)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black.withValues(alpha: cover != null ? 0.65 : 0.08)],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(iconFor(col.icon), color: cover != null ? Colors.white : scheme.onSurface, size: 22),
                        const SizedBox(height: 6),
                        Text(col.name, style: t.titleMedium?.copyWith(color: cover != null ? Colors.white : scheme.onSurface), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(items.isEmpty ? 'Vide' : plural(items.length, 'recette'), style: t.bodySmall?.copyWith(color: cover != null ? Colors.white70 : scheme.onSurfaceVariant)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TodayPlan extends StatelessWidget {
  const _TodayPlan({required this.entries, required this.byId});
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> byId;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final sorted = [...entries]..sort((a, b) => a.slot.index.compareTo(b.slot.index));
    return Wrap(spacing: 12, runSpacing: 12, children: [
      for (final e in sorted)
        Builder(builder: (context) {
          final r = e.recipeId == null ? null : byId[e.recipeId];
          return SizedBox(
            width: 320,
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: r != null ? RecipeImage(recipe: r, iconSize: 22, cacheWidth: 160) : const Icon(Icons.restaurant_rounded),
                  ),
                ),
                title: Text(r?.title ?? e.label ?? 'Repas', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                subtitle: Text(e.slot.label),
                trailing: r != null
                    ? IconButton(
                        tooltip: 'Mode cuisine',
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        onPressed: () => context.push('/cuisine/${r.id}'),
                      )
                    : null,
                onTap: r == null ? null : () => context.push('/recette/${r.id}'),
              ),
            ),
          );
        }),
    ]);
  }
}


/// Signale une nouvelle version (ou une mise à jour prête à installer).
class _UpdateNotice extends ConsumerWidget {
  const _UpdateNotice();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(servicesProvider).updates;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        if (!u.updateAvailable) return const SizedBox.shrink();
        final ready = u.phase == UpdatePhase.ready && u.canSelfInstall;
        if (u.canSelfInstall && !ready) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: InfoBanner(
            icon: Icons.system_update_alt_rounded,
            title: 'Nouvelle version ${u.latest!.version} disponible',
            message: ready ? 'Elle s\'installera au prochain lancement.' : 'Téléchargez-la depuis la page des versions.',
            trailing: TextButton(
              onPressed: () => ready ? u.installNow() : launchUrl(Uri.parse(u.latest!.pageUrl)),
              child: Text(ready ? 'Installer maintenant' : 'Télécharger'),
            ),
          ),
        );
      },
    );
  }
}
