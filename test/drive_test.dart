import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mijote/app/defaults.dart';
import 'package:mijote/data/db/database.dart';
import 'package:mijote/data/drive/drive_client.dart';
import 'package:mijote/data/drive/drive_login.dart';
import 'package:mijote/data/drive/drive_sync.dart';
import 'package:mijote/data/image_store.dart';
import 'package:mijote/data/repository.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/import/import_service.dart';
import 'package:mijote/import/pending_import.dart';

const _account = DriveAccount(clientId: 'id.apps.googleusercontent.com', clientSecret: 's', refreshToken: 'r/1');

/// Imitation de l'API Google Drive, en mémoire.
class _FakeDrive {
  final files = <String, (String, Uint8List)>{};
  var writes = 0;

  DriveClient client() => DriveClient(_account, client: MockClient(_handle));

  Future<http.Response> _handle(http.Request r) async {
    if (r.url.host == 'oauth2.googleapis.com') {
      return http.Response(jsonEncode({'access_token': 'jeton', 'expires_in': 3600}), 200);
    }
    expect(r.headers['Authorization'], 'Bearer jeton');
    if (r.method == 'GET' && r.url.path == '/drive/v3/files') {
      expect(r.url.queryParameters['spaces'], 'appDataFolder');
      return http.Response(jsonEncode({
        'files': [
          for (final MapEntry(:key, value: (name, bytes)) in files.entries)
            {'id': key, 'name': name, 'md5Checksum': '${md5.convert(bytes)}'},
        ],
      }), 200);
    }
    if (r.method == 'GET') return http.Response.bytes(files[r.url.pathSegments.last]!.$2, 200);
    writes++;
    if (r.method == 'PATCH') {
      final id = r.url.pathSegments.last;
      files[id] = (files[id]!.$1, r.bodyBytes);
    } else {
      final body = latin1.decode(r.bodyBytes);
      final parts = body.split('--clairemomix-7f3b91d2c4');
      String content(String p) => p.substring(p.indexOf('\r\n\r\n') + 4, p.length - 2);
      final meta = jsonDecode(content(parts[1])) as Map;
      expect(meta['parents'], ['appDataFolder']);
      files['f${files.length}'] = (meta['name'] as String, latin1.encode(content(parts[2])));
    }
    return http.Response('{}', 200);
  }
}

class _Device {
  _Device(String id, Directory tmp)
      : db = AppDatabase.memory(),
        images = ImageStore(Directory('${tmp.path}/$id')) {
    repo = AppRepository(db, id);
    engine = DriveSyncEngine(repo, images);
  }
  final AppDatabase db;
  final ImageStore images;
  late final AppRepository repo;
  late final DriveSyncEngine engine;
}

void main() {
  late Directory tmp;
  late _FakeDrive drive;
  late _Device pc, phone;

  Future<void> sync(_Device d) => d.engine.sync(drive.client(), 'Test');

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('mijote-drive');
    drive = _FakeDrive();
    pc = _Device('aaaaaaaa-pc', tmp);
    phone = _Device('bbbbbbbb-phone', tmp);
    await pc.repo.init();
    await phone.repo.init();
  });
  tearDown(() async {
    await pc.db.close();
    await phone.db.close();
    tmp.deleteSync(recursive: true);
  });

  test('recettes, photos et suppressions circulent dans les deux sens', () async {
    final photo = await pc.images.save(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0, 0, 13, 200, 255, 3, 4]));
    final r = Recipe(title: 'Crêpes à la châtaigne', imageFile: photo);
    await pc.repo.saveRecipe(r);
    await sync(pc);
    await sync(phone);
    expect((await phone.repo.getRecipe(r.id))!.title, 'Crêpes à la châtaigne');
    expect(await phone.images.read(photo!), await pc.images.read(photo));

    await phone.repo.setRating(r.id, 5);
    final other = Recipe(title: 'Soupe');
    await phone.repo.saveRecipe(other);
    await phone.repo.deleteRecipe(other.id);
    await sync(phone);
    await sync(pc);
    expect((await pc.repo.getRecipe(r.id))!.rating, 5);
    expect((await pc.repo.loadRecipes()).length, 1);
  });

  test('sans changement, les appareils cessent d\'écrire', () async {
    await pc.repo.saveRecipe(Recipe(title: 'A'));
    await phone.repo.saveRecipe(Recipe(title: 'B'));
    for (var i = 0; i < 3; i++) {
      await sync(pc);
      await sync(phone);
    }
    final before = drive.writes;
    await sync(pc);
    await sync(phone);
    expect(drive.writes, before);
  });

  test('modifications simultanées : la plus récente gagne, l\'autre est gardée', () async {
    final r = Recipe(title: 'Départ');
    await pc.repo.saveRecipe(r);
    await sync(pc);
    await sync(phone);
    await sync(pc);

    await pc.repo.saveRecipe((await pc.repo.getRecipe(r.id))!..title = 'PC');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await phone.repo.saveRecipe((await phone.repo.getRecipe(r.id))!..title = 'iPhone');
    await sync(pc);
    await sync(phone);
    await sync(pc);
    expect((await pc.repo.getRecipe(r.id))!.title, 'iPhone');
    expect((await phone.repo.getRecipe(r.id))!.title, 'iPhone');
    expect((await phone.db.select(phone.db.syncConflicts).get()).single.title, 'PC');
  });

  test('une version pas encore relue par l\'autre appareil n\'est pas un conflit', () async {
    final r = Recipe(title: 'Départ');
    await pc.repo.saveRecipe(r);
    await sync(pc);
    await sync(phone);
    await sync(pc);
    await pc.repo.saveRecipe((await pc.repo.getRecipe(r.id))!..title = 'Corrigé');
    // L'iPhone change autre chose sans avoir vu la correction.
    await phone.repo.saveRecipe(Recipe(title: 'Autre'));
    final id = drive.files.entries.firstWhere((f) => f.value.$1.contains('aaaaaaaa')).key;
    final old = drive.files[id]!;
    await sync(pc);
    final corrected = drive.files[id]!;
    drive.files[id] = old;
    await sync(phone);
    drive.files[id] = corrected;
    await sync(pc);
    await sync(phone);
    expect(await pc.db.select(pc.db.syncConflicts).get(), isEmpty);
    expect(await phone.db.select(phone.db.syncConflicts).get(), isEmpty);
    expect((await phone.repo.getRecipe(r.id))!.title, 'Corrigé');
  });

  test('un nouvel appareil ne remplace pas les catégories déjà modifiées', () async {
    await seedDefaultsIfNeeded(pc.repo);
    await pc.repo.saveCategory((await pc.repo.loadCategories()).first..name = 'Mes entrées');
    await sync(pc);
    await seedDefaultsIfNeeded(phone.repo);
    await sync(phone);
    await sync(pc);
    expect((await phone.repo.loadCategories()).first.name, 'Mes entrées');
    expect((await pc.repo.loadCategories()).first.name, 'Mes entrées');
  });

  test('un lien envoyé depuis l\'iPhone est importé par l\'ordinateur', () async {
    final asked = await requestImport(phone.repo, 'https://cuisine.example/crepes');
    expect((await requestImport(phone.repo, 'https://cuisine.example/crepes')).id, asked.id);
    await sync(phone);
    await sync(pc);
    final page = '<html><script type="application/ld+json">${jsonEncode({
          '@type': 'Recipe',
          'name': 'Crepes',
          'recipeIngredient': ['250 g de farine', '3 oeufs'],
          'recipeInstructions': 'Melanger.',
        })}</script></html>';
    await completePendingImports(pc.repo, pc.images,
        () async => ImportService(fetcher: Fetcher(client: MockClient((_) async => http.Response(page, 200)))));
    await sync(pc);
    await sync(phone);
    final done = (await phone.repo.getRecipe(asked.id))!;
    expect(done.title, 'Crepes');
    expect(done.ingredients.length, 2);
    expect(isPendingImport(done), isFalse);
  });

  test('un import impossible garde le lien et n\'est pas retenté', () async {
    final asked = await requestImport(pc.repo, 'https://cuisine.example/x');
    var calls = 0;
    for (var i = 0; i < 2; i++) {
      await completePendingImports(pc.repo, pc.images, () async => ImportService(fetcher: Fetcher(client: MockClient((_) async {
            calls++;
            return http.Response('', 404);
          }))));
    }
    final r = (await pc.repo.getRecipe(asked.id))!;
    expect(calls, 1);
    expect(r.sourceUrl, 'https://cuisine.example/x');
    expect(r.extractionWarnings.first, contains('introuvable'));
    // Restée vide : le même lien la redemande, sans doublon.
    expect((await requestImport(pc.repo, 'https://cuisine.example/x')).id, asked.id);
    expect(isPendingImport((await pc.repo.getRecipe(asked.id))!), isTrue);
  });

  test('code de liaison : aller-retour, lien complet et texte invalide', () {
    final a = DriveAccount.decode('https://exemple.fr/mijote/#lien=${_account.encode()}')!;
    expect((a.clientId, a.clientSecret, a.refreshToken), (_account.clientId, 's', 'r/1'));
    expect(DriveAccount.decode('n\'importe quoi'), isNull);
    expect(DriveAccount.decode(''), isNull);
  });

  test('autorisation expirée : demande une nouvelle connexion', () async {
    final c = DriveClient(_account, client: MockClient((_) async => http.Response('{"error":"invalid_grant"}', 400)));
    await expectLater(c.list(), throwsA(isA<DriveException>().having((e) => e.needsLogin, 'needsLogin', isTrue)));
  });

  test('connexion : une réponse sans le bon « state » est ignorée, une annulation est signalée', () async {
    int? wrong;
    final login = loginToDrive(
      clientId: 'id',
      clientSecret: 's',
      openBrowser: (u) async {
        expect(u.queryParameters['scope'], driveScope);
        final back = Uri.parse(u.queryParameters['redirect_uri']!);
        expect(back.host, '127.0.0.1');
        Future(() async {
          wrong = (await http.get(back.replace(queryParameters: {'state': 'faux', 'code': 'x'}))).statusCode;
          await http.get(back.replace(queryParameters: {'state': u.queryParameters['state']!, 'error': 'access_denied'}));
        });
        return true;
      },
    );
    await expectLater(login, throwsA(isA<DriveException>().having((e) => e.message, 'message', contains('annulée'))));
    expect(wrong, 404);
  });
}
