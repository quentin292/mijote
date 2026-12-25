import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/core/widgets/recipe_image.dart';
import 'package:mijote/data/db/database.dart';
import 'package:mijote/data/photo_key.dart';
import 'package:mijote/data/repository.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/features/editor/recipe_editor.dart';
import 'package:mijote/import/import_service.dart';
import 'package:mijote/import/photo_search.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _Services implements AppServices {
  _Services(this.repo);
  @override
  final AppRepository repo;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Search extends PhotoSearch {
  _Search(this.answer);
  final Future<LinkedPhoto?> answer;
  final titles = <String>[];
  @override
  Future<LinkedPhoto?> findSure(String title) {
    titles.add(title);
    return answer;
  }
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

  Future<void> open(WidgetTester tester, ImportDraft draft, _Search search) async {
    tester.view.physicalSize = const Size(500, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          servicesProvider.overrideWithValue(services),
          tagsProvider.overrideWith((_) => Stream.value(const [])),
          categoriesProvider.overrideWith((_) => Stream.value(const [])),
          recipesProvider.overrideWith((_) => Stream.value(const [])),
          photoSearchProvider.overrideWithValue(() async => search),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: RecipeEditor(initial: draft.recipe, draft: draft, onSaved: (_) {})),
        ),
      ),
    );
    await tester.pump();
  }

  const credit = '${FoundPhoto.creditPrefix}Gaufre, https://commons.test/1';

  testWidgets('import sans image : la vraie photo remplace le dessin', (tester) async {
    final answer = Completer<LinkedPhoto?>();
    final search = _Search(answer.future);
    await open(tester, ImportDraft(Recipe(title: 'Gaufres')), search);
    expect(search.titles, ['Gaufres']);
    expect(find.byType(RecipePlaceholder), findsOneWidget);
    expect(find.textContaining('Recherche d\'une vraie photo'), findsOneWidget);
    answer.complete((credit: credit, bytes: _png));
    await tester.pumpAndSettle();
    expect(find.byType(RecipePlaceholder), findsNothing);
    expect(find.textContaining('trouvée automatiquement'), findsOneWidget);
    expect(find.text(credit), findsOneWidget);
    // Le dessin reste proposé, même avec une photo.
    expect(find.text('Photo ou dessin du plat'), findsOneWidget);
    // L'auteur part avec sa photo.
    await tester.tap(find.byTooltip('Retirer la photo'));
    await tester.pumpAndSettle();
    expect(find.text(credit), findsNothing);
    expect(find.byType(RecipePlaceholder), findsOneWidget);
  });

  testWidgets('aucune photo sûre : le dessin reste', (tester) async {
    await open(tester, ImportDraft(Recipe(title: 'Gaufres')), _Search(Future.value()));
    await tester.pumpAndSettle();
    expect(find.byType(RecipePlaceholder), findsOneWidget);
    expect(find.textContaining('Recherche d\'une vraie photo'), findsNothing);
  });

  testWidgets('image d’origine : aucune recherche', (tester) async {
    final search = _Search(Future.value());
    await open(tester, ImportDraft(Recipe(title: 'Gaufres'))..imageBytes = Uint8List.fromList(_png), search);
    await tester.pumpAndSettle();
    expect(search.titles, isEmpty);
  });

  testWidgets('dessin choisi pendant la recherche : il n’est pas remplacé', (tester) async {
    final answer = Completer<LinkedPhoto?>();
    await open(tester, ImportDraft(Recipe(title: 'Gaufres')), _Search(answer.future));
    await tester.tap(find.text('Photo ou dessin du plat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dessin'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Utiliser ce dessin'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();
    answer.complete((credit: credit, bytes: _png));
    await tester.pumpAndSettle();
    expect(find.text(credit), findsNothing);
    expect(find.textContaining('trouvée automatiquement'), findsNothing);
  });
}
