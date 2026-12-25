import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/data/drive/drive_client.dart';
import 'package:mijote/data/drive/drive_sync.dart';
import 'package:mijote/features/settings/drive_section.dart';

class _Drive extends ChangeNotifier implements DriveController {
  DriveAccount? received;
  @override
  bool get connected => false;
  @override
  Future<void> connect(DriveAccount a) async => received = a;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Services implements AppServices {
  @override
  final _Drive drive = _Drive();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('un autre ordinateur se relie avec le lien copié', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = _Services();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [servicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(
            body: SingleChildScrollView(child: DriveSection()),
          ),
        ),
      ),
    );

    final field = find.widgetWithText(TextField, 'Lien copié');
    await tester.enterText(field, 'https://exemple.fr/#lien=abc');
    await tester.tap(find.text('Relier avec ce lien'));
    await tester.pump();
    expect(find.textContaining('n\'est pas valable'), findsOneWidget);
    expect(services.drive.received, isNull);

    const account = DriveAccount(
      clientId: 'id',
      clientSecret: 's',
      refreshToken: 'r',
    );
    await tester.enterText(field, '$webAppUrl#lien=${account.encode()}');
    await tester.tap(find.text('Relier avec ce lien'));
    await tester.pumpAndSettle();
    expect(services.drive.received?.refreshToken, 'r');
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });
}
