import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/data/backup_service.dart';
import 'package:mijote/data/db/database.dart';
import 'package:mijote/data/image_store.dart';
import 'package:mijote/data/repository.dart';
import 'package:mijote/data/sync/sync_service.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';

class _Device {
  _Device(String id, String name, Directory tmp)
      : db = AppDatabase.memory(),
        images = ImageStore(Directory('${tmp.path}/$name')) {
    repo = AppRepository(db, id);
    engine = SyncEngine(repo: repo, images: images, deviceName: name);
  }
  final AppDatabase db;
  final ImageStore images;
  late final AppRepository repo;
  late final SyncEngine engine;
}

Uint8List _png() => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 1, 2, 3, 4]);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mijote'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('dépôt : enregistrer et relire une recette complète', () async {
    final d = _Device('aaaaaaaa-1111', 'PC', tmp);
    await d.repo.init();
    final cat = Category(name: 'Plats');
    await d.repo.saveCategory(cat);
    final r = Recipe(title: 'Pâtes', ingredients: [parseIngredientLine('300 g de pâtes')], steps: [RecipeStep(text: 'Cuire')], categoryIds: {cat.id});
    await d.repo.saveRecipe(r);
    final back = await d.repo.getRecipe(r.id);
    expect(back!.title, 'Pâtes');
    expect(back.ingredients.single.quantity, 300);
    expect(back.categoryIds, {cat.id});
    await d.db.close();
  });

  test('synchronisation bidirectionnelle, suppression et conflit', () async {
    final pc = _Device('aaaaaaaa-pc', 'PC', tmp);
    final phone = _Device('bbbbbbbb-phone', 'iPhone', tmp);
    await pc.repo.init();
    await phone.repo.init();
    await pc.engine.start(port: 0);
    await phone.engine.start(port: 0);

    // Appairage : le PC affiche un code, le téléphone le saisit.
    final code = pc.engine.startPairing();
    final name = await phone.engine.pairWith('127.0.0.1', pc.engine.port!, code);
    expect(name, 'PC');
    expect(await pc.repo.getPeer('bbbbbbbb-phone'), isNotNull);

    // Données de part et d'autre.
    final img = await pc.images.save(_png());
    final r1 = Recipe(title: 'Tarte', imageFile: img, ingredients: [parseIngredientLine('3 pommes')]);
    await pc.repo.saveRecipe(r1);
    final r2 = Recipe(title: 'Soupe');
    await phone.repo.saveRecipe(r2);

    var peer = (await phone.repo.getPeer('aaaaaaaa-pc'))!;
    var res = await phone.engine.syncWith(peer, '127.0.0.1', pc.engine.port!);
    expect(res.received, 1);
    expect(res.sent, 1);
    expect(res.imagesReceived, 1);
    expect((await phone.repo.loadRecipes()).map((r) => r.title).toSet(), {'Tarte', 'Soupe'});
    expect((await pc.repo.loadRecipes()).map((r) => r.title).toSet(), {'Tarte', 'Soupe'});
    expect(await phone.images.exists(img!), isTrue);

    // Suppression propagée.
    await pc.repo.deleteRecipe(r2.id);
    peer = (await phone.repo.getPeer('aaaaaaaa-pc'))!;
    await phone.engine.syncWith(peer, '127.0.0.1', pc.engine.port!);
    expect((await phone.repo.loadRecipes()).map((r) => r.title), ['Tarte']);

    // Modification simultanée : aucune perte.
    final onPc = (await pc.repo.getRecipe(r1.id))!..title = 'Tarte du PC';
    await pc.repo.saveRecipe(onPc);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final onPhone = (await phone.repo.getRecipe(r1.id))!..title = 'Tarte du téléphone';
    await phone.repo.saveRecipe(onPhone);
    peer = (await phone.repo.getPeer('aaaaaaaa-pc'))!;
    res = await phone.engine.syncWith(peer, '127.0.0.1', pc.engine.port!);
    expect(res.conflicts, greaterThan(0));
    expect((await pc.repo.getRecipe(r1.id))!.title, 'Tarte du téléphone');
    expect((await phone.repo.getRecipe(r1.id))!.title, 'Tarte du téléphone');
    final conflicts = await pc.repo.watchConflicts().first;
    expect(conflicts.map((c) => c.title), contains('Tarte du PC'));

    // Mauvais code refusé.
    phone.engine.startPairing();
    expect(() => pc.engine.pairWith('127.0.0.1', phone.engine.port!, 'AAAA-AAAA'), throwsA(isA<SyncException>()));

    pc.engine.dispose();
    phone.engine.dispose();
  });

  test('sauvegarde puis restauration sur un nouvel appareil', () async {
    final a = _Device('aaaaaaaa-a', 'A', tmp);
    await a.repo.init();
    final img = await a.images.save(_png());
    await a.repo.saveRecipe(Recipe(title: 'Gratin', imageFile: img));
    await a.repo.saveTag(Tag(name: 'Rapide'));
    final backup = BackupService(a.repo, a.images, Directory('${tmp.path}/bk-a'));
    final bytes = await backup.buildArchive();

    final b = _Device('bbbbbbbb-b', 'B', tmp);
    await b.repo.init();
    final restore = BackupService(b.repo, b.images, Directory('${tmp.path}/bk-b'));
    final report = await restore.restoreFrom(bytes);
    expect(report.merge.applied, 2);
    expect(report.images, 1);
    expect((await b.repo.loadRecipes()).single.title, 'Gratin');
    expect(await b.images.exists(img!), isTrue);
  });
}
