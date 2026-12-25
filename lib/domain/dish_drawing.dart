/// Choisit un dessin pour une recette sans photo : le plat d'après le titre,
/// entouré de quelques-uns de ses ingrédients. Tout se fait sur l'appareil.
library;

import '../core/utils/text.dart';
import 'models.dart';

class DishDrawing {
  const DishDrawing(this.main, [this.sides = const []]);

  /// Noms de fichiers de `assets/dessins`, sans extension.
  final String main;
  final List<String> sides;
}

/// Dessin utilisé quand rien n'est reconnu.
const defaultDrawing = 'fork-and-knife-with-plate';

/// Plats : dessin → mots ou expressions du titre, au singulier et sans accent.
const _dishes = {
  'waffle': ['gaufre', 'waffle'],
  'pancakes': ['pancake', 'pate a crepe', 'crepe', 'blini', 'galette de sarrasin', 'galette bretonne'],
  'pizza': ['pizza', 'pate a pizza', 'calzone', 'flammekueche', 'tarte flambee'],
  'hamburger': ['burger', 'hamburger', 'cheeseburger', 'smash burger'],
  'hot-dog': ['hot dog'],
  'taco': ['taco', 'fajita', 'quesadilla', 'nacho'],
  'burrito': ['burrito', 'enchilada'],
  'stuffed-flatbread': ['wrap', 'kebab', 'pita', 'gyro', 'galette', 'shawarma'],
  'flatbread': ['naan', 'focaccia', 'fougasse', 'tortilla', 'chapati'],
  'sandwich': ['sandwich', 'pate de campagne', 'terrine', 'rillette', 'croque', 'croque monsieur', 'club', 'panini', 'bruschetta', 'tartine', 'toast'],
  'bagel': ['bagel'],
  'spaghetti': [
    'pate', 'spaghetti', 'penne', 'tagliatelle', 'linguine', 'macaroni', 'mac and cheese', 'coquillette', 'rigatoni',
    'farfalle', 'fusilli', 'lasagne', 'carbonara', 'bolognaise', 'pasta', 'gnocchi', 'cannelloni', 'orzo', 'fettuccine',
  ],
  'dumpling': ['ravioli', 'raviole', 'gyoza', 'dumpling', 'empanada', 'samoussa', 'chausson', 'nem', 'rouleau de printemps'],
  'steaming-bowl': ['ramen', 'nouille', 'noodle', 'pho', 'udon', 'soba', 'pad thai', 'bo bun', 'wok'],
  'sushi': ['sushi', 'maki', 'sashimi', 'california roll'],
  'rice-ball': ['onigiri'],
  'cooked-rice': ['riz', 'risotto', 'riz au lait', 'pilaf'],
  'curry-rice': ['curry', 'tikka', 'dahl', 'dal', 'colombo', 'korma', 'butter chicken'],
  'shallow-pan-of-food': ['paella', 'gratin', 'tian', 'poelee', 'hachis', 'parmentier', 'tartiflette', 'moussaka', 'dauphinois', 'jambalaya', 'fricassee', 'saute', 'sautee'],
  'pot-of-food': [
    'soupe', 'veloute', 'potage', 'bouillon', 'ragout', 'blanquette', 'bourguignon', 'pot au feu', 'potee', 'cassoulet',
    'tajine', 'couscous', 'chili', 'mijote', 'daube', 'minestrone', 'navarin', 'ratatouille', 'choucroute', 'goulash',
    'carbonade', 'osso bucco', 'gaspacho', 'bouillabaisse', 'coq au vin', 'marmite', 'stew',
  ],
  'fondue': ['fondue', 'raclette'],
  'green-salad': ['salade', 'taboule', 'cesar', 'coleslaw', 'poke', 'poke bowl', 'buddha bowl', 'bowl', 'crudite', 'carpaccio'],
  'cooking': ['omelette', 'oeuf au plat', 'oeuf brouille', 'shakshuka', 'frittata', 'oeuf cocotte'],
  'french-fries': ['frite', 'potatoes', 'chips'],
  'pie': ['tarte', 'pate a tarte', 'pate brisee', 'pate sablee', 'pate feuilletee', 'tourte', 'quiche', 'tartelette', 'pie', 'crumble', 'clafoutis', 'tatin', 'pastilla', 'galette des rois'],
  'shortcake': ['gateau', 'cake', 'cheesecake', 'fraisier', 'tiramisu', 'charlotte', 'genoise', 'entremet', 'buche', 'foret noire', 'opera', 'pudding', 'layer cake', 'mille feuille', 'pavlova'],
  'birthday-cake': ['gateau d anniversaire', 'number cake'],
  'cupcake': ['muffin', 'cupcake', 'madeleine', 'financier', 'cannele'],
  'chocolate-bar': ['brownie', 'fondant', 'moelleux au chocolat', 'mousse au chocolat', 'mi cuit', 'coulant', 'truffe', 'ganache', 'pate a tartiner'],
  'cookie': ['cookie', 'sable', 'biscuit', 'macaron', 'granola', 'palet', 'shortbread', 'speculoos'],
  'doughnut': ['donut', 'doughnut', 'beignet', 'churros', 'chouquette', 'chou a la creme', 'pate a chou', 'profiterole'],
  'croissant': ['croissant', 'viennoiserie', 'pain au chocolat', 'feuillete'],
  'bread': ['brioche', 'pain de mie', 'pain perdu', 'pain d epice', 'banana bread'],
  'baguette-bread': ['pain', 'baguette', 'ficelle'],
  'pretzel': ['bretzel', 'pretzel'],
  'custard': ['flan', 'creme brulee', 'creme caramel', 'panna cotta', 'creme dessert', 'creme aux oeuf', 'ile flottante'],
  'ice-cream': ['glace', 'sorbet', 'sundae', 'banana split'],
  'shaved-ice': ['granite'],
  'bowl-with-spoon': ['porridge', 'overnight', 'yaourt', 'fromage blanc', 'houmous', 'hummus', 'tzatziki', 'guacamole', 'puree', 'compote', 'mousse', 'smoothie bowl', 'dip', 'tartinade', 'caviar', 'chia'],
  'honey-pot': ['confiture', 'gelee', 'caramel', 'chutney', 'marmelade', 'pesto', 'mayonnaise', 'vinaigrette', 'bechamel', 'ketchup'],
  'fried-shrimp': ['tempura', 'nugget', 'pane', 'panee', 'crevette panee', 'friture', 'cordon bleu', 'croquette'],
  'falafel': ['falafel', 'boulette', 'accra', 'energy ball'],
  'poultry-leg': ['pilon', 'cuisse', 'wings'],
  'meat-on-bone': ['roti', 'gigot', 'cote', 'ribs', 'travers', 'barbecue', 'souris'],
  'tropical-drink': ['smoothie', 'jus', 'mocktail', 'punch', 'milkshake', 'citronnade', 'limonade', 'sangria', 'the glace'],
  'cocktail-glass': ['cocktail', 'mojito', 'margarita', 'spritz'],
  'hot-beverage': ['cafe', 'chocolat chaud', 'latte', 'cappuccino'],
  'teapot': ['the vert', 'the noir', 'the matcha', 'the a la menthe', 'infusion', 'tisane', 'chai'],
};

/// Ingrédients : servent autour du plat, ou de dessin principal si le titre ne
/// nomme qu'eux (« Poulet au citron »).
const _foods = {
  'poultry-leg': ['poulet', 'dinde', 'volaille', 'pintade', 'chicken'],
  'duck': ['canard', 'magret'],
  'cut-of-meat': ['boeuf', 'steak', 'viande', 'veau', 'entrecote', 'bavette', 'rumsteck', 'agneau', 'paleron', 'beef'],
  'bacon': ['lardon', 'bacon', 'jambon', 'poitrine fumee', 'pancetta', 'chorizo', 'guanciale'],
  'pig': ['porc', 'filet mignon', 'saucisse', 'echine', 'chair a saucisse'],
  'rabbit': ['lapin'],
  'fish': ['poisson', 'saumon', 'thon', 'cabillaud', 'truite', 'sardine', 'maquereau', 'lieu', 'dorade', 'bar', 'colin', 'merlu', 'anchois', 'morue'],
  'shrimp': ['crevette', 'gambas', 'langoustine'],
  'crab': ['crabe', 'surimi'],
  'lobster': ['homard', 'langouste'],
  'squid': ['calamar', 'encornet', 'seiche', 'poulpe'],
  'oyster': ['huitre', 'moule', 'saint jacques', 'coquillage', 'palourde'],
  'egg': ['oeuf', 'egg'],
  'cheese-wedge': ['fromage', 'emmental', 'gruyere', 'parmesan', 'comte', 'cheddar', 'mozzarella', 'feta', 'chevre', 'reblochon', 'ricotta', 'mascarpone', 'raclette', 'burrata', 'roquefort'],
  'butter': ['beurre'],
  'glass-of-milk': ['lait', 'creme', 'milk'],
  'tomato': ['tomate', 'tomato'],
  'carrot': ['carotte'],
  'potato': ['pomme de terre', 'patate', 'potato'],
  'roasted-sweet-potato': ['patate douce'],
  'onion': ['oignon', 'echalote'],
  'garlic': ['ail'],
  'brown-mushroom': ['champignon', 'cepe', 'girolle', 'morille', 'shiitake'],
  'broccoli': ['brocoli', 'chou fleur'],
  'eggplant': ['aubergine'],
  'cucumber': ['concombre', 'courgette', 'cornichon'],
  'bell-pepper': ['poivron'],
  'hot-pepper': ['piment', 'harissa', 'sriracha'],
  'ear-of-corn': ['mais'],
  'pea-pod': ['petit pois', 'pois', 'edamame', 'haricot vert'],
  'beans': ['haricot', 'lentille', 'pois chiche', 'feve'],
  'leafy-green': ['epinard', 'salade', 'laitue', 'roquette', 'chou', 'blette', 'mache', 'endive', 'poireau'],
  'avocado': ['avocat'],
  'olive': ['olive'],
  'ginger-root': ['gingembre'],
  'herb': ['basilic', 'persil', 'coriandre', 'menthe', 'thym', 'romarin', 'ciboulette', 'aneth', 'laurier', 'herbe'],
  'lemon': ['citron'],
  'lime': ['citron vert', 'lime'],
  'tangerine': ['orange', 'clementine', 'mandarine'],
  'red-apple': ['pomme', 'apple'],
  'pear': ['poire'],
  'banana': ['banane', 'banana'],
  'strawberry': ['fraise'],
  'cherries': ['cerise', 'griotte'],
  'blueberries': ['myrtille', 'mure', 'fruit rouge', 'framboise', 'cassis'],
  'peach': ['peche', 'abricot', 'nectarine'],
  'mango': ['mangue'],
  'pineapple': ['ananas'],
  'coconut': ['coco', 'lait de coco', 'creme de coco', 'noix de coco'],
  'kiwi-fruit': ['kiwi'],
  'grapes': ['raisin'],
  'melon': ['melon'],
  'watermelon': ['pasteque'],
  'chestnut': ['chataigne', 'marron', 'noisette'],
  'peanuts': ['cacahuete', 'cacahouete', 'amande', 'noix', 'pistache', 'pecan', 'cajou'],
  'chocolate-bar': ['chocolat', 'cacao', 'chocolate', 'nutella'],
  'honey-pot': ['miel', 'sirop d erable'],
  'wine-glass': ['vin'],
  'hot-beverage': ['cafe', 'espresso'],
  'cooked-rice': ['riz'],
  'spaghetti': ['spaghetti', 'penne', 'tagliatelle'],
};

/// Dernier recours : l'icône de la catégorie.
const _categories = {
  'cat-entree': 'green-salad',
  'cat-plat': 'pot-of-food',
  'cat-dessert': 'shortcake',
  'cat-breakfast': 'pancakes',
  'cat-aperitif': 'cocktail-glass',
  'cat-side': 'broccoli',
  'cat-sauce': 'honey-pot',
  'cat-drink': 'tropical-drink',
  'cat-pastry': 'croissant',
  'cat-veggie': 'leafy-green',
};

/// Dessins proposés au choix, les plats d'abord.
final List<String> allDrawings = {..._dishes.keys, ..._foods.keys, ..._more}.toList();
const _more = ['wine-glass', 'beer-mug', 'bottle-with-popping-cork', 'soft-ice-cream', 'green-apple', 'cow', 'rooster', 'ewe', defaultDrawing];

DishDrawing drawingFor(Recipe r) {
  final title = _singular(r.title);
  // « Sauce au poivre » est une sauce ; « Pâtes sauce tomate » sont des pâtes.
  var main = title.startsWith(' sauce ') ? 'honey-pot' : _first(_dishes, title) ?? _first(_foods, title);
  final foods = <String>{
    for (final i in r.ingredients) ?_first(_foods, _singular(i.name)),
  };
  main ??= [for (final c in r.categoryIds) ?_categories[c]].firstOrNull ?? foods.firstOrNull ?? defaultDrawing;
  // Les ingrédients nommés dans le titre passent avant les autres.
  final named = [for (final f in foods) if (_position(_foods[f]!, title) != null) f];
  final sides = {...named, ...foods}..remove(main);
  return DishDrawing(main, sides.take(3).toList());
}

/// Texte normalisé, chaque mot au singulier, entouré d'espaces. Les mots
/// pluriels par nature (« ananas », « maïs ») gardent leur forme dans les listes
/// grâce au même traitement.
String _singular(String text) => ' ${normalizeForMatch(text).split(' ').map(singularize).join(' ')} ';

/// En français le plat vient en premier : on garde le mot reconnu le plus tôt,
/// et à égalité l'expression la plus longue.
String? _first(Map<String, List<String>> rules, String text) {
  String? best;
  (int, int)? at;
  for (final MapEntry(:key, :value) in rules.entries) {
    final p = _position(value, text);
    if (p == null) continue;
    if (at == null || p.$1 < at.$1 || (p.$1 == at.$1 && p.$2 > at.$2)) {
      best = key;
      at = p;
    }
  }
  return best;
}

final _wordCache = <String, String>{};

(int, int)? _position(List<String> words, String text) {
  (int, int)? best;
  for (final w in words) {
    final needle = _wordCache[w] ??= _singular(w);
    final i = text.indexOf(needle);
    if (i < 0) continue;
    if (best == null || i < best.$1 || (i == best.$1 && needle.length > best.$2)) best = (i, needle.length);
  }
  return best;
}
