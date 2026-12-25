import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

/// Base SQLite conservée par le navigateur. `sqlite3.wasm` et
/// `drift_worker.js` (dossier `web/`) doivent suivre les versions de `sqlite3`
/// et de `drift` indiquées dans `pubspec.lock`.
QueryExecutor openDatabase(String path) => DatabaseConnection.delayed(() async {
      final result = await WasmDatabase.open(
        databaseName: 'clairemomix',
        sqlite3Uri: Uri.parse('sqlite3.wasm'),
        driftWorkerUri: Uri.parse('drift_worker.js'),
      );
      return result.resolvedExecutor;
    }());

QueryExecutor openMemory() => throw UnsupportedError('Base en mémoire réservée aux tests.');
