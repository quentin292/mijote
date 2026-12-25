import 'dart:io';

import 'package:drift/drift.dart';

import 'db/database.dart';
import 'image_store.dart';

/// Photos dans un navigateur, qui n'a pas de dossier : elles vont dans une
/// table à part de la base, propre à la page web.
class WebImageStore extends ImageStore {
  WebImageStore(this._db) : super(Directory('images'));
  final AppDatabase _db;

  late final Future<void> _ready =
      _db.customStatement('CREATE TABLE IF NOT EXISTS web_images (name TEXT PRIMARY KEY, data BLOB NOT NULL)');

  @override
  Future<bool> exists(String name) async => await read(name) != null;

  @override
  Future<Uint8List?> read(String name) async {
    await _ready;
    final row = await _db
        .customSelect('SELECT data FROM web_images WHERE name = ?', variables: [Variable.withString(name)])
        .getSingleOrNull();
    return row?.read<Uint8List>('data');
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    await _ready;
    await _db.customStatement('INSERT OR REPLACE INTO web_images (name, data) VALUES (?, ?)', [name, bytes]);
  }

  @override
  Future<List<String>> list() async {
    await _ready;
    return [for (final r in await _db.customSelect('SELECT name FROM web_images').get()) r.read<String>('name')];
  }
}
