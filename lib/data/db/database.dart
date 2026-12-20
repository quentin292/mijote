/// Base de données SQLite locale (Drift).
///
/// Toutes les entités synchronisables portent :
/// - un identifiant UUID,
/// - `hlc` : horodatage logique hybride de la dernière modification,
/// - `deleted` : pierre tombale (suppression propagée à la synchronisation).
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'database.g.dart';

@DataClassName('RecipeRow')
class Recipes extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
  TextColumn get sourceUrl => text().nullable()();
  TextColumn get sourcePlatform => text().withDefault(const Constant('manual'))();
  TextColumn get sourceAuthor => text().nullable()();
  TextColumn get imageFile => text().nullable()();
  TextColumn get imageUrl => text().nullable()();
  TextColumn get videoUrl => text().nullable()();
  IntColumn get servings => integer().nullable()();
  IntColumn get prepMinutes => integer().nullable()();
  IntColumn get cookMinutes => integer().nullable()();
  IntColumn get totalMinutes => integer().nullable()();
  IntColumn get difficulty => integer().nullable()();
  IntColumn get rating => integer().nullable()();
  TextColumn get personalComment => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get extractionStatus => text().withDefault(const Constant('manual'))();
  TextColumn get extractionWarnings => text().withDefault(const Constant('[]'))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('IngredientRow')
class Ingredients extends Table {
  TextColumn get id => text()();
  TextColumn get recipeId => text().references(Recipes, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  RealColumn get quantity => real().nullable()();
  RealColumn get quantityMax => real().nullable()();
  TextColumn get unit => text().nullable()();
  TextColumn get name => text()();
  TextColumn get note => text().nullable()();
  TextColumn get section => text().nullable()();
  BoolColumn get uncertain => boolean().withDefault(const Constant(false))();
  TextColumn get raw => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('StepRow')
class Steps extends Table {
  TextColumn get id => text()();
  TextColumn get recipeId => text().references(Recipes, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get body => text()();
  TextColumn get section => text().nullable()();
  BoolColumn get uncertain => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CategoryRow')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('restaurant'))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RecipeCategoryRow')
class RecipeCategories extends Table {
  TextColumn get recipeId => text().references(Recipes, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId => text()();

  @override
  Set<Column> get primaryKey => {recipeId, categoryId};
}

@DataClassName('TagRow')
class Tags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RecipeTagRow')
class RecipeTags extends Table {
  TextColumn get recipeId => text().references(Recipes, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId => text()();

  @override
  Set<Column> get primaryKey => {recipeId, tagId};
}

@DataClassName('CollectionRow')
class Collections extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get icon => text().withDefault(const Constant('bookmark'))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CollectionRecipeRow')
class CollectionRecipes extends Table {
  TextColumn get collectionId => text().references(Collections, #id, onDelete: KeyAction.cascade)();
  TextColumn get recipeId => text()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {collectionId, recipeId};
}

/// Historique des réalisations (« J'ai cuisiné cette recette »).
@DataClassName('CookRow')
class CookHistory extends Table {
  TextColumn get id => text()();
  TextColumn get recipeId => text()();
  DateTimeColumn get cookedAt => dateTime()();
  IntColumn get rating => integer().nullable()();
  TextColumn get comment => text().nullable()();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Consultations récentes : propres à chaque appareil (non synchronisées).
@DataClassName('RecipeViewRow')
class RecipeViews extends Table {
  TextColumn get recipeId => text()();
  DateTimeColumn get lastViewedAt => dateTime()();
  IntColumn get viewCount => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {recipeId};
}

@DataClassName('MealPlanRow')
class MealPlan extends Table {
  TextColumn get id => text()();
  TextColumn get day => text()();
  TextColumn get slot => text()();
  TextColumn get recipeId => text().nullable()();
  TextColumn get label => text().nullable()();
  IntColumn get servings => integer().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ShoppingRow')
class ShoppingItems extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  RealColumn get quantity => real().nullable()();
  TextColumn get unit => text().nullable()();
  TextColumn get aisle => text().withDefault(const Constant('Autres'))();
  BoolColumn get checked => boolean().withDefault(const Constant(false))();
  TextColumn get sourceRecipeIds => text().withDefault(const Constant('[]'))();
  TextColumn get detail => text().nullable()();
  BoolColumn get manual => boolean().withDefault(const Constant(false))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Paramètres locaux (clé/valeur).
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Appareils appairés pour la synchronisation.
@DataClassName('SyncPeerRow')
class SyncPeers extends Table {
  TextColumn get deviceId => text()();
  TextColumn get name => text()();
  TextColumn get secret => text()();
  TextColumn get lastAddress => text().nullable()();
  IntColumn get lastPort => integer().nullable()();

  /// Plus grand HLC reçu de cet appareil.
  TextColumn get pulledUpTo => text().withDefault(const Constant(''))();

  /// Plus grand HLC local envoyé à cet appareil.
  TextColumn get pushedUpTo => text().withDefault(const Constant(''))();
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

/// Versions écartées lors d'un conflit : rien n'est jamais perdu.
@DataClassName('ConflictRow')
class SyncConflicts extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get title => text()();
  TextColumn get payload => text()();
  TextColumn get fromDevice => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [
  Recipes, Ingredients, Steps, Categories, RecipeCategories, Tags, RecipeTags,
  Collections, CollectionRecipes, CookHistory, RecipeViews, MealPlan,
  ShoppingItems, Settings, SyncPeers, SyncConflicts,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  static AppDatabase open(File file) => AppDatabase(NativeDatabase.createInBackground(
        file,
        setup: (db) {
          db.execute('PRAGMA journal_mode = WAL;');
          db.execute('PRAGMA foreign_keys = ON;');
          db.execute('PRAGMA synchronous = NORMAL;');
        },
      ));

  static AppDatabase memory() => AppDatabase(NativeDatabase.memory(
        setup: (db) => db.execute('PRAGMA foreign_keys = ON;'),
      ));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('CREATE INDEX idx_ing_recipe ON ingredients(recipe_id)');
          await customStatement('CREATE INDEX idx_steps_recipe ON steps(recipe_id)');
          await customStatement('CREATE INDEX idx_recipes_hlc ON recipes(hlc)');
          await customStatement('CREATE INDEX idx_plan_day ON meal_plan(day)');
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
