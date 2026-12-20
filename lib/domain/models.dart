/// Modèles métier de Clairemomix (indépendants de la base de données).
library;

import 'package:uuid/uuid.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

enum ExtractionStatus {
  complete('Extraction réussie'),
  partial('Extraction partielle'),
  incomplete('Informations à compléter'),
  manual('Saisie manuelle');

  const ExtractionStatus(this.label);
  final String label;

  static ExtractionStatus fromName(String? s) => ExtractionStatus.values
      .firstWhere((e) => e.name == s, orElse: () => ExtractionStatus.manual);
}

enum SourcePlatform {
  website('Site web'),
  instagram('Instagram'),
  tiktok('TikTok'),
  youtube('YouTube'),
  pinterest('Pinterest'),
  facebook('Facebook'),
  manual('Recette personnelle');

  const SourcePlatform(this.label);
  final String label;

  static SourcePlatform fromName(String? s) => SourcePlatform.values
      .firstWhere((e) => e.name == s, orElse: () => SourcePlatform.manual);
}

enum Difficulty {
  easy(1, 'Facile'),
  medium(2, 'Moyenne'),
  hard(3, 'Difficile');

  const Difficulty(this.value, this.label);
  final int value;
  final String label;

  static Difficulty? fromValue(int? v) =>
      Difficulty.values.where((d) => d.value == v).firstOrNull;
}

class Ingredient {
  Ingredient({
    String? id,
    this.quantity,
    this.quantityMax,
    this.unit,
    required this.name,
    this.note,
    this.section,
    this.uncertain = false,
    this.raw,
  }) : id = id ?? newId();

  final String id;
  double? quantity;
  double? quantityMax;

  /// Identifiant d'unité (voir units.dart) ou texte libre.
  String? unit;
  String name;
  String? note;
  String? section;
  bool uncertain;
  String? raw;

  Ingredient copy() => Ingredient(
        id: id,
        quantity: quantity,
        quantityMax: quantityMax,
        unit: unit,
        name: name,
        note: note,
        section: section,
        uncertain: uncertain,
        raw: raw,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'quantity': quantity,
        'quantityMax': quantityMax,
        'unit': unit,
        'name': name,
        'note': note,
        'section': section,
        'uncertain': uncertain,
        'raw': raw,
      };

  factory Ingredient.fromJson(Map<String, dynamic> j) => Ingredient(
        id: j['id'] as String?,
        quantity: (j['quantity'] as num?)?.toDouble(),
        quantityMax: (j['quantityMax'] as num?)?.toDouble(),
        unit: j['unit'] as String?,
        name: (j['name'] as String?) ?? '',
        note: j['note'] as String?,
        section: j['section'] as String?,
        uncertain: (j['uncertain'] as bool?) ?? false,
        raw: j['raw'] as String?,
      );
}

class RecipeStep {
  RecipeStep({String? id, required this.text, this.section, this.uncertain = false})
      : id = id ?? newId();

  final String id;
  String text;
  String? section;
  bool uncertain;

  RecipeStep copy() =>
      RecipeStep(id: id, text: text, section: section, uncertain: uncertain);

  Map<String, dynamic> toJson() =>
      {'id': id, 'text': text, 'section': section, 'uncertain': uncertain};

  factory RecipeStep.fromJson(Map<String, dynamic> j) => RecipeStep(
        id: j['id'] as String?,
        text: (j['text'] as String?) ?? '',
        section: j['section'] as String?,
        uncertain: (j['uncertain'] as bool?) ?? false,
      );
}

class Recipe {
  Recipe({
    String? id,
    this.title = '',
    this.description,
    this.sourceUrl,
    this.sourcePlatform = SourcePlatform.manual,
    this.sourceAuthor,
    this.imageFile,
    this.imageUrl,
    this.videoUrl,
    this.servings,
    this.prepMinutes,
    this.cookMinutes,
    this.totalMinutes,
    this.difficulty,
    this.rating,
    this.personalComment,
    this.notes,
    this.extractionStatus = ExtractionStatus.manual,
    List<String>? extractionWarnings,
    this.isFavorite = false,
    List<Ingredient>? ingredients,
    List<RecipeStep>? steps,
    Set<String>? categoryIds,
    Set<String>? tagIds,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.hlc = '',
    this.deleted = false,
  })  : id = id ?? newId(),
        extractionWarnings = extractionWarnings ?? [],
        ingredients = ingredients ?? [],
        steps = steps ?? [],
        categoryIds = categoryIds ?? {},
        tagIds = tagIds ?? {},
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  String? description;
  String? sourceUrl;
  SourcePlatform sourcePlatform;
  String? sourceAuthor;

  /// Nom du fichier image local (dans le dossier images de l'application).
  String? imageFile;

  /// URL d'origine de l'image (informative).
  String? imageUrl;
  String? videoUrl;
  int? servings;
  int? prepMinutes;
  int? cookMinutes;
  int? totalMinutes;
  int? difficulty;
  int? rating;
  String? personalComment;
  String? notes;
  ExtractionStatus extractionStatus;
  List<String> extractionWarnings;
  bool isFavorite;
  List<Ingredient> ingredients;
  List<RecipeStep> steps;
  Set<String> categoryIds;
  Set<String> tagIds;
  DateTime createdAt;
  DateTime updatedAt;
  String hlc;
  bool deleted;

  /// Temps total effectif : explicite, sinon préparation + cuisson.
  int? get effectiveTotalMinutes {
    if (totalMinutes != null && totalMinutes! > 0) return totalMinutes;
    if (prepMinutes == null && cookMinutes == null) return null;
    return (prepMinutes ?? 0) + (cookMinutes ?? 0);
  }

  Recipe copy() => Recipe.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'sourceUrl': sourceUrl,
        'sourcePlatform': sourcePlatform.name,
        'sourceAuthor': sourceAuthor,
        'imageFile': imageFile,
        'imageUrl': imageUrl,
        'videoUrl': videoUrl,
        'servings': servings,
        'prepMinutes': prepMinutes,
        'cookMinutes': cookMinutes,
        'totalMinutes': totalMinutes,
        'difficulty': difficulty,
        'rating': rating,
        'personalComment': personalComment,
        'notes': notes,
        'extractionStatus': extractionStatus.name,
        'extractionWarnings': extractionWarnings,
        'isFavorite': isFavorite,
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'steps': steps.map((e) => e.toJson()).toList(),
        'categoryIds': categoryIds.toList()..sort(),
        'tagIds': tagIds.toList()..sort(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'hlc': hlc,
        'deleted': deleted,
      };

  factory Recipe.fromJson(Map<String, dynamic> j) => Recipe(
        id: j['id'] as String?,
        title: (j['title'] as String?) ?? '',
        description: j['description'] as String?,
        sourceUrl: j['sourceUrl'] as String?,
        sourcePlatform: SourcePlatform.fromName(j['sourcePlatform'] as String?),
        sourceAuthor: j['sourceAuthor'] as String?,
        imageFile: j['imageFile'] as String?,
        imageUrl: j['imageUrl'] as String?,
        videoUrl: j['videoUrl'] as String?,
        servings: (j['servings'] as num?)?.toInt(),
        prepMinutes: (j['prepMinutes'] as num?)?.toInt(),
        cookMinutes: (j['cookMinutes'] as num?)?.toInt(),
        totalMinutes: (j['totalMinutes'] as num?)?.toInt(),
        difficulty: (j['difficulty'] as num?)?.toInt(),
        rating: (j['rating'] as num?)?.toInt(),
        personalComment: j['personalComment'] as String?,
        notes: j['notes'] as String?,
        extractionStatus:
            ExtractionStatus.fromName(j['extractionStatus'] as String?),
        extractionWarnings:
            ((j['extractionWarnings'] as List?) ?? const []).cast<String>(),
        isFavorite: (j['isFavorite'] as bool?) ?? false,
        ingredients: ((j['ingredients'] as List?) ?? const [])
            .map((e) => Ingredient.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        steps: ((j['steps'] as List?) ?? const [])
            .map((e) => RecipeStep.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        categoryIds:
            ((j['categoryIds'] as List?) ?? const []).cast<String>().toSet(),
        tagIds: ((j['tagIds'] as List?) ?? const []).cast<String>().toSet(),
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '')?.toLocal(),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

class Category {
  Category({String? id, required this.name, this.icon = 'restaurant', this.position = 0, this.hlc = '', this.deleted = false})
      : id = id ?? newId();
  final String id;
  String name;
  String icon;
  int position;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'icon': icon, 'position': position,
        'hlc': hlc, 'deleted': deleted,
      };
  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? '',
        icon: (j['icon'] as String?) ?? 'restaurant',
        position: (j['position'] as num?)?.toInt() ?? 0,
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

class Tag {
  Tag({String? id, required this.name, this.hlc = '', this.deleted = false})
      : id = id ?? newId();
  final String id;
  String name;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'hlc': hlc, 'deleted': deleted};
  factory Tag.fromJson(Map<String, dynamic> j) => Tag(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? '',
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

class RecipeCollection {
  RecipeCollection({
    String? id,
    required this.name,
    this.description,
    this.icon = 'bookmark',
    List<String>? recipeIds,
    DateTime? createdAt,
    this.hlc = '',
    this.deleted = false,
  })  : id = id ?? newId(),
        recipeIds = recipeIds ?? [],
        createdAt = createdAt ?? DateTime.now();
  final String id;
  String name;
  String? description;
  String icon;
  List<String> recipeIds;
  DateTime createdAt;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'description': description, 'icon': icon,
        'recipeIds': recipeIds, 'createdAt': createdAt.toUtc().toIso8601String(),
        'hlc': hlc, 'deleted': deleted,
      };
  factory RecipeCollection.fromJson(Map<String, dynamic> j) => RecipeCollection(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? '',
        description: j['description'] as String?,
        icon: (j['icon'] as String?) ?? 'bookmark',
        recipeIds: ((j['recipeIds'] as List?) ?? const []).cast<String>(),
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '')?.toLocal(),
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

class CookLog {
  CookLog({String? id, required this.recipeId, DateTime? cookedAt, this.rating, this.comment, this.hlc = '', this.deleted = false})
      : id = id ?? newId(),
        cookedAt = cookedAt ?? DateTime.now();
  final String id;
  final String recipeId;
  DateTime cookedAt;
  int? rating;
  String? comment;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() => {
        'id': id, 'recipeId': recipeId,
        'cookedAt': cookedAt.toUtc().toIso8601String(), 'rating': rating,
        'comment': comment, 'hlc': hlc, 'deleted': deleted,
      };
  factory CookLog.fromJson(Map<String, dynamic> j) => CookLog(
        id: j['id'] as String?,
        recipeId: j['recipeId'] as String,
        cookedAt: DateTime.tryParse(j['cookedAt'] as String? ?? '')?.toLocal(),
        rating: (j['rating'] as num?)?.toInt(),
        comment: j['comment'] as String?,
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

enum MealSlot {
  breakfast('Petit-déjeuner'),
  lunch('Déjeuner'),
  dinner('Dîner');

  const MealSlot(this.label);
  final String label;
  static MealSlot fromName(String? s) =>
      MealSlot.values.firstWhere((e) => e.name == s, orElse: () => MealSlot.dinner);
}

class MealPlanEntry {
  MealPlanEntry({
    String? id,
    required this.day,
    required this.slot,
    this.recipeId,
    this.label,
    this.servings,
    this.position = 0,
    this.hlc = '',
    this.deleted = false,
  }) : id = id ?? newId();
  final String id;

  /// Date au format AAAA-MM-JJ.
  String day;
  MealSlot slot;
  String? recipeId;

  /// Texte libre quand aucune recette n'est liée (ex. « Restaurant »).
  String? label;
  int? servings;
  int position;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() => {
        'id': id, 'day': day, 'slot': slot.name, 'recipeId': recipeId,
        'label': label, 'servings': servings, 'position': position,
        'hlc': hlc, 'deleted': deleted,
      };
  factory MealPlanEntry.fromJson(Map<String, dynamic> j) => MealPlanEntry(
        id: j['id'] as String?,
        day: j['day'] as String,
        slot: MealSlot.fromName(j['slot'] as String?),
        recipeId: j['recipeId'] as String?,
        label: j['label'] as String?,
        servings: (j['servings'] as num?)?.toInt(),
        position: (j['position'] as num?)?.toInt() ?? 0,
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}

class ShoppingItem {
  ShoppingItem({
    String? id,
    required this.name,
    this.quantity,
    this.unit,
    this.aisle = 'Autres',
    this.checked = false,
    List<String>? sourceRecipeIds,
    this.detail,
    this.manual = false,
    this.position = 0,
    this.hlc = '',
    this.deleted = false,
  })  : id = id ?? newId(),
        sourceRecipeIds = sourceRecipeIds ?? [];
  final String id;
  String name;
  double? quantity;
  String? unit;
  String aisle;
  bool checked;
  List<String> sourceRecipeIds;

  /// Quantités incompatibles non additionnées (ex. « + 1 boîte »).
  String? detail;
  bool manual;
  int position;
  String hlc;
  bool deleted;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'quantity': quantity, 'unit': unit,
        'aisle': aisle, 'checked': checked, 'sourceRecipeIds': sourceRecipeIds,
        'detail': detail, 'manual': manual, 'position': position, 'hlc': hlc,
        'deleted': deleted,
      };
  factory ShoppingItem.fromJson(Map<String, dynamic> j) => ShoppingItem(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? '',
        quantity: (j['quantity'] as num?)?.toDouble(),
        unit: j['unit'] as String?,
        aisle: (j['aisle'] as String?) ?? 'Autres',
        checked: (j['checked'] as bool?) ?? false,
        sourceRecipeIds:
            ((j['sourceRecipeIds'] as List?) ?? const []).cast<String>(),
        detail: j['detail'] as String?,
        manual: (j['manual'] as bool?) ?? false,
        position: (j['position'] as num?)?.toInt() ?? 0,
        hlc: (j['hlc'] as String?) ?? '',
        deleted: (j['deleted'] as bool?) ?? false,
      );
}
