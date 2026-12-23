import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/features/cook/cook_mode_screen.dart';

const _toggle =
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';

void main() {
  late int calls;

  void mockWakelock({required bool works}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(_toggle, (message) async {
          calls++;
          return const StandardMessageCodec().encodeMessage(
            works ? <Object?>[null] : <Object?>['erreur', 'refusé', null],
          );
        });
  }

  setUp(() => calls = 0);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(_toggle, null);
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      recipeProvider.overrideWith(
        (ref, id) => Stream.value(
          Recipe(
            id: id,
            title: 'Soupe',
            steps: [RecipeStep(text: 'Mixer la soupe.')],
          ),
        ),
      ),
    ],
    child: MaterialApp(theme: buildTheme(Brightness.light), home: home),
  );

  testWidgets('écran gardé allumé, réactivé au retour, libéré à la sortie', (
    tester,
  ) async {
    mockWakelock(works: true);
    await tester.pumpWidget(app(const CookModeScreen(id: 'r1')));
    await tester.pumpAndSettle();
    expect(calls, 1, reason: 'activé à l’ouverture');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, 2, reason: 'réactivé au retour');
    expect(find.textContaining('maintenu allumé'), findsNothing);

    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpAndSettle();
    expect(calls, 3, reason: 'libéré à la sortie');
  });

  testWidgets('prévient si l’appareil refuse', (tester) async {
    mockWakelock(works: false);
    await tester.pumpWidget(app(const CookModeScreen(id: 'r1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('maintenu allumé'), findsOneWidget);
  });
}
