// Test de bout en bout de la transcription locale (nécessite le réseau pour
// le modèle). Lancer : flutter test integration_test -d linux
// avec MIJOTE_TEST_AUDIO=/chemin/vers/un/fichier/audio (m4a, mp4, wav…).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mijote/domain/spoken_recipe_parser.dart';
import 'package:mijote/import/media/audio_fetcher.dart';
import 'package:mijote/import/media/transcriber.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('télécharge le modèle, transcrit et analyse une recette dite', (tester) async {
    final path = Platform.environment['MIJOTE_TEST_AUDIO'];
    if (path == null) {
      markTestSkipped('MIJOTE_TEST_AUDIO non défini');
      return;
    }
    final t = Transcriber(const TranscriptionSettings(enabled: true), AudioFetcher());
    var last = 0.0;
    await t.downloadModel(TranscriptionModel.base, onProgress: (p) => last = p);
    expect(await t.isModelReady(TranscriptionModel.base), isTrue);
    expect(last, closeTo(1, 0.001));
    final text = await t.transcribeFile(File(path));
    // ignore: avoid_print
    print('TRANSCRIPTION:\n$text');
    final r = parseSpokenRecipe(text);
    // ignore: avoid_print
    print('INGRÉDIENTS: ${r.ingredients.map((i) => '${i.quantity} ${i.unit ?? ''} ${i.name}').join(' | ')}');
    // ignore: avoid_print
    print('ÉTAPES: ${r.steps.map((s) => s.text).join(' | ')}');
    expect(r.ingredients.map((i) => i.name).join(' '), contains('farine'));
    expect(r.steps, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
