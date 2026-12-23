import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_palette.dart';
import '../data/db/database.dart';
import '../domain/models.dart';
import '../domain/search.dart';
import 'services.dart';

final servicesProvider = Provider<AppServices>((ref) => throw UnimplementedError('Services non initialisés'));

final recipesProvider = StreamProvider<List<Recipe>>((ref) => ref.watch(servicesProvider).repo.watchRecipes());

final recipeProvider = StreamProvider.family<Recipe?, String>(
    (ref, id) => ref.watch(servicesProvider).repo.watchRecipe(id));

final categoriesProvider = StreamProvider<List<Category>>((ref) => ref.watch(servicesProvider).repo.watchCategories());

final tagsProvider = StreamProvider<List<Tag>>((ref) => ref.watch(servicesProvider).repo.watchTags());

final collectionsProvider =
    StreamProvider<List<RecipeCollection>>((ref) => ref.watch(servicesProvider).repo.watchCollections());

final cookLogsProvider = StreamProvider<List<CookLog>>((ref) => ref.watch(servicesProvider).repo.watchCookLogs());

final viewsProvider = StreamProvider<List<RecipeViewRow>>((ref) => ref.watch(servicesProvider).repo.watchViews());

final shoppingProvider = StreamProvider<List<ShoppingItem>>((ref) => ref.watch(servicesProvider).repo.watchShopping());

final settingsProvider = StreamProvider<Map<String, String>>((ref) => ref.watch(servicesProvider).repo.watchSettings());

final peersProvider = StreamProvider<List<SyncPeerRow>>((ref) => ref.watch(servicesProvider).repo.watchPeers());

final conflictsProvider = StreamProvider<List<ConflictRow>>((ref) => ref.watch(servicesProvider).repo.watchConflicts());

final planProvider = StreamProvider.family<List<MealPlanEntry>, (String, String)>(
    (ref, range) => ref.watch(servicesProvider).repo.watchPlan(range.$1, range.$2));

final themeModeProvider = Provider<ThemeMode>((ref) {
  final s = ref.watch(settingsProvider).value ?? const {};
  return switch (s['ui.theme']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
});

/// Claude est-il activé sur cet appareil ? (réglage local, non synchronisé)
final claudeEnabledProvider = Provider<bool>(
    (ref) => (ref.watch(settingsProvider).value ?? const {})['claude.enabled'] == '1');

/// Palette de couleurs choisie sur cet appareil (réglage local, non synchronisé).
final paletteProvider = Provider<AppPalette>((ref) {
  final s = ref.watch(settingsProvider).value ?? const {};
  return AppPalette.fromName(s['ui.palette']);
});

/// Recettes indexées par identifiant (non supprimées).
final recipeMapProvider = Provider<Map<String, Recipe>>((ref) {
  final list = ref.watch(recipesProvider).value ?? const [];
  return {for (final r in list) r.id: r};
});

/// Nombre de réalisations par recette.
final cookCountsProvider = Provider<Map<String, int>>((ref) {
  final logs = ref.watch(cookLogsProvider).value ?? const [];
  final m = <String, int>{};
  for (final l in logs) {
    m[l.recipeId] = (m[l.recipeId] ?? 0) + 1;
  }
  return m;
});

/// Dernière réalisation par recette.
final lastCookedProvider = Provider<Map<String, DateTime>>((ref) {
  final logs = ref.watch(cookLogsProvider).value ?? const [];
  final m = <String, DateTime>{};
  for (final l in logs) {
    final cur = m[l.recipeId];
    if (cur == null || l.cookedAt.isAfter(cur)) m[l.recipeId] = l.cookedAt;
  }
  return m;
});

final searchContextProvider = Provider<SearchContext>((ref) {
  final cats = ref.watch(categoriesProvider).value ?? const [];
  final tags = ref.watch(tagsProvider).value ?? const [];
  return SearchContext(
    categoryNames: {for (final c in cats) c.id: c.name},
    tagNames: {for (final t in tags) t.id: t.name},
    collections: ref.watch(collectionsProvider).value ?? const [],
    cookCounts: ref.watch(cookCountsProvider),
  );
});

/// Noms d'ingrédients connus dans la bibliothèque (pour l'autocomplétion).
final knownIngredientsProvider = Provider<List<String>>((ref) {
  final recipes = ref.watch(recipesProvider).value ?? const [];
  final seen = <String, String>{};
  for (final r in recipes) {
    for (final i in r.ingredients) {
      final n = i.name.trim();
      if (n.isEmpty || n.length > 40) continue;
      seen.putIfAbsent(n.toLowerCase(), () => n);
    }
  }
  final list = seen.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return list;
});
