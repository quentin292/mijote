import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/data/db/database.dart';
import 'package:mijote/data/repository.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/features/assistant/question_dialog.dart';
import 'package:mijote/features/settings/claude_section.dart';
import 'package:mijote/import/ai/claude.dart';

class _Services implements AppServices {
  _Services(this.repo);
  @override
  final AppRepository repo;
  String? key;

  @override
  Future<bool> hasClaudeKey() async => key != null;
  @override
  Future<void> saveClaudeKey(String value) async =>
      key = value.isEmpty ? null : value;
  @override
  Future<ClaudeClient?> claude() async => ClaudeClient(
    apiKey: 'cle',
    budget: ClaudeBudget(read: (_) async => null, write: (_, _) async {}),
    client: MockClient(
      (_) async => http.Response(
        r'{"content":[{"type":"text","text":"{\"found\":true,\"answer\":'
        r'\"40 min.\",\"quotes\":[\"mijoter 20 min\"]}"}],"stop_reason":'
        r'"end_turn","usage":{"input_tokens":10,"output_tokens":10}}',
        200,
      ),
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  late _Services services;

  setUp(() async {
    db = AppDatabase.memory();
    final repo = AppRepository(db, 'appareil-de-test');
    await repo.init();
    services = _Services(repo);
  });
  tearDown(() => db.close());

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Map<String, String> settings = const {},
  }) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          servicesProvider.overrideWithValue(services),
          settingsProvider.overrideWith((ref) => Stream.value(settings)),
          recipesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('réglages : désactivé sans clé, clé jamais réaffichée', (
    tester,
  ) async {
    await show(tester, const ClaudeSection());
    SwitchListTile toggle() =>
        tester.widget(find.widgetWithText(SwitchListTile, 'Utiliser Claude'));
    if (!AppServices.secureStorageAvailable) {
      expect(find.text('Coffre sécurisé indisponible'), findsOneWidget);
      expect(toggle().onChanged, isNull);
      expect(find.text('Enregistrer la clé'), findsNothing);
      return;
    }
    expect(toggle().value, isFalse);
    expect(toggle().onChanged, isNull);
    await tester.enterText(find.byType(TextField).first, 'ma-cle');
    await tester.pump();
    await tester.tap(find.text('Enregistrer la clé'));
    await tester.pumpAndSettle();
    expect(services.key, 'ma-cle');
    expect(find.text('Clé API enregistrée'), findsOneWidget);
    expect(find.text('ma-cle'), findsNothing);
    expect(toggle().onChanged, isNotNull);
  });

  testWidgets('réglages : une limite au-dessus de 5 € est refusée', (
    tester,
  ) async {
    await show(tester, const ClaudeSection());
    await tester.enterText(
      find.widgetWithText(TextField, 'Limite par mois'),
      '12',
    );
    await tester.ensureVisible(find.text('Enregistrer le budget'));
    await tester.tap(find.text('Enregistrer le budget'));
    await tester.pump();
    expect(find.textContaining('entre 0 et 5'), findsOneWidget);
  });

  testWidgets('question : dit ce qui part, signale un nombre absent', (
    tester,
  ) async {
    final soup = Recipe(
      title: 'Soupe',
      steps: [RecipeStep(text: 'Laisser mijoter 20 min.')],
    );
    await show(
      tester,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => askClaudeDialog(c, recipe: soup),
          child: const Text('ouvrir'),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Envoyé à Anthropic'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Combien de temps ?');
    await tester.pump();
    await tester.tap(find.text('Envoyer'));
    await tester.pumpAndSettle();
    expect(find.text('40 min.'), findsOneWidget);
    expect(find.text('Nombre absent de la recette'), findsOneWidget);
    expect(find.textContaining('Coût estimé'), findsOneWidget);
  });

  testWidgets('question sur la bibliothèque : rien à envoyer si rien ne '
      'correspond', (tester) async {
    await show(
      tester,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => askClaudeDialog(c),
          child: const Text('ouvrir'),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Une idée de sushi ?');
    await tester.pumpAndSettle();
    expect(find.textContaining('rien ne sera envoyé'), findsOneWidget);
    final send = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(send.onPressed, isNull);
  });
}
