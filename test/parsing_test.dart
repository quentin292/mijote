import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/quantity.dart';
import 'package:mijote/domain/recipe_text_parser.dart';

void main() {
  group('quantités', () {
    test('nombres', () {
      expect(parseNumber('1/2'), 0.5);
      expect(parseNumber('1,5'), 1.5);
      expect(parseNumber('1 ½'), 1.5);
      expect(parseNumber('1 1/2'), 1.5);
      expect(parseNumber('¾'), 0.75);
    });
    test('mise en forme', () {
      expect(formatNumber(0.5), '½');
      expect(formatNumber(1.25), '1 ¼');
      expect(formatNumber(2.4), '2,4');
      expect(formatNumber(150), '150');
      expect(formatNumber(1 / 3), '⅓');
    });
  });

  group('ingrédients', () {
    test('300 g de pâtes', () {
      final i = parseIngredientLine('300 g de pâtes');
      expect(i.quantity, 300);
      expect(i.unit, 'g');
      expect(i.name, 'pâtes');
    });
    test('2 tomates', () {
      final i = parseIngredientLine('- 2 tomates');
      expect(i.quantity, 2);
      expect(i.unit, isNull);
      expect(i.name, 'tomates');
    });
    test('20 cl de crème', () {
      final i = parseIngredientLine('20cl de crème liquide');
      expect(i.quantity, 20);
      expect(i.unit, 'cl');
      expect(i.name, 'crème liquide');
    });
    test('cuillères', () {
      final i = parseIngredientLine("2 c. à soupe d'huile d'olive");
      expect(i.quantity, 2);
      expect(i.unit, 'cas');
      expect(i.name, "huile d'olive");
      final j = parseIngredientLine('1 cuillère à café de sel');
      expect(j.unit, 'cac');
      expect(j.name, 'sel');
    });
    test('plage et fraction', () {
      final i = parseIngredientLine('2-3 gousses d\'ail, hachées');
      expect(i.quantity, 2);
      expect(i.quantityMax, 3);
      expect(i.unit, 'gousse');
      expect(i.name, 'ail');
      expect(i.note, 'hachées');
      final j = parseIngredientLine('½ oignon');
      expect(j.quantity, 0.5);
      expect(j.name, 'oignon');
    });
    test('format nom : quantité', () {
      final i = parseIngredientLine('Farine : 200 g');
      expect(i.quantity, 200);
      expect(i.unit, 'g');
      expect(i.name, 'Farine');
    });
    test('sans quantité', () {
      final i = parseIngredientLine('Sel, poivre');
      expect(i.quantity, isNull);
    });
    test('mise à l\'échelle', () {
      final i = parseIngredientLine('300 g de pâtes');
      expect(formatIngredient(i, factor: 2), '600 g de pâtes');
      final j = parseIngredientLine('1 oignon');
      expect(formatIngredient(j, factor: 1.5), '1 ½ oignon');
      final k = parseIngredientLine("2 c. à soupe d'huile");
      expect(formatQuantity(k, factor: 0.5), '1 c. à soupe');
    });
  });

  group('texte de recette', () {
    test('légende Instagram typique', () {
      const caption = '''Pâtes crémeuses au poulet 🍝
Pour 4 personnes
Ingrédients :
- 300 g de pâtes
- 2 blancs de poulet
- 20 cl de crème
- 1 oignon
Préparation :
1. Faire cuire les pâtes dans l'eau bouillante salée.
2. Faire revenir le poulet et l'oignon émincé.
3. Ajouter la crème et mélanger avec les pâtes.
Abonne-toi pour plus de recettes !
#pates #recette''';
      final r = parseRecipeText(caption);
      expect(r.title, 'Pâtes crémeuses au poulet');
      expect(r.servings, 4);
      expect(r.ingredients.length, 4);
      expect(r.steps.length, 3);
      expect(r.ingredients.first.quantity, 300);
      expect(r.steps.first.text, startsWith('Faire cuire'));
    });
    test('pas d\'invention quand rien n\'est trouvé', () {
      final r = parseRecipeText('Regardez cette super vidéo !');
      expect(r.ingredients, isEmpty);
      expect(r.steps, isEmpty);
    });
  });

  test('formatIngredient se relit sans perte', () {
    for (final line in [
      '250 g de farine', '4 oeufs', '50 cl de lait', '1 pincée de sel', '2 c. à soupe d\'huile d\'olive',
      '3 gousses d\'ail', '1,5 kg de pommes de terre', 'Sel, poivre', '½ citron',
    ]) {
      final a = parseIngredientLine(line);
      final b = parseIngredientLine(formatIngredient(a));
      expect(b.name, a.name, reason: line);
      expect(b.quantity, a.quantity, reason: line);
      expect(b.unit, a.unit, reason: line);
    }
  });
}
