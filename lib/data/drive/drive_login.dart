/// Connexion à Google depuis l'ordinateur : le navigateur s'ouvre sur la page
/// de Google, qui renvoie ensuite vers une adresse locale (127.0.0.1) écoutée
/// le temps de la connexion. Protégée par PKCE et un `state` aléatoire.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../sync/sync_crypto.dart' show randomBytes;
import 'drive_client.dart';

String _random() => base64Url.encode(randomBytes(48)).replaceAll('=', '');

Future<DriveAccount> loginToDrive({
  required String clientId,
  required String clientSecret,
  required Future<bool> Function(Uri) openBrowser,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  try {
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = _random();
    final state = _random();
    final opened = await openBrowser(Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': driveScope,
      'code_challenge': base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', ''),
      'code_challenge_method': 'S256',
      'state': state,
      'access_type': 'offline',
      'prompt': 'consent',
    }));
    if (!opened) throw DriveException('Le navigateur n\'a pas pu s\'ouvrir.');

    final code = await _waitForCode(server, state).timeout(const Duration(minutes: 5),
        onTimeout: () => throw DriveException('La connexion n\'a pas été terminée à temps. Réessayez.'));
    return await DriveClient.exchangeCode(
        clientId: clientId, clientSecret: clientSecret, code: code, verifier: verifier, redirectUri: redirect);
  } finally {
    await server.close(force: true);
  }
}

Future<String> _waitForCode(HttpServer server, String state) async {
  await for (final req in server) {
    final q = req.uri.queryParameters;
    // Autre requête (icône du site, page ouverte par un tiers) : ignorée.
    if (q['state'] != state) {
      req.response.statusCode = 404;
      await req.response.close();
      continue;
    }
    final code = q['code'];
    req.response.headers.contentType = ContentType.html;
    req.response.write('<!doctype html><html lang="fr"><meta charset="utf-8"><title>Clairemomix</title>'
        '<body style="font-family:sans-serif;text-align:center;padding:15vh 20px">'
        '<h1>${code == null ? 'Connexion annulée' : 'C\'est fait'}</h1>'
        '<p>Vous pouvez fermer cette page et revenir dans Clairemomix.</p>');
    await req.response.close();
    if (code == null) throw DriveException('La connexion à Google a été annulée.');
    return code;
  }
  throw DriveException('La connexion à Google a été interrompue.');
}
