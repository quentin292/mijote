/// Prépare le nom d'un plat pour une banque de photos : mots utiles seulement,
/// puis traduction anglaise, car la plupart des photos sont décrites en anglais.
library;

import '../core/utils/text.dart';

/// Mots de titre qui ne décrivent pas ce que l'on voit sur la photo.
const _fluff = {
  'facile', 'rapide', 'ultra', 'super', 'tres', 'trop', 'meilleur', 'meilleure', 'bon', 'bonne', 'delicieux',
  'delicieuse', 'gourmand', 'gourmande', 'inratable', 'express', 'simple', 'maison', 'fait', 'minute', 'min', 'mn',
  'ingredient', 'idee', 'repas', 'soir', 'diner', 'dejeuner', 'midi', 'healthy', 'light', 'leger', 'legere', 'batch',
  'cooking', 'airfryer', 'air', 'fryer', 'thermomix', 'cookeo', 'grand', 'mere', 'secret', 'parfait', 'parfaite',
  'viral', 'virale', 'tiktok', 'insta', 'proteine', 'proteinee', 'calorie', 'kcal', 'personne', 'comme', 'chez',
  'moi', 'nos', 'vos', 'votre', 'ce', 'cette', 'est', 'sont', 'qui', 'que', 'tout', 'toute', 'ma', 'fermier', 'fermiere',
};

const _english = {
  'gaufre': 'waffle', 'crepe': 'crepe', 'gateau': 'cake', 'tarte': 'tart', 'tartelette': 'tartlet', 'tourte': 'pie',
  'pain': 'bread', 'perdu': 'french toast', 'biscuit': 'biscuit', 'sable': 'shortbread', 'beignet': 'fritter',
  'glace': 'ice cream', 'sorbet': 'sorbet', 'compote': 'compote', 'confiture': 'jam', 'mousse': 'mousse',
  'fondant': 'fondant', 'moelleux': 'soft', 'flan': 'flan', 'brulee': 'brulee', 'soupe': 'soup', 'veloute': 'cream soup',
  'potage': 'soup', 'salade': 'salad', 'puree': 'puree', 'frite': 'fries', 'gratin': 'gratin', 'pate': 'pasta',
  'nouille': 'noodles', 'riz': 'rice', 'curry': 'curry', 'ragout': 'stew', 'mijote': 'stew', 'boulette': 'meatballs',
  'brochette': 'skewers', 'roti': 'roast', 'grille': 'grilled', 'farci': 'stuffed', 'farcie': 'stuffed',
  'frit': 'fried', 'croustillant': 'crispy', 'cremeux': 'creamy', 'cremeuse': 'creamy', 'epice': 'spicy',
  'poulet': 'chicken', 'dinde': 'turkey', 'canard': 'duck', 'boeuf': 'beef', 'veau': 'veal', 'porc': 'pork',
  'agneau': 'lamb', 'lapin': 'rabbit', 'jambon': 'ham', 'lardon': 'bacon', 'saucisse': 'sausage', 'viande': 'meat',
  'hachee': 'minced', 'poisson': 'fish', 'saumon': 'salmon', 'thon': 'tuna', 'cabillaud': 'cod', 'crevette': 'shrimp',
  'moule': 'mussels', 'jacque': 'scallops', 'oeuf': 'egg', 'fromage': 'cheese', 'chevre': 'goat cheese',
  'beurre': 'butter', 'creme': 'cream', 'lait': 'milk', 'tomate': 'tomato', 'carotte': 'carrot', 'courgette': 'zucchini',
  'aubergine': 'eggplant', 'poivron': 'bell pepper', 'champignon': 'mushroom', 'epinard': 'spinach', 'oignon': 'onion',
  'ail': 'garlic', 'brocoli': 'broccoli', 'potiron': 'pumpkin', 'potimarron': 'pumpkin', 'courge': 'squash',
  'butternut': 'butternut', 'poireau': 'leek', 'haricot': 'beans', 'lentille': 'lentils', 'chiche': 'chickpea',
  'legume': 'vegetables', 'avocat': 'avocado', 'concombre': 'cucumber', 'pomme': 'apple', 'poire': 'pear',
  'banane': 'banana', 'fraise': 'strawberry', 'framboise': 'raspberry', 'cerise': 'cherry', 'myrtille': 'blueberry',
  'abricot': 'apricot', 'peche': 'peach', 'mangue': 'mango', 'ananas': 'pineapple', 'citron': 'lemon', 'orange': 'orange',
  'coco': 'coconut', 'noix': 'walnut', 'noisette': 'hazelnut', 'amande': 'almond', 'pistache': 'pistachio',
  'chocolat': 'chocolate', 'miel': 'honey', 'caramel': 'caramel', 'vanille': 'vanilla', 'cannelle': 'cinnamon',
  'cafe': 'coffee', 'jus': 'juice', 'sauce': 'sauce', 'herbe': 'herbs', 'basilic': 'basil', 'feuillete': 'puff pastry',
  'brioche': 'brioche', 'galette': 'galette', 'omelette': 'omelette', 'four': 'baked',
};

/// Expressions à traduire d'un bloc, avant les mots seuls.
const _phrases = {
  'pomme de terre': 'potato', 'patate douce': 'sweet potato', 'pain perdu': 'french toast', 'riz au lait': 'rice pudding',
  'oeuf au plat': 'fried egg', 'petit pois': 'peas', 'haricot vert': 'green beans', 'chou fleur': 'cauliflower',
  'saint jacques': 'scallops', 'citron vert': 'lime', 'mousse au chocolat': 'chocolate mousse',
  'creme brulee': 'creme brulee', 'pot au feu': 'pot au feu', 'croque monsieur': 'croque monsieur',
  'boeuf bourguignon': 'beef bourguignon', 'quatre quart': 'pound cake',
};

/// Mots utiles d'un titre, quatre au plus : une banque exige souvent de les
/// retrouver tous.
List<String> photoWords(String title) => [
  for (final w in significantWords(title))
    if (!_fluff.contains(singularize(w)) && !_fluff.contains(w) && !RegExp(r'^\d').hasMatch(w)) w,
].take(4).toList();

/// Le nom du plat en anglais ; un mot inconnu (« blanquette ») est gardé.
String englishName(String title) {
  var text = ' ${normalizeForMatch(title).split(' ').map(singularize).join(' ')} ';
  final out = <String>[];
  for (final MapEntry(:key, :value) in _phrases.entries) {
    final needle = ' ${key.split(' ').map(singularize).join(' ')} ';
    if (text.contains(needle)) {
      out.add(value);
      text = text.replaceFirst(needle, ' ');
    }
  }
  final words = photoWords(text).map(singularize);
  out.addAll([for (final w in words) _englishByKey[w] ?? w]);
  return out.take(4).join(' ');
}

final _englishByKey = {for (final e in _english.entries) singularize(e.key): e.value};
