import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/icons.dart';
import '../../domain/models.dart';

const collectionIconKeys = ['bookmark', 'favorite', 'bolt', 'sunday', 'party', 'test', 'savings', 'family', 'star', 'cake', 'grill', 'veggie'];
const collectionExamples = ['Recettes rapides', 'Recettes du dimanche', 'Pour recevoir', 'À tester', 'Économiques'];

/// Création ou modification d'une collection.
Future<RecipeCollection?> editCollectionDialog(BuildContext context, WidgetRef ref, [RecipeCollection? existing]) async {
  final name = TextEditingController(text: existing?.name);
  final desc = TextEditingController(text: existing?.description);
  var icon = existing?.icon ?? 'bookmark';
  final result = await showDialog<RecipeCollection>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(existing == null ? 'Nouvelle collection' : 'Modifier la collection'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Nom')),
            if (existing == null) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final ex in collectionExamples)
                  ActionChip(label: Text(ex), onPressed: () => setState(() => name.text = ex)),
              ]),
            ],
            const SizedBox(height: 14),
            TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description (facultatif)'), maxLines: 2),
            const SizedBox(height: 14),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in collectionIconKeys)
                ChoiceChip(
                  label: Icon(iconFor(k), size: 18),
                  selected: icon == k,
                  onSelected: (_) => setState(() => icon = k),
                ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              final col = existing ?? RecipeCollection(name: '');
              col.name = name.text.trim();
              col.description = desc.text.trim().isEmpty ? null : desc.text.trim();
              col.icon = icon;
              Navigator.pop(c, col);
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  if (result != null) await ref.read(servicesProvider).repo.saveCollection(result);
  return result;
}
