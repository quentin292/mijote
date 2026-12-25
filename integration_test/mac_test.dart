// Ce dont le Mac a besoin et qu'un test ordinaire ne voit pas : le Trousseau,
// l'adresse locale de la connexion Google et l'exécution de yt-dlp.
// Efface la clé Claude enregistrée : à lancer sur une machine d'essai.
// flutter test integration_test/mac_test.dart -d macos
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/import/media/ytdlp.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Les machines de GitHub partagent leur adresse : sans jeton, la limite de
/// lectures anonymes y est souvent déjà atteinte (403).
class _GitHubClient extends http.BaseClient {
  final _inner = http.Client();
  final _token = Platform.environment['GITHUB_TOKEN'];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (_token != null && request.url.host == 'api.github.com') {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    return _inner.send(request);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Trousseau : clé gardée puis effacée', (_) async {
    final services = await AppServices.create();
    await services.saveClaudeKey('cle-d-essai');
    expect(await services.hasClaudeKey(), isTrue);
    await services.saveClaudeKey('');
    expect(await services.hasClaudeKey(), isFalse);
  });

  testWidgets('adresse locale de la connexion Google', (_) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => (r.response..write('ok')).close());
    expect(await http.read(Uri.parse('http://127.0.0.1:${server.port}')), 'ok');
    await server.close(force: true);
  });

  testWidgets('yt-dlp s’installe et s’exécute', (_) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'essai-outils'));
    await dir.create(recursive: true);
    addTearDown(() => dir.delete(recursive: true));
    final ytdlp = YtDlpManager(dir, client: _GitHubClient());
    final version = await ytdlp.install();
    expect(await ytdlp.installedVersion(), version);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
