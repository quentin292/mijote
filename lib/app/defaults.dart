import '../core/utils/hlc.dart';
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
    // Horodatage minimal : sur un nouvel appareil, ces valeurs par défaut ne
    // doivent pas remplacer les catégories déjà modifiées sur un autre.
    final oldest = Hlc.format(0, 0, repo.deviceId);
    for (var i = 0; i < defaultCategories.length; i++) {
      final (name, icon) = defaultCategories[i];
      await repo.saveCategory(Category(id: 'cat-$icon', name: name, icon: icon, position: i, hlc: oldest), stamp: false);
    }
    for (final t in defaultTags) {
      await repo.saveTag(Tag(id: 'tag-${t.toLowerCase()}', name: t, hlc: oldest), stamp: false);
    }
  }
  await repo.setSetting('seeded', '1');
}
