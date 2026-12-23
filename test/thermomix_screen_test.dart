import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/data/db/database.dart';
import 'package:mijote/data/repository.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/features/thermomix/thermomix_screen.dart';
import 'package:mijote/import/ai/claude.dart';

class _Services implements AppServices {
  _Services(this.repo);
  @override
  final AppRepository repo;

  /// Claude simulé : aucune requête réseau.
  @override
  Future<ClaudeClient?> claude() async => ClaudeClient(
    apiKey: 'cle',
    budget: ClaudeBudget(read: (_) async => null, write: (_, _) async {}),
    client: MockClient(
      (_) async => http.Response(
        r'{"content":[{"type":"text","text":"{\"convertible\":true,'
        r'\"duration\":\"5 s\",\"temperature\":null,\"speed\":\"5\",'
        r'\"reverse\":false}"}],"stop_reason":"end_turn",'
        r'"usage":{"input_tokens":10,"output_tokens":10}}',
        200,
      ),
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  late AppRepository repo;
  late Recipe original;

  setUp(() async {
    db = AppDatabase.memory();
    repo = AppRepository(db, 'appareil-de-test');
    await repo.init();
    original = Recipe(
      title: 'Soupe',
      ingredients: [parseIngredientLine('150 g d\'oignon')],
      steps: [
        RecipeStep(
          text:
              "Hacher l'oignon. Laisser mijoter 20 min. "
              'Enfourner 10 min à 200 °C.',
        ),
      ],
    );
    await repo.saveRecipe(original);
  });
  tearDown(() => db.close());

  Future<void> open(WidgetTester tester, {bool claude = false}) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/adapter',
      routes: [
        GoRoute(
          path: '/adapter',
          builder: (c, s) => ThermomixScreen(id: original.id),
        ),
        GoRoute(
          path: '/recette/:id',
          builder: (c, s) =>
              Scaffold(body: Text('fiche ${s.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          servicesProvider.overrideWithValue(_Services(repo)),
          settingsProvider.overrideWith(
            (ref) => Stream.value({if (claude) 'claude.enabled': '1'}),
          ),
          recipeProvider.overrideWith((ref, id) => Stream.value(original)),
        ],
        child: MaterialApp.router(
          theme: buildTheme(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label, int index) =>
      find.widgetWithText(TextField, label).at(index);

  Future<List<Recipe>> saved(WidgetTester tester) async =>
      (await tester.runAsync(repo.loadRecipes))!;

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Enregistrer une copie'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('relire, compléter et enregistrer une copie', (tester) async {
    await open(tester);
    expect(find.text('Hors Thermomix'), findsOneWidget);
    expect(find.text('suggestion'), findsNWidgets(4));
    expect(find.text('recette'), findsOneWidget);

    await tester.enterText(field('Vitesse', 1), '1');
    await tester.tap(find.text('J’ai vérifié les suggestions').first);
    await tester.pumpAndSettle();
    await save(tester);

    final all = await saved(tester);
    expect(all, hasLength(2));
    final before = all.firstWhere((r) => r.id == original.id);
    expect(before.steps.single.text, original.steps.single.text);
    final copy = all.firstWhere((r) => r.id != original.id);
    expect(copy.title, 'Soupe (Thermomix TM7)');
    expect(copy.tagIds, hasLength(1));
    expect(copy.steps.map((s) => s.text), [
      "Hacher l'oignon.\n→ 4 s / vitesse 5",
      'Laisser mijoter 20 min.\n→ 20 min / 100 °C (suggestion) / vitesse 1',
      'Enfourner 10 min à 200 °C.\n→ Hors Thermomix : au four',
    ]);
    expect(copy.steps.map((s) => s.uncertain), [false, true, false]);
    expect(find.text('fiche ${copy.id}'), findsOneWidget);
  });

  testWidgets('Claude : bouton absent si désactivé, sinon il complète', (
    tester,
  ) async {
    original.ingredients = [parseIngredientLine('1 oignon')];
    const label = 'Demander les réglages à Claude';
    await open(tester);
    expect(find.text(label), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, claude: true);
    expect(find.text(label), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(find.text('5 s'), findsOneWidget);
    expect(find.text('suggestion IA'), findsOneWidget);
    expect(find.text(label), findsNothing);
  });

  testWidgets('un réglage impossible bloque l’enregistrement', (tester) async {
    await open(tester);
    await tester.enterText(field('Température', 1), '180');
    await tester.pumpAndSettle();
    expect(find.textContaining('hors du mode manuel'), findsOneWidget);
    await save(tester);
    expect(await saved(tester), hasLength(1));

    await tester.enterText(field('Température', 1), 'chaud');
    await tester.pumpAndSettle();
    expect(find.textContaining('Non compris'), findsOneWidget);
  });
}
