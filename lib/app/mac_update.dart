/// Remplacement de Clairemomix par sa nouvelle version sur Mac.
///
/// La nouvelle version est décompressée et vérifiée à côté, puis un petit
/// script attend la fermeture de l'application, échange les deux et relance.
/// Si l'échange échoue, l'ancienne version est remise en place.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Application qui contient [executable] (`…/Clairemomix.app/Contents/MacOS/…`),
/// ou null si elle ne peut pas être remplacée : dossier non modifiable, ou
/// application ouverte sans avoir été rangée dans Applications (macOS la lance
/// alors depuis une copie en lecture seule).
Directory? replaceableMacApp(String executable) {
  final app = Directory(p.dirname(p.dirname(p.dirname(executable))));
  if (p.extension(app.path) != '.app' ||
      app.path.contains('/AppTranslocation/')) {
    return null;
  }
  for (final path in [app.path, app.parent.path]) {
    if (Process.runSync('/bin/test', ['-w', path]).exitCode != 0) return null;
  }
  return app;
}

/// Décompresse [zip] dans [dir] et vérifie que c'est bien la version annoncée,
/// complète et non altérée.
Future<Directory> unpackMacUpdate(
  File zip,
  Directory dir,
  String version,
) async {
  if (dir.existsSync()) await dir.delete(recursive: true);
  await dir.create(recursive: true);
  await _run('/usr/bin/ditto', ['-x', '-k', zip.path, dir.path]);
  final app = Directory(p.join(dir.path, 'Clairemomix.app'));
  await _run('/usr/bin/codesign', ['--verify', '--deep', '--strict', app.path]);
  final found = await _run('/usr/libexec/PlistBuddy', [
    '-c',
    'Print :CFBundleShortVersionString',
    p.join(app.path, 'Contents', 'Info.plist'),
  ]);
  if (found.trim() != version) {
    throw ProcessException(
      'PlistBuddy',
      const [],
      'version ${found.trim()} au lieu de $version',
    );
  }
  return app;
}

/// Lance l'échange, qui attend la fin du processus [waitFor].
Future<void> replaceMacApp({
  required Directory current,
  required Directory next,
  required int waitFor,
}) => Process.start('/bin/sh', [
  '-c',
  _swap,
  'sh',
  '$waitFor',
  current.path,
  next.path,
], mode: ProcessStartMode.detached);

const _swap = r'''
n=0
while kill -0 "$1" 2>/dev/null && [ $n -lt 150 ]; do sleep 0.2; n=$((n+1)); done
old="$3.ancienne"
rm -rf "$old"
if mv "$2" "$old"; then
  if mv "$3" "$2"; then rm -rf "$old"; else rm -rf "$2"; mv "$old" "$2"; fi
fi
/usr/bin/open "$2"
''';

Future<String> _run(String cmd, List<String> args) async {
  final r = await Process.run(cmd, args);
  if (r.exitCode != 0) {
    throw ProcessException(cmd, args, '${r.stderr}'.trim(), r.exitCode);
  }
  return r.stdout as String;
}
