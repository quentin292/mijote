/// Import d'un lien confié à l'ordinateur depuis la page web (iPhone).
///
/// La page importe elle-même ce qu'elle peut. Pour une vidéo TikTok ou
/// Instagram, qu'un navigateur n'a pas le droit de lire, l'utilisateur peut
/// préférer l'ordinateur : la page enregistre une fiche provisoire, que la
/// synchronisation lui transmet ; il fait l'import et complète la même fiche.
library;

import '../data/image_store.dart';
import '../data/repository.dart';
import '../domain/models.dart';
import 'import_service.dart';
import 'photo_search.dart';
import 'platform.dart';

const pendingImportNotice = 'En attente de votre ordinateur : la recette sera complétée dès que Clairemomix y sera ouvert.';

bool isPendingImport(Recipe r) => r.extractionWarnings.contains(pendingImportNotice);

/// Enregistre la fiche provisoire de [url], ou renvoie la recette qui a déjà ce
/// lien. Une fiche restée vide après un import raté est redemandée.
Future<Recipe> requestImport(AppRepository repo, String url) async {
  final known = (await repo.loadRecipes()).where((r) => r.sourceUrl == url).firstOrNull;
  if (known != null) {
    if (known.ingredients.isEmpty && known.steps.isEmpty && !isPendingImport(known)) {
      known
        ..extractionStatus = ExtractionStatus.incomplete
        ..extractionWarnings = [pendingImportNotice];
      await repo.saveRecipe(known);
    }
    return known;
  }
  final platform = detectPlatform(url);
  final r = Recipe(
    title: 'Recette ${platform == SourcePlatform.website ? Uri.parse(url).host.replaceFirst('www.', '') : platform.label} à compléter',
    sourceUrl: url,
    sourcePlatform: platform,
    extractionStatus: ExtractionStatus.incomplete,
    extractionWarnings: [pendingImportNotice],
  );
  await repo.saveRecipe(r);
  return r;
}

/// Catégories de l'utilisateur qui correspondent à un import.
Set<String> categoriesFor(ImportDraft draft, List<Category> categories) {
  final proposed = {for (final c in categories) if (draft.categories.contains(c.name)) c.id};
  final hint = draft.categoryHint?.toLowerCase();
  if (proposed.isNotEmpty || hint == null) return proposed;
  return {
    for (final c in categories)
      if (_matches(hint, c.name.toLowerCase())) c.id,
  };
}

bool _matches(String hint, String name) =>
    hint.contains(name) || name.contains(hint) || (hint.startsWith('plat') && name == 'plats') || (hint.contains('dessert') && name == 'desserts');

/// Fait les imports demandés depuis l'iPhone. Une fiche dont l'import échoue
/// garde son lien et le message d'erreur, et n'est pas retentée.
Future<void> completePendingImports(AppRepository repo, ImageStore images, Future<ImportService> Function() importer,
    {Future<PhotoSearch> Function()? photos}) async {
  for (final asked in (await repo.loadRecipes()).where(isPendingImport)) {
    final draft = await (await importer()).importUrl(asked.sourceUrl!);
    final current = await repo.getRecipe(asked.id);
    // Supprimée ou complétée à la main pendant l'import.
    if (current == null || current.deleted || !isPendingImport(current)) continue;
    final found = draft.recipe;
    final tags = {...current.tagIds};
    for (final name in draft.mainIngredients) {
      tags.add((await repo.ensureTag(name)).id);
    }
    final done = Recipe.fromJson({
      ...found.toJson(),
      'id': current.id,
      'createdAt': current.createdAt.toUtc().toIso8601String(),
      'title': found.title.isEmpty || current.title != asked.title ? current.title : found.title,
      'isFavorite': current.isFavorite,
      'rating': current.rating,
      'personalComment': current.personalComment,
    })
      ..categoryIds = {...current.categoryIds, ...categoriesFor(draft, await repo.loadCategories())}
      ..tagIds = tags
      ..extractionWarnings = [?draft.errorMessage, ...found.extractionWarnings];
    final photo = draft.imageBytes;
    if (photo != null) done.imageFile = await images.save(photo);
    // Sans image d'origine, une vraie photo du plat ; sinon l'app le dessine.
    if (done.imageFile == null && photos != null && found.title.isNotEmpty) {
      final sure = await (await photos()).findSure(found.title);
      if (sure != null) {
        done
          ..imageFile = await images.save(sure.bytes)
          ..notes = [?done.notes, sure.credit].join('\n');
      }
    }
    await repo.saveRecipe(done);
  }
}
