import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/shopping_aggregator.dart';
import '../settings/collection_dialogs.dart';

/// Ajoute les ingrédients (mis à l'échelle) à la liste de courses.
Future<void> addRecipesToShopping(BuildContext context, WidgetRef ref, List<ShoppingSource> sources) async {
  final repo = ref.read(servicesProvider).repo;
  final existing = await repo.loadShopping();
  final incoming = aggregateIngredients(sources);
  if (incoming.isEmpty) {
    if (context.mounted) showMessage(context, 'Aucun ingrédient à ajouter.');
    return;
  }
  final merged = mergeIntoList(existing, incoming);
  await repo.replaceShopping(merged);
  if (context.mounted) {
    showMessage(context, '${plural(incoming.length, 'produit')} ajouté${incoming.length > 1 ? 's' : ''} à la liste de courses.',
        action: 'Voir', onAction: () => context.go('/courses'));
  }
}

/// Planifie une recette à une date et un repas.
Future<void> planRecipeDialog(BuildContext context, WidgetRef ref, Recipe recipe) async {
  var day = DateTime.now();
  var slot = DateTime.now().hour < 14 ? MealSlot.lunch : MealSlot.dinner;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Planifier'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(recipe.title, style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded),
              label: Text(formatDay(day)),
              onPressed: () async {
                final d = await showDatePicker(
                  context: c,
                  initialDate: day,
                  firstDate: DateTime.now().subtract(const Duration(days: 365)),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => day = d);
              },
            ),
            const SizedBox(height: 14),
            SegmentedButton<MealSlot>(
              segments: [for (final s in MealSlot.values) ButtonSegment(value: s, label: Text(s.label))],
              selected: {slot},
              onSelectionChanged: (v) => setState(() => slot = v.first),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Planifier')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await ref.read(servicesProvider).repo.savePlanEntry(MealPlanEntry(day: dayKey(day), slot: slot, recipeId: recipe.id));
  if (context.mounted) {
    showMessage(context, 'Prévu : ${slot.label.toLowerCase()}, ${formatDay(day).toLowerCase()}.',
        action: 'Planning', onAction: () => context.go('/planning'));
  }
}

/// Choix des collections contenant la recette.
Future<void> collectionsDialog(BuildContext context, WidgetRef ref, Recipe recipe) async {
  await showDialog<void>(
    context: context,
    builder: (c) => Consumer(builder: (c, ref, _) {
      final cols = ref.watch(collectionsProvider).value ?? const [];
      final repo = ref.read(servicesProvider).repo;
      return AlertDialog(
        title: const Text('Collections'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (cols.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Vous n\'avez pas encore de collection.'),
              ),
            for (final col in cols)
              CheckboxListTile(
                value: col.recipeIds.contains(recipe.id),
                title: Text(col.name),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => repo.setRecipeInCollection(col.id, recipe.id, v ?? false),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nouvelle collection'),
                onPressed: () async {
                  final col = await editCollectionDialog(c, ref);
                  if (col != null) await repo.setRecipeInCollection(col.id, recipe.id, true);
                },
              ),
            ),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Terminé'))],
      );
    }),
  );
}

/// « J'ai cuisiné cette recette » : date, note, commentaire.
Future<void> cookedDialog(BuildContext context, WidgetRef ref, Recipe recipe) async {
  var day = DateTime.now();
  int? rating = recipe.rating;
  final comment = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('J\'ai cuisiné cette recette'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded),
              label: Text(formatDay(day)),
              onPressed: () async {
                final d = await showDatePicker(context: c, initialDate: day, firstDate: DateTime(2000), lastDate: DateTime.now());
                if (d != null) setState(() => day = d);
              },
            ),
            const SizedBox(height: 16),
            Text('Ma note', style: Theme.of(c).textTheme.titleSmall),
            const SizedBox(height: 6),
            RatingStars(rating: rating, size: 30, onChanged: (v) => setState(() => rating = v)),
            const SizedBox(height: 16),
            TextField(
              controller: comment,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Commentaire (facultatif)', hintText: 'Un peu moins de sel la prochaine fois…'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final repo = ref.read(servicesProvider).repo;
  final now = DateTime.now();
  final cookedAt = DateTime(day.year, day.month, day.day, now.hour, now.minute);
  await repo.saveCookLog(CookLog(
    recipeId: recipe.id,
    cookedAt: cookedAt,
    rating: rating,
    comment: comment.text.trim().isEmpty ? null : comment.text.trim(),
  ));
  if (rating != recipe.rating) await repo.setRating(recipe.id, rating);
  if (context.mounted) showMessage(context, 'Ajouté à votre historique.');
}

/// Texte brut de la recette (copie dans le presse-papiers).
Future<void> copyRecipeText(BuildContext context, Recipe r, {double factor = 1}) async {
  final b = StringBuffer()..writeln(r.title)..writeln();
  if (r.servings != null) b.writeln('Pour ${(r.servings! * factor).round()} personnes');
  if (r.effectiveTotalMinutes != null) b.writeln('Temps total : ${formatMinutes(r.effectiveTotalMinutes)}');
  b..writeln()..writeln('Ingrédients :');
  for (final i in r.ingredients) {
    b.writeln('- ${formatIngredient(i, factor: factor)}${i.note != null ? ' (${i.note})' : ''}');
  }
  b..writeln()..writeln('Préparation :');
  for (var i = 0; i < r.steps.length; i++) {
    b.writeln('${i + 1}. ${r.steps[i].text}');
  }
  if (r.sourceUrl != null) b..writeln()..writeln('Source : ${r.sourceUrl}');
  await Clipboard.setData(ClipboardData(text: b.toString()));
  if (context.mounted) showMessage(context, 'Recette copiée dans le presse-papiers.');
}
