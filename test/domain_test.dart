import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/core/utils/hlc.dart';
import 'package:mijote/domain/aisles.dart';
import 'package:mijote/domain/duplicates.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/domain/search.dart';
import 'package:mijote/domain/shopping_aggregator.dart';

Recipe _r(String title, List<String> ings, {int? total, String? url}) => Recipe(
      title: title,
      ingredients: ings.map(parseIngredientLine).toList(),
      totalMinutes: total,
      sourceUrl: url,
    );

void main() {
  test('liste de courses : regroupement et addition', () {
    final a = _r('Omelette', ['3 œufs', '20 cl de lait', '1 pincée de sel']);
    final b = _r('Gâteau', ['2 oeufs', '250 ml de lait', '200 g de farine']);
    final c = _r('Quiche', ['4 œufs', '1 boîte de lait de coco', '0,5 kg de farine']);
    final items = aggregateIngredients([
      ShoppingSource(a),
      ShoppingSource(b),
      ShoppingSource(c, factor: 0.5),
    ]);
    final eggs = items.firstWhere((i) => i.name.toLowerCase().contains('uf'));
    expect(eggs.quantity, 7);
    final milk = items.firstWhere((i) => i.name == 'Lait');
    expect(milk.quantity, 45);
    expect(milk.unit, 'cl');
    final flour = items.firstWhere((i) => i.name == 'Farine');
    expect(flour.quantity, 450);
    expect(flour.unit, 'g');
    expect(eggs.aisle, 'Crèmerie et œufs');
  });

  test('rayons', () {
    expect(guessAisle('Blancs de poulet'), 'Boucherie et poissonnerie');
    expect(guessAisle('Tomates cerises'), 'Fruits et légumes');
    expect(guessAisle('Parmesan'), 'Crèmerie et œufs');
  });

  test('doublons', () {
    final existing = _r('Pâtes carbonara', ['200 g de spaghetti', '2 oeufs', '100 g de lardons', '50 g de parmesan'],
        url: 'https://www.marmiton.org/recettes/carbo.aspx?utm_source=x');
    final incoming = _r('Pates à la carbonara', ['200 g spaghetti', '2 œufs', '100 g lardons', 'parmesan'],
        url: 'https://marmiton.org/recettes/carbo.aspx');
    final d = findDuplicates(incoming, [existing]);
    expect(d, hasLength(1));
    expect(d.first.reasons, contains('Même lien d\'origine'));
    expect(normalizeUrl('https://youtu.be/abc123'), 'youtube.com/watch?v=abc123');
  });

  test('recherche par ingrédients avec manquants', () {
    final r1 = _r('Riz cantonais', ['200 g de riz', '2 œufs', '100 g de petits pois', '1 cuillère à soupe de sauce soja']);
    final r2 = _r('Poulet basquaise', ['4 cuisses de poulet', '3 tomates', '2 poivrons', '1 oignon']);
    final r3 = _r('Tarte aux pommes', ['3 pommes', '1 pâte brisée']);
    final res = searchRecipes([r1, r2, r3],
        SearchFilters(ingredients: ['oeufs', 'riz', 'poulet', 'tomates']), const SearchContext());
    expect(res.map((e) => e.recipe.title).toSet(), {'Riz cantonais', 'Poulet basquaise'});
    final riz = res.firstWhere((e) => e.recipe.title == 'Riz cantonais');
    expect(riz.ingredientMatch!.missing, contains('petits pois'));
  });

  test('requête en langage naturel', () {
    final q = parseNaturalQuery('Je cherche une recette rapide avec du poulet et de la crème.',
        knownIngredients: ['blancs de poulet', 'crème fraîche', 'crème', 'riz'],
        categoryNames: {'c1': 'Plats'},
        tagNames: {});
    expect(q.filters.maxTotalMinutes, 30);
    expect(q.filters.ingredients, containsAll(['poulet', 'creme']));
  });

  test('HLC monotone', () {
    final h = Hlc('A');
    final a = h.now();
    final b = h.now();
    expect(b.compareTo(a), greaterThan(0));
    h.receive(Hlc.format(DateTime.now().millisecondsSinceEpoch + 100000, 5, 'B'));
    expect(h.now().compareTo(b), greaterThan(0));
  });
}
