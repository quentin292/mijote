// Ce dont le Mac a besoin et qu'un test ordinaire ne voit pas : le Trousseau,
// l'adresse locale de la connexion Google et l'exécution de yt-dlp.
// Lancer sur un Mac : flutter test integration_test/mac_test.dart -d macos
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:mijote/import/media/ytdlp.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> _roundTrip(FlutterSecureStorage s) async {
  await s.write(key: 'essai.mac', value: 'valeur');
  expect(await s.read(key: 'essai.mac'), 'valeur');
  await s.delete(key: 'essai.mac');
  expect(await s.read(key: 'essai.mac'), isNull);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Trousseau, réglage par défaut',
    (_) => _roundTrip(const FlutterSecureStorage()),
  );

  testWidgets(
    'Trousseau de session',
    (_) => _roundTrip(
      const FlutterSecureStorage(
        mOptions: MacOsOptions(usesDataProtectionKeychain: false),
      ),
    ),
  );

  testWidgets('adresse locale de la connexion Google', (_) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => (r.response..write('ok')).close());
    expect(await http.read(Uri.parse('http://127.0.0.1:${server.port}')), 'ok');
    await server.close(force: true);
  });

  testWidgets('yt-dlp s\'installe et s\'exécute', (_) async {
    final dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'essai-outils'),
    );
    addTearDown(() => dir.delete(recursive: true));
    // ignore: avoid_print
    print('Dossier : ${dir.path}');
    final y = YtDlpManager(dir);
    final version = await y.install();
    final r = await Process.run(y.binary.path, ['--version']);
    // ignore: avoid_print
    print('yt-dlp ${r.exitCode} ${r.stdout} ${r.stderr}');
    expect((r.stdout as String).trim(), version);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
