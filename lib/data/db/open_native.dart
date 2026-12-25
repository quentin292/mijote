import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// Base SQLite dans un fichier (applications installées).
QueryExecutor openDatabase(String path) => NativeDatabase.createInBackground(
      File(path),
      setup: (db) {
        db.execute('PRAGMA journal_mode = WAL;');
        db.execute('PRAGMA foreign_keys = ON;');
        db.execute('PRAGMA synchronous = NORMAL;');
      },
    );

QueryExecutor openMemory() => NativeDatabase.memory(
      setup: (db) => db.execute('PRAGMA foreign_keys = ON;'),
    );
