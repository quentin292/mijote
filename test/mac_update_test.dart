// Remplacement de l'application sur Mac, avec le vrai fichier publié.
// MIJOTE_TEST_ZIP=…/Clairemomix-macOS.zip flutter test test/mac_update_test.dart
@TestOn('mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/app/mac_update.dart';
import 'package:mijote/app/version.dart';
import 'package:path/path.dart' as p;

void main() {
  final zip = Platform.environment['MIJOTE_TEST_ZIP'];
  const installed = '/Applications/Clairemomix.app';
  late Directory work;

  setUp(() => work = Directory.systemTemp.createTempSync('maj-mac-'));
  tearDown(() => work.deleteSync(recursive: true));

  test('refuse un fichier qui n’est pas la version annoncée', () async {
    await expectLater(
      unpackMacUpdate(File(zip!), Directory(p.join(work.path, 'a')), '0.0.1'),
      throwsA(isA<ProcessException>()),
    );
  }, skip: zip == null);

  test(
    'remplace l’ancienne version et ouvre la nouvelle',
    () async {
      final current = Directory(installed);
      expect(
        current.existsSync(),
        isFalse,
        reason: 'à lancer sur une machine d’essai',
      );
      // L'« ancienne » version : la même, reconnaissable à un fichier en plus.
      final old = await unpackMacUpdate(
        File(zip!),
        Directory(p.join(work.path, 'ancienne')),
        appVersion,
      );
      await old.rename(installed);
      addTearDown(() => current.deleteSync(recursive: true));
      final mark = File('$installed/ancienne')..createSync();
      final executable = '$installed/Contents/MacOS/Clairemomix';
      expect(replaceableMacApp(executable)?.path, installed);

      final next = await unpackMacUpdate(
        File(zip),
        Directory(p.join(work.path, 'nouvelle')),
        appVersion,
      );
      final running = await Process.start('/bin/sleep', ['3']);
      await replaceMacApp(current: current, next: next, waitFor: running.pid);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(mark.existsSync(), isTrue, reason: 'attend la fermeture');
      await running.exitCode;

      await Future<void>.delayed(const Duration(seconds: 30));
      expect(mark.existsSync(), isFalse);
      expect(next.existsSync(), isFalse);
      final open = await Process.run('/usr/bin/pgrep', ['-f', executable]);
      expect(open.exitCode, 0, reason: 'la nouvelle version reste ouverte');
      await Process.run('/usr/bin/pkill', ['-f', executable]);
      final data = p.join(
        Platform.environment['HOME']!,
        'Library/Application Support/fr.mijote.mijote/Clairemomix/mijote.sqlite',
      );
      expect(File(data).existsSync(), isTrue, reason: 'elle a démarré');
    },
    skip: zip == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
