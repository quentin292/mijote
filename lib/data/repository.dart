/// Accès aux données : toutes les écritures passent par ici, ce qui garantit
/// l'horodatage (HLC) nécessaire à la synchronisation et aux sauvegardes.
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/utils/hlc.dart';
import '../domain/models.dart';
import 'db/database.dart';

/// Entité générique échangée lors d'une synchronisation ou d'une sauvegarde.
class SyncEntity {
  SyncEntity(this.type, this.id, this.hlc, this.deleted, this.data);
  final String type;
  final String id;
  final String hlc;
  final bool deleted;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {'type': type, 'id': id, 'hlc': hlc, 'deleted': deleted, 'data': data};
  factory SyncEntity.fromJson(Map<String, dynamic> j) => SyncEntity(
        j['type'] as String,
        j['id'] as String,
        j['hlc'] as String,
        (j['deleted'] as bool?) ?? false,
        Map<String, dynamic>.from(j['data'] as Map),
      );
}

class MergeReport {
  int applied = 0;
  int skipped = 0;
  int conflicts = 0;
  String maxHlc = '';
}

class EntityTypes {
  static const recipe = 'recipe';
  static const category = 'category';
  static const tag = 'tag';
  static const collection = 'collection';
  static const cook = 'cook';
  static const plan = 'plan';
  static const shopping = 'shopping';
  static const all = [category, tag, recipe, collection, cook, plan, shopping];
}

class AppRepository {
  AppRepository(this.db, this.deviceId) : hlc = Hlc(deviceId.substring(0, 8));

  final AppDatabase db;
  final String deviceId;
  final Hlc hlc;

  final _localChanges = StreamController<void>.broadcast();

  /// Émis après chaque modification locale (déclenche la synchronisation auto).
  Stream<void> get localChanges => _localChanges.stream;

  Future<void> init() async {
    // L'horloge reprend au-delà du plus grand horodatage connu.
    for (final table in ['recipes', 'categories', 'tags', 'collections', 'cook_history', 'meal_plan', 'shopping_items']) {
      final row = await db.customSelect('SELECT MAX(hlc) AS m FROM $table').getSingleOrNull();
      final m = row?.data['m'] as String?;
      if (m != null && m.isNotEmpty) hlc.receive(m);
    }
  }

  void _changed() => _localChanges.add(null);

  Stream<T> _watch<T>(Set<ResultSetImplementation> tables, Future<T> Function() load) async* {
    yield await load();
    await for (final _ in db.tableUpdates(TableUpdateQuery.onAllTables(tables))) {
      yield await load();
    }
  }

  // ---------------------------------------------------------------- Recettes

  Stream<List<Recipe>> watchRecipes() => _watch(
        {db.recipes, db.ingredients, db.steps, db.recipeCategories, db.recipeTags},
        () => loadRecipes(),
      );

  Future<List<Recipe>> loadRecipes({bool includeDeleted = false}) async {
    final q = db.select(db.recipes);
    if (!includeDeleted) q.where((r) => r.deleted.equals(false));
    final rows = await q.get();
    if (rows.isEmpty) return [];
    final ings = await (db.select(db.ingredients)..orderBy([(i) => OrderingTerm(expression: i.position)])).get();
    final steps = await (db.select(db.steps)..orderBy([(s) => OrderingTerm(expression: s.position)])).get();
    final cats = await db.select(db.recipeCategories).get();
    final tags = await db.select(db.recipeTags).get();
    final ingBy = <String, List<IngredientRow>>{};
    for (final i in ings) {
      ingBy.putIfAbsent(i.recipeId, () => []).add(i);
    }
    final stepBy = <String, List<StepRow>>{};
    for (final s in steps) {
      stepBy.putIfAbsent(s.recipeId, () => []).add(s);
    }
    final catBy = <String, Set<String>>{};
    for (final c in cats) {
      catBy.putIfAbsent(c.recipeId, () => {}).add(c.categoryId);
    }
    final tagBy = <String, Set<String>>{};
    for (final t in tags) {
      tagBy.putIfAbsent(t.recipeId, () => {}).add(t.tagId);
    }
    return rows
        .map((r) => _toRecipe(r, ingBy[r.id] ?? const [], stepBy[r.id] ?? const [], catBy[r.id] ?? {}, tagBy[r.id] ?? {}))
        .toList();
  }

  Future<Recipe?> getRecipe(String id) async {
    final row = await (db.select(db.recipes)..where((r) => r.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final ings = await (db.select(db.ingredients)
          ..where((i) => i.recipeId.equals(id))
          ..orderBy([(i) => OrderingTerm(expression: i.position)]))
        .get();
    final steps = await (db.select(db.steps)
          ..where((s) => s.recipeId.equals(id))
          ..orderBy([(s) => OrderingTerm(expression: s.position)]))
        .get();
    final cats = await (db.select(db.recipeCategories)..where((c) => c.recipeId.equals(id))).get();
    final tags = await (db.select(db.recipeTags)..where((t) => t.recipeId.equals(id))).get();
    return _toRecipe(row, ings, steps, cats.map((c) => c.categoryId).toSet(), tags.map((t) => t.tagId).toSet());
  }

  Stream<Recipe?> watchRecipe(String id) =>
      _watch({db.recipes, db.ingredients, db.steps, db.recipeCategories, db.recipeTags}, () => getRecipe(id));

  Recipe _toRecipe(RecipeRow r, List<IngredientRow> ings, List<StepRow> steps, Set<String> cats, Set<String> tags) => Recipe(
        id: r.id,
        title: r.title,
        description: r.description,
        sourceUrl: r.sourceUrl,
        sourcePlatform: SourcePlatform.fromName(r.sourcePlatform),
        sourceAuthor: r.sourceAuthor,
        imageFile: r.imageFile,
        imageUrl: r.imageUrl,
        videoUrl: r.videoUrl,
        servings: r.servings,
        prepMinutes: r.prepMinutes,
        cookMinutes: r.cookMinutes,
        totalMinutes: r.totalMinutes,
        difficulty: r.difficulty,
        rating: r.rating,
        personalComment: r.personalComment,
        notes: r.notes,
        extractionStatus: ExtractionStatus.fromName(r.extractionStatus),
        extractionWarnings: (jsonDecode(r.extractionWarnings) as List).cast<String>(),
        isFavorite: r.isFavorite,
        ingredients: ings
            .map((i) => Ingredient(
                  id: i.id,
                  quantity: i.quantity,
                  quantityMax: i.quantityMax,
                  unit: i.unit,
                  name: i.name,
                  note: i.note,
                  section: i.section,
                  uncertain: i.uncertain,
                  raw: i.raw,
                ))
            .toList(),
        steps: steps.map((s) => RecipeStep(id: s.id, text: s.body, section: s.section, uncertain: s.uncertain)).toList(),
        categoryIds: cats,
        tagIds: tags,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        hlc: r.hlc,
        deleted: r.deleted,
      );

  /// Enregistre la recette (création ou modification) de façon atomique.
  Future<void> saveRecipe(Recipe r, {bool stamp = true}) async {
    if (stamp) {
      r.hlc = hlc.now();
      r.updatedAt = DateTime.now();
    }
    await db.transaction(() => _writeRecipe(r));
    if (stamp) _changed();
  }

  Future<void> _writeRecipe(Recipe r) async {
    await db.into(db.recipes).insertOnConflictUpdate(RecipesCompanion.insert(
          id: r.id,
          title: r.title,
          description: Value(r.description),
          sourceUrl: Value(r.sourceUrl),
          sourcePlatform: Value(r.sourcePlatform.name),
          sourceAuthor: Value(r.sourceAuthor),
          imageFile: Value(r.imageFile),
          imageUrl: Value(r.imageUrl),
          videoUrl: Value(r.videoUrl),
          servings: Value(r.servings),
          prepMinutes: Value(r.prepMinutes),
          cookMinutes: Value(r.cookMinutes),
          totalMinutes: Value(r.totalMinutes),
          difficulty: Value(r.difficulty),
          rating: Value(r.rating),
          personalComment: Value(r.personalComment),
          notes: Value(r.notes),
          extractionStatus: Value(r.extractionStatus.name),
          extractionWarnings: Value(jsonEncode(r.extractionWarnings)),
          isFavorite: Value(r.isFavorite),
          createdAt: r.createdAt,
          updatedAt: r.updatedAt,
          hlc: r.hlc,
          deleted: Value(r.deleted),
        ));
    await (db.delete(db.ingredients)..where((i) => i.recipeId.equals(r.id))).go();
    await (db.delete(db.steps)..where((s) => s.recipeId.equals(r.id))).go();
    await (db.delete(db.recipeCategories)..where((c) => c.recipeId.equals(r.id))).go();
    await (db.delete(db.recipeTags)..where((t) => t.recipeId.equals(r.id))).go();
    await db.batch((b) {
      for (var i = 0; i < r.ingredients.length; i++) {
        final ing = r.ingredients[i];
        b.insert(db.ingredients, IngredientsCompanion.insert(
          id: ing.id,
          recipeId: r.id,
          position: i,
          quantity: Value(ing.quantity),
          quantityMax: Value(ing.quantityMax),
          unit: Value(ing.unit),
          name: ing.name,
          note: Value(ing.note),
          section: Value(ing.section),
          uncertain: Value(ing.uncertain),
          raw: Value(ing.raw),
        ), mode: InsertMode.insertOrReplace);
      }
      for (var i = 0; i < r.steps.length; i++) {
        final s = r.steps[i];
        b.insert(db.steps, StepsCompanion.insert(
          id: s.id, recipeId: r.id, position: i, body: s.text,
          section: Value(s.section), uncertain: Value(s.uncertain),
        ), mode: InsertMode.insertOrReplace);
      }
      for (final c in r.categoryIds) {
        b.insert(db.recipeCategories, RecipeCategoriesCompanion.insert(recipeId: r.id, categoryId: c), mode: InsertMode.insertOrIgnore);
      }
      for (final t in r.tagIds) {
        b.insert(db.recipeTags, RecipeTagsCompanion.insert(recipeId: r.id, tagId: t), mode: InsertMode.insertOrIgnore);
      }
    });
  }

  /// Suppression : la recette devient une « pierre tombale » pour que la
  /// suppression se propage, mais son contenu reste restaurable.
  Future<void> deleteRecipe(String id) async {
    final r = await getRecipe(id);
    if (r == null) return;
    r.deleted = true;
    await saveRecipe(r);
  }

  Future<void> restoreRecipe(String id) async {
    final r = await getRecipe(id);
    if (r == null) return;
    r.deleted = false;
    await saveRecipe(r);
  }

  Future<List<Recipe>> deletedRecipes() async =>
      (await loadRecipes(includeDeleted: true)).where((r) => r.deleted).toList();

  Future<void> toggleFavorite(String id) async {
    final r = await getRecipe(id);
    if (r == null) return;
    r.isFavorite = !r.isFavorite;
    await saveRecipe(r);
  }

  Future<void> setRating(String id, int? rating) async {
    final r = await getRecipe(id);
    if (r == null) return;
    r.rating = rating;
    await saveRecipe(r);
  }

  // --------------------------------------------------------- Consultations

  Future<void> markViewed(String recipeId) async {
    await db.customStatement(
      'INSERT INTO recipe_views (recipe_id, last_viewed_at, view_count) VALUES (?, ?, 1) '
      'ON CONFLICT(recipe_id) DO UPDATE SET last_viewed_at = excluded.last_viewed_at, view_count = view_count + 1',
      [recipeId, DateTime.now().millisecondsSinceEpoch ~/ 1000],
    );
    db.notifyUpdates({TableUpdate.onTable(db.recipeViews)});
  }

  Stream<List<RecipeViewRow>> watchViews() => (db.select(db.recipeViews)
        ..orderBy([(v) => OrderingTerm(expression: v.lastViewedAt, mode: OrderingMode.desc)]))
      .watch();

  // ------------------------------------------------------------ Catégories

  Stream<List<Category>> watchCategories() => (db.select(db.categories)
        ..where((c) => c.deleted.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.position), (c) => OrderingTerm(expression: c.name)]))
      .watch()
      .map((rows) => rows.map(_toCategory).toList());

  Future<List<Category>> loadCategories({bool includeDeleted = false}) async {
    final q = db.select(db.categories)..orderBy([(c) => OrderingTerm(expression: c.position)]);
    if (!includeDeleted) q.where((c) => c.deleted.equals(false));
    return (await q.get()).map(_toCategory).toList();
  }

  Category _toCategory(CategoryRow c) =>
      Category(id: c.id, name: c.name, icon: c.icon, position: c.position, hlc: c.hlc, deleted: c.deleted);

  Future<void> saveCategory(Category c, {bool stamp = true}) async {
    if (stamp) c.hlc = hlc.now();
    await db.into(db.categories).insertOnConflictUpdate(CategoriesCompanion.insert(
          id: c.id, name: c.name, icon: Value(c.icon), position: Value(c.position), hlc: c.hlc, deleted: Value(c.deleted)));
    if (stamp) _changed();
  }

  Future<void> deleteCategory(String id) async {
    final row = await (db.select(db.categories)..where((c) => c.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    final c = _toCategory(row)..deleted = true;
    await saveCategory(c);
  }

  Future<void> reorderCategories(List<Category> ordered) async {
    await db.transaction(() async {
      for (var i = 0; i < ordered.length; i++) {
        ordered[i].position = i;
        ordered[i].hlc = hlc.now();
        await saveCategory(ordered[i], stamp: false);
      }
    });
    _changed();
  }

  // ------------------------------------------------------------------ Tags

  Stream<List<Tag>> watchTags() => (db.select(db.tags)
        ..where((t) => t.deleted.equals(false))
        ..orderBy([(t) => OrderingTerm(expression: t.name)]))
      .watch()
      .map((rows) => rows.map((t) => Tag(id: t.id, name: t.name, hlc: t.hlc)).toList());

  Future<List<Tag>> loadTags({bool includeDeleted = false}) async {
    final q = db.select(db.tags);
    if (!includeDeleted) q.where((t) => t.deleted.equals(false));
    return (await q.get()).map((t) => Tag(id: t.id, name: t.name, hlc: t.hlc, deleted: t.deleted)).toList();
  }

  Future<void> saveTag(Tag t, {bool stamp = true}) async {
    if (stamp) t.hlc = hlc.now();
    await db.into(db.tags).insertOnConflictUpdate(
        TagsCompanion.insert(id: t.id, name: t.name, hlc: t.hlc, deleted: Value(t.deleted)));
    if (stamp) _changed();
  }

  Future<void> deleteTag(String id) async {
    final row = await (db.select(db.tags)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    await saveTag(Tag(id: row.id, name: row.name, deleted: true));
  }

  /// Trouve ou crée un tag par nom (insensible à la casse).
  Future<Tag> ensureTag(String name) async {
    final all = await loadTags();
    final existing = all.where((t) => t.name.toLowerCase() == name.trim().toLowerCase()).firstOrNull;
    if (existing != null) return existing;
    final t = Tag(name: name.trim());
    await saveTag(t);
    return t;
  }

  // ----------------------------------------------------------- Collections

  Stream<List<RecipeCollection>> watchCollections() =>
      _watch({db.collections, db.collectionRecipes}, () => loadCollections());

  Future<List<RecipeCollection>> loadCollections({bool includeDeleted = false}) async {
    final q = db.select(db.collections)..orderBy([(c) => OrderingTerm(expression: c.createdAt)]);
    if (!includeDeleted) q.where((c) => c.deleted.equals(false));
    final rows = await q.get();
    final links = await (db.select(db.collectionRecipes)..orderBy([(l) => OrderingTerm(expression: l.position)])).get();
    return rows
        .map((c) => RecipeCollection(
              id: c.id,
              name: c.name,
              description: c.description,
              icon: c.icon,
              createdAt: c.createdAt,
              recipeIds: links.where((l) => l.collectionId == c.id).map((l) => l.recipeId).toList(),
              hlc: c.hlc,
              deleted: c.deleted,
            ))
        .toList();
  }

  Future<void> saveCollection(RecipeCollection c, {bool stamp = true}) async {
    if (stamp) c.hlc = hlc.now();
    await db.transaction(() async {
      await db.into(db.collections).insertOnConflictUpdate(CollectionsCompanion.insert(
            id: c.id, name: c.name, description: Value(c.description), icon: Value(c.icon),
            createdAt: c.createdAt, hlc: c.hlc, deleted: Value(c.deleted)));
      await (db.delete(db.collectionRecipes)..where((l) => l.collectionId.equals(c.id))).go();
      for (var i = 0; i < c.recipeIds.length; i++) {
        await db.into(db.collectionRecipes).insert(
            CollectionRecipesCompanion.insert(collectionId: c.id, recipeId: c.recipeIds[i], position: Value(i)),
            mode: InsertMode.insertOrIgnore);
      }
    });
    if (stamp) _changed();
  }

  Future<void> deleteCollection(String id) async {
    final all = await loadCollections();
    final c = all.where((c) => c.id == id).firstOrNull;
    if (c == null) return;
    c.deleted = true;
    await saveCollection(c);
  }

  Future<void> setRecipeInCollection(String collectionId, String recipeId, bool include) async {
    final all = await loadCollections();
    final c = all.where((c) => c.id == collectionId).firstOrNull;
    if (c == null) return;
    if (include && !c.recipeIds.contains(recipeId)) c.recipeIds.add(recipeId);
    if (!include) c.recipeIds.remove(recipeId);
    await saveCollection(c);
  }

  // ------------------------------------------------------------ Historique

  Stream<List<CookLog>> watchCookLogs() => (db.select(db.cookHistory)
        ..where((c) => c.deleted.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.cookedAt, mode: OrderingMode.desc)]))
      .watch()
      .map((rows) => rows.map(_toCook).toList());

  CookLog _toCook(CookRow c) => CookLog(
      id: c.id, recipeId: c.recipeId, cookedAt: c.cookedAt, rating: c.rating, comment: c.comment, hlc: c.hlc, deleted: c.deleted);

  Future<void> saveCookLog(CookLog l, {bool stamp = true}) async {
    if (stamp) l.hlc = hlc.now();
    await db.into(db.cookHistory).insertOnConflictUpdate(CookHistoryCompanion.insert(
          id: l.id, recipeId: l.recipeId, cookedAt: l.cookedAt, rating: Value(l.rating),
          comment: Value(l.comment), hlc: l.hlc, deleted: Value(l.deleted)));
    if (stamp) _changed();
  }

  Future<void> deleteCookLog(CookLog l) async {
    l.deleted = true;
    await saveCookLog(l);
  }

  // --------------------------------------------------------------- Planning

  Stream<List<MealPlanEntry>> watchPlan(String fromDay, String toDay) => (db.select(db.mealPlan)
        ..where((m) => m.deleted.equals(false) & m.day.isBiggerOrEqualValue(fromDay) & m.day.isSmallerOrEqualValue(toDay))
        ..orderBy([(m) => OrderingTerm(expression: m.day), (m) => OrderingTerm(expression: m.position)]))
      .watch()
      .map((rows) => rows.map(_toPlan).toList());

  Future<List<MealPlanEntry>> loadPlan(String fromDay, String toDay) async => (await (db.select(db.mealPlan)
            ..where((m) => m.deleted.equals(false) & m.day.isBiggerOrEqualValue(fromDay) & m.day.isSmallerOrEqualValue(toDay)))
          .get())
      .map(_toPlan)
      .toList();

  MealPlanEntry _toPlan(MealPlanRow m) => MealPlanEntry(
      id: m.id, day: m.day, slot: MealSlot.fromName(m.slot), recipeId: m.recipeId, label: m.label,
      servings: m.servings, position: m.position, hlc: m.hlc, deleted: m.deleted);

  Future<void> savePlanEntry(MealPlanEntry e, {bool stamp = true}) async {
    if (stamp) e.hlc = hlc.now();
    await db.into(db.mealPlan).insertOnConflictUpdate(MealPlanCompanion.insert(
          id: e.id, day: e.day, slot: e.slot.name, recipeId: Value(e.recipeId), label: Value(e.label),
          servings: Value(e.servings), position: Value(e.position), hlc: e.hlc, deleted: Value(e.deleted)));
    if (stamp) _changed();
  }

  Future<void> deletePlanEntry(MealPlanEntry e) async {
    e.deleted = true;
    await savePlanEntry(e);
  }

  // ------------------------------------------------------ Liste de courses

  Stream<List<ShoppingItem>> watchShopping() => (db.select(db.shoppingItems)
        ..where((s) => s.deleted.equals(false))
        ..orderBy([(s) => OrderingTerm(expression: s.position)]))
      .watch()
      .map((rows) => rows.map(_toShopping).toList());

  Future<List<ShoppingItem>> loadShopping() async =>
      (await (db.select(db.shoppingItems)..where((s) => s.deleted.equals(false))..orderBy([(s) => OrderingTerm(expression: s.position)])).get())
          .map(_toShopping)
          .toList();

  ShoppingItem _toShopping(ShoppingRow s) => ShoppingItem(
      id: s.id, name: s.name, quantity: s.quantity, unit: s.unit, aisle: s.aisle, checked: s.checked,
      sourceRecipeIds: (jsonDecode(s.sourceRecipeIds) as List).cast<String>(), detail: s.detail,
      manual: s.manual, position: s.position, hlc: s.hlc, deleted: s.deleted);

  Future<void> saveShoppingItem(ShoppingItem s, {bool stamp = true}) async {
    if (stamp) s.hlc = hlc.now();
    await db.into(db.shoppingItems).insertOnConflictUpdate(ShoppingItemsCompanion.insert(
          id: s.id, name: s.name, quantity: Value(s.quantity), unit: Value(s.unit), aisle: Value(s.aisle),
          checked: Value(s.checked), sourceRecipeIds: Value(jsonEncode(s.sourceRecipeIds)), detail: Value(s.detail),
          manual: Value(s.manual), position: Value(s.position), hlc: s.hlc, deleted: Value(s.deleted)));
    if (stamp) _changed();
  }

  Future<void> saveShoppingItems(List<ShoppingItem> items) async {
    await db.transaction(() async {
      for (final s in items) {
        await saveShoppingItem(s);
      }
    });
  }

  Future<void> replaceShopping(List<ShoppingItem> items) async {
    await db.transaction(() async {
      for (final s in items) {
        s.hlc = hlc.now();
        await saveShoppingItem(s, stamp: false);
      }
    });
    _changed();
  }

  Future<void> deleteShoppingItems(Iterable<ShoppingItem> items) async {
    await db.transaction(() async {
      for (final s in items) {
        s.deleted = true;
        s.hlc = hlc.now();
        await saveShoppingItem(s, stamp: false);
      }
    });
    _changed();
  }

  // ------------------------------------------------------------ Paramètres

  Future<String?> getSetting(String key) async =>
      (await (db.select(db.settings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setSetting(String key, String value) =>
      db.into(db.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  Stream<Map<String, String>> watchSettings() =>
      db.select(db.settings).watch().map((rows) => {for (final r in rows) r.key: r.value});

  // -------------------------------------------- Export / fusion (sync, backup)

  /// Toutes les entités modifiées après [sinceHlc] (toutes si vide).
  Future<List<SyncEntity>> changesSince(String sinceHlc) async {
    final out = <SyncEntity>[];
    bool after(String h) => sinceHlc.isEmpty || h.compareTo(sinceHlc) > 0;
    for (final c in await loadCategories(includeDeleted: true)) {
      if (after(c.hlc)) out.add(SyncEntity(EntityTypes.category, c.id, c.hlc, c.deleted, c.toJson()));
    }
    for (final t in await loadTags(includeDeleted: true)) {
      if (after(t.hlc)) out.add(SyncEntity(EntityTypes.tag, t.id, t.hlc, t.deleted, t.toJson()));
    }
    for (final r in await loadRecipes(includeDeleted: true)) {
      if (after(r.hlc)) out.add(SyncEntity(EntityTypes.recipe, r.id, r.hlc, r.deleted, r.toJson()));
    }
    for (final c in await loadCollections(includeDeleted: true)) {
      if (after(c.hlc)) out.add(SyncEntity(EntityTypes.collection, c.id, c.hlc, c.deleted, c.toJson()));
    }
    for (final row in await db.select(db.cookHistory).get()) {
      final l = _toCook(row);
      if (after(l.hlc)) out.add(SyncEntity(EntityTypes.cook, l.id, l.hlc, l.deleted, l.toJson()));
    }
    for (final row in await db.select(db.mealPlan).get()) {
      final e = _toPlan(row);
      if (after(e.hlc)) out.add(SyncEntity(EntityTypes.plan, e.id, e.hlc, e.deleted, e.toJson()));
    }
    for (final row in await db.select(db.shoppingItems).get()) {
      final s = _toShopping(row);
      if (after(s.hlc)) out.add(SyncEntity(EntityTypes.shopping, s.id, s.hlc, s.deleted, s.toJson()));
    }
    return out;
  }

  Future<String?> _currentHlc(String type, String id) async {
    final table = switch (type) {
      EntityTypes.recipe => 'recipes',
      EntityTypes.category => 'categories',
      EntityTypes.tag => 'tags',
      EntityTypes.collection => 'collections',
      EntityTypes.cook => 'cook_history',
      EntityTypes.plan => 'meal_plan',
      EntityTypes.shopping => 'shopping_items',
      _ => null,
    };
    if (table == null) return null;
    final row = await db.customSelect('SELECT hlc FROM $table WHERE id = ?', variables: [Variable(id)]).getSingleOrNull();
    return row?.data['hlc'] as String?;
  }

  /// Fusionne des entités distantes (synchronisation ou restauration).
  ///
  /// Règle : la version la plus récente (HLC) gagne. Si une recette a été
  /// modifiée des deux côtés depuis la dernière synchronisation, la version
  /// perdante est conservée dans la table des conflits, consultable et
  /// restaurable depuis les paramètres.
  Future<MergeReport> mergeEntities(List<SyncEntity> incoming, {required String fromDevice, String lastSyncedLocalHlc = ''}) async {
    final report = MergeReport();
    // Les catégories/tags d'abord, puis le reste.
    incoming.sort((a, b) => EntityTypes.all.indexOf(a.type).compareTo(EntityTypes.all.indexOf(b.type)));
    await db.transaction(() async {
      for (final e in incoming) {
        hlc.receive(e.hlc);
        if (e.hlc.compareTo(report.maxHlc) > 0) report.maxHlc = e.hlc;
        final local = await _currentHlc(e.type, e.id);
        if (local != null && local.compareTo(e.hlc) >= 0) {
          // Version locale plus récente ou identique.
          if (local != e.hlc && e.type == EntityTypes.recipe && !e.deleted &&
              lastSyncedLocalHlc.isNotEmpty && local.compareTo(lastSyncedLocalHlc) > 0) {
            await _saveConflict(e, fromDevice);
            report.conflicts++;
          }
          report.skipped++;
          continue;
        }
        if (local != null && e.type == EntityTypes.recipe &&
            lastSyncedLocalHlc.isNotEmpty && local.compareTo(lastSyncedLocalHlc) > 0) {
          // Modification locale concurrente : on garde une copie de la version locale.
          final mine = await getRecipe(e.id);
          if (mine != null && !mine.deleted) {
            await _saveConflict(SyncEntity(EntityTypes.recipe, mine.id, mine.hlc, false, mine.toJson()), deviceId);
            report.conflicts++;
          }
        }
        await _applyEntity(e);
        report.applied++;
      }
    });
    if (report.applied > 0) {
      db.notifyUpdates({
        for (final TableInfo t in [db.recipes, db.categories, db.tags, db.collections, db.cookHistory, db.mealPlan, db.shoppingItems])
          TableUpdate.onTable(t),
      });
    }
    return report;
  }

  Future<void> _saveConflict(SyncEntity e, String fromDevice) async {
    await db.into(db.syncConflicts).insert(SyncConflictsCompanion.insert(
          id: newId(),
          entityType: e.type,
          entityId: e.id,
          title: (e.data['title'] as String?) ?? 'Recette',
          payload: jsonEncode(e.data),
          fromDevice: fromDevice,
          createdAt: DateTime.now(),
        ));
  }

  Future<void> _applyEntity(SyncEntity e) async {
    switch (e.type) {
      case EntityTypes.recipe:
        await _writeRecipe(Recipe.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted);
      case EntityTypes.category:
        await saveCategory(Category.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
      case EntityTypes.tag:
        await saveTag(Tag.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
      case EntityTypes.collection:
        await saveCollection(RecipeCollection.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
      case EntityTypes.cook:
        await saveCookLog(CookLog.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
      case EntityTypes.plan:
        await savePlanEntry(MealPlanEntry.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
      case EntityTypes.shopping:
        await saveShoppingItem(ShoppingItem.fromJson(e.data)..hlc = e.hlc..deleted = e.deleted, stamp: false);
    }
  }

  Stream<List<ConflictRow>> watchConflicts() => (db.select(db.syncConflicts)
        ..where((c) => c.resolved.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.createdAt, mode: OrderingMode.desc)]))
      .watch();

  /// Restaure la version écartée comme nouvelle version de la recette.
  Future<void> restoreConflict(ConflictRow c) async {
    final r = Recipe.fromJson(jsonDecode(c.payload) as Map<String, dynamic>);
    r.deleted = false;
    await saveRecipe(r);
    await dismissConflict(c);
  }

  /// Conserve la version écartée comme recette séparée.
  Future<void> keepConflictAsCopy(ConflictRow c) async {
    final src = Recipe.fromJson(jsonDecode(c.payload) as Map<String, dynamic>);
    final copy = Recipe.fromJson({...src.toJson(), 'id': newId(), 'title': '${src.title} (copie)'});
    copy.ingredients = src.ingredients.map((i) => Ingredient.fromJson({...i.toJson(), 'id': newId()})).toList();
    copy.steps = src.steps.map((s) => RecipeStep.fromJson({...s.toJson(), 'id': newId()})).toList();
    await saveRecipe(copy);
    await dismissConflict(c);
  }

  Future<void> dismissConflict(ConflictRow c) async {
    await (db.update(db.syncConflicts)..where((x) => x.id.equals(c.id))).write(const SyncConflictsCompanion(resolved: Value(true)));
  }

  // -------------------------------------------------------- Pairs de sync

  Stream<List<SyncPeerRow>> watchPeers() => db.select(db.syncPeers).watch();
  Future<List<SyncPeerRow>> loadPeers() => db.select(db.syncPeers).get();
  Future<SyncPeerRow?> getPeer(String id) =>
      (db.select(db.syncPeers)..where((p) => p.deviceId.equals(id))).getSingleOrNull();
  Future<void> savePeer(SyncPeersCompanion p) => db.into(db.syncPeers).insertOnConflictUpdate(p);
  Future<void> updatePeer(String id, SyncPeersCompanion p) =>
      (db.update(db.syncPeers)..where((x) => x.deviceId.equals(id))).write(p);
  Future<void> deletePeer(String id) => (db.delete(db.syncPeers)..where((p) => p.deviceId.equals(id))).go();

  /// Toutes les images référencées par les recettes (y compris supprimées).
  Future<Set<String>> referencedImages() async {
    final rows = await db.customSelect('SELECT DISTINCT image_file FROM recipes WHERE image_file IS NOT NULL').get();
    return rows.map((r) => r.data['image_file'] as String).toSet();
  }

  Future<void> dispose() async {
    await _localChanges.close();
  }
}
