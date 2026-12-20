/// Rayons de magasin pour organiser la liste de courses.
library;

import '../core/utils/text.dart';

const aisles = <String>[
  'Fruits et légumes',
  'Boucherie et poissonnerie',
  'Crèmerie et œufs',
  'Boulangerie',
  'Épicerie salée',
  'Épicerie sucrée',
  'Épices et condiments',
  'Surgelés',
  'Boissons',
  'Autres',
];

const Map<String, List<String>> _keywords = {
  'Fruits et légumes': [
    'tomate', 'oignon', 'echalote', 'ail', 'carotte', 'courgette', 'aubergine',
    'poivron', 'salade', 'laitue', 'epinard', 'pomme de terre', 'patate',
    'champignon', 'citron', 'orange', 'pomme', 'poire', 'banane', 'fraise',
    'framboise', 'myrtille', 'avocat', 'concombre', 'brocoli', 'chou', 'poireau',
    'celeri', 'persil', 'coriandre', 'basilic', 'menthe', 'ciboulette', 'thym',
    'romarin', 'gingembre', 'courge', 'potiron', 'butternut', 'haricot vert',
    'petit pois', 'radis', 'betterave', 'mangue', 'ananas', 'kiwi', 'raisin',
    'cerise', 'peche', 'abricot', 'fenouil', 'asperge', 'artichaut', 'roquette',
    'mache', 'citron vert', 'lime', 'piment', 'aneth', 'estragon', 'navet',
    'patate douce', 'mais', 'endive', 'fruit', 'legume',
  ],
  'Boucherie et poissonnerie': [
    'poulet', 'boeuf', 'veau', 'porc', 'agneau', 'canard', 'dinde', 'lardon',
    'jambon', 'bacon', 'saucisse', 'chorizo', 'steak', 'viande', 'hache',
    'escalope', 'cuisse', 'filet mignon', 'cote', 'roti', 'saumon', 'thon',
    'cabillaud', 'crevette', 'poisson', 'moule', 'colin', 'merlu', 'truite',
    'sardine', 'maquereau', 'calamar', 'noix de saint jacques', 'lieu',
    'blanc de poulet', 'magret', 'merguez', 'pancetta', 'gesier',
  ],
  'Crèmerie et œufs': [
    'oeuf', 'lait', 'beurre', 'creme', 'fromage', 'yaourt', 'parmesan',
    'mozzarella', 'emmental', 'gruyere', 'comte', 'chevre', 'feta', 'ricotta',
    'mascarpone', 'fromage blanc', 'skyr', 'burrata', 'cheddar', 'reblochon',
    'roquefort', 'gorgonzola', 'creme fraiche', 'petit suisse',
  ],
  'Boulangerie': [
    'pain', 'baguette', 'brioche', 'pate feuilletee', 'pate brisee',
    'pate sablee', 'pate a pizza', 'tortilla', 'wrap', 'pita', 'chapelure',
    'biscotte', 'pain de mie', 'burger',
  ],
  'Épicerie salée': [
    'pate', 'pates', 'spaghetti', 'tagliatelle', 'penne', 'riz', 'semoule',
    'quinoa', 'lentille', 'pois chiche', 'haricot', 'farine', 'huile',
    'vinaigre', 'bouillon', 'concentre de tomate', 'coulis', 'conserve',
    'olive', 'cornichon', 'capre', 'sauce soja', 'lait de coco', 'nouille',
    'boulgour', 'maizena', 'fecule', 'levure', 'noix', 'amande', 'noisette',
    'pignon', 'cacahuete', 'graine', 'sesame', 'pulpe de tomate', 'tomate concassee',
  ],
  'Épicerie sucrée': [
    'sucre', 'chocolat', 'cacao', 'miel', 'confiture', 'vanille', 'cannelle',
    'sirop', 'biscuit', 'speculoos', 'nutella', 'pate a tartiner', 'caramel',
    'levure chimique', 'sucre glace', 'cassonade', 'flocon d avoine', 'avoine',
    'cereale', 'raisin sec', 'pepite', 'gelatine', 'agar',
  ],
  'Épices et condiments': [
    'sel', 'poivre', 'paprika', 'cumin', 'curry', 'curcuma', 'muscade',
    'herbes de provence', 'origan', 'moutarde', 'ketchup', 'mayonnaise',
    'piment d espelette', 'laurier', 'clou de girofle', 'safran', 'ras el hanout',
    'garam masala', 'tabasco', 'harissa', 'pesto', 'fleur de sel', 'epice',
  ],
  'Surgelés': ['surgele', 'glace', 'sorbet'],
  'Boissons': ['vin', 'biere', 'jus', 'eau', 'cafe', 'the', 'rhum', 'cidre', 'champagne', 'soda', 'limonade', 'whisky', 'cognac'],
};

/// Devine le rayon d'un produit à partir de son nom.
String guessAisle(String name) {
  final n = ' ${normalizeForMatch(name)} ';
  String? best;
  var bestLen = 0;
  _keywords.forEach((aisle, words) {
    for (final w in words) {
      final pattern = ' $w';
      if (n.contains('$pattern ') || n.contains('${pattern}s ') || n.contains('${pattern}x ')) {
        if (w.length > bestLen) {
          best = aisle;
          bestLen = w.length;
        }
      }
    }
  });
  return best ?? 'Autres';
}
