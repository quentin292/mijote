import '../data/repository.dart';
import '../domain/models.dart';

/// Catégories et étiquettes proposées au premier lancement (modifiables).
const defaultCategories = <(String, String)>[
  ('Entrées', 'entree'),
  ('Plats', 'plat'),
  ('Desserts', 'dessert'),
  ('Petit-déjeuner', 'breakfast'),
  ('Apéritifs', 'aperitif'),
  ('Accompagnements', 'side'),
  ('Sauces', 'sauce'),
  ('Boissons', 'drink'),
  ('Pâtisseries', 'pastry'),
  ('Végétarien', 'veggie'),
];

const defaultTags = [
  'Poulet', 'Bœuf', 'Poisson', 'Pâtes', 'Riz', 'Chocolat', 'Rapide', 'Facile', 'Épicé', 'Végétarien',
];

Future<void> seedDefaultsIfNeeded(AppRepository repo) async {
  if (await repo.getSetting('seeded') == '1') return;
  final existing = await repo.loadCategories(includeDeleted: true);
  if (existing.isEmpty) {
    for (var i = 0; i < defaultCategories.length; i++) {
      final (name, icon) = defaultCategories[i];
      await repo.saveCategory(Category(id: 'cat-$icon', name: name, icon: icon, position: i));
    }
    for (final t in defaultTags) {
      await repo.saveTag(Tag(id: 'tag-${t.toLowerCase()}', name: t));
    }
  }
  await repo.setSetting('seeded', '1');
}
