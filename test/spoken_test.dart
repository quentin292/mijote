import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/domain/spoken_recipe_parser.dart';

void main() {
  test('transcription orale typique', () {
    const t = '''Salut tout le monde, aujourd'hui on fait des crêpes pour 4 personnes.
Dans un saladier, tu mets 250 grammes de farine et une pincée de sel.
Ensuite tu ajoutes 3 oeufs puis tu verses 50 centilitres de lait petit à petit en fouettant.
Tu laisses reposer pendant 30 minutes.
Tu fais cuire dans une poêle bien chaude avec un peu de beurre.
N'oublie pas de t'abonner !''';
    final r = parseSpokenRecipe(t);
    final names = r.ingredients.map((i) => i.name).toList();
    expect(names, containsAll(['farine', 'sel', 'oeufs', 'lait']));
    expect(names.any((n) => n.contains('saladier') || n.contains('poêle') || n.contains('minute')), isFalse);
    expect(r.ingredients.firstWhere((i) => i.name == 'farine').quantity, 250);
    expect(r.ingredients.every((i) => i.uncertain), isTrue);
    expect(r.steps.length, greaterThanOrEqualTo(3));
    expect(r.steps.every((s) => s.uncertain), isTrue);
    expect(r.servings, 4);
    expect(r.warnings, contains(spokenWarning));
  });

  test('aucune invention sans contenu culinaire', () {
    final r = parseSpokenRecipe('Musique. Merci d\'avoir regardé, abonne-toi.');
    expect(r.ingredients, isEmpty);
    expect(r.warnings, isEmpty);
  });

  test('ignore « pour 4 personnes » mal transcrit', () {
    final r = parseSpokenRecipe('On fait des crêpes pour quatre pensons. Mets 250 grammes de farine dans un bol.');
    expect(r.ingredients.map((i) => i.name), ['farine']);
  });
}
