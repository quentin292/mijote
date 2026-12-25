/// Synchronisation par le Google Drive de l'utilisateur.
///
/// Chaque appareil écrit un seul fichier, le sien (`appareil-<id>.json`), qui
/// contient toutes ses données, et lit ceux des autres. Deux appareils
/// n'écrivent donc jamais au même endroit. La fusion est celle de la
/// synchronisation locale : la version la plus récente gagne, et une recette
/// modifiée des deux côtés garde l'autre version dans « Conflits ».
library;

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../image_store.dart';
import '../repository.dart';
import 'drive_client.dart';

const _devicePrefix = 'appareil-';
const _photoPrefix = 'photo-';
const _formatVersion = 1;

class DriveSyncEngine {
  DriveSyncEngine(this.repo, this.images);
  final AppRepository repo;
  final ImageStore images;

  static const _stateKey = 'drive.state';

  /// Oublie ce qui a déjà été lu et envoyé (changement de compte Google).
  Future<void> reset() => repo.setSetting(_stateKey, '{}');

  /// Renvoie le nombre d'éléments reçus.
  Future<int> sync(DriveClient drive, String deviceName) async {
    final state = jsonDecode(await repo.getSetting(_stateKey) ?? '{}') as Map<String, dynamic>;
    // Empreinte du dernier fichier lu, et plus grand horodatage qu'il contenait.
    final read = Map<String, String>.from(state['read'] as Map? ?? const {});
    final seen = Map<String, String>.from(state['seen'] as Map? ?? const {});
    Future<void> save() => repo.setSetting(_stateKey, jsonEncode({'read': read, 'seen': seen, 'sent': state['sent']}));

    final files = {for (final f in await drive.list()) f.name: f};
    final myName = '$_devicePrefix${repo.deviceId}.json';

    // 1. Lit les autres appareils.
    var received = 0;
    for (final f in files.values) {
      if (f.name == myName || !f.name.startsWith(_devicePrefix) || read[f.name] == f.md5) continue;
      final j = jsonDecode(utf8.decode(await drive.download(f.id))) as Map<String, dynamic>;
      if ((j['version'] as int) > _formatVersion) {
        throw DriveException('Un autre appareil utilise une version plus récente de Clairemomix. Mettez celui-ci à jour.');
      }
      final device = j['device'] as String;
      final entities = [
        for (final e in j['entities'] as List) SyncEntity.fromJson(Map<String, dynamic>.from(e as Map)),
      ];
      final maxHlc = entities.fold('', (m, e) => e.hlc.compareTo(m) > 0 ? e.hlc : m);
      final local = {for (final e in await repo.changesSince('')) '${e.type}:${e.id}': e.hlc};
      final before = seen[device] ?? '';
      // Une version déjà connue et dépassée ici n'est pas un conflit : l'autre
      // appareil n'a simplement pas encore lu la nôtre.
      entities.removeWhere((e) {
        final mine = local['${e.type}:${e.id}'];
        return mine != null && (mine == e.hlc || (mine.compareTo(e.hlc) > 0 && e.hlc.compareTo(before) <= 0));
      });
      // Les photos d'abord : une recette ne s'affiche jamais sans la sienne.
      final photos = <DriveFile>[];
      for (final e in entities) {
        final name = e.type == EntityTypes.recipe && !e.deleted ? e.data['imageFile'] as String? : null;
        final remote = files['$_photoPrefix$name'];
        if (name != null && remote != null && !await images.exists(name)) photos.add(remote);
      }
      for (final group in photos.slices(6)) {
        await Future.wait([
          for (final p in group)
            drive.download(p.id).then((bytes) => images.write(p.name.substring(_photoPrefix.length), bytes)),
        ]);
      }
      final report = await repo.mergeEntities(entities,
          fromDevice: device, lastSyncedLocalHlc: (j['seen'] as Map)[repo.deviceId] as String? ?? '');
      received += report.applied;
      read[f.name] = f.md5;
      seen[device] = maxHlc;
      await save();
    }

    // 2. Envoie les photos, avant les données qui les citent.
    for (final name in await repo.referencedImages()) {
      if (files.containsKey('$_photoPrefix$name')) continue;
      final bytes = await images.read(name);
      if (bytes != null) await drive.write('$_photoPrefix$name', bytes);
    }

    // 3. Envoie les données de cet appareil si elles ont changé.
    final bytes = utf8.encode(jsonEncode({
      'version': _formatVersion,
      'device': repo.deviceId,
      'name': deviceName,
      'seen': seen,
      'entities': [for (final e in await repo.changesSince('')) e.toJson()],
    }));
    final digest = md5.convert(bytes).toString();
    if (files[myName] == null || state['sent'] != digest) {
      await drive.write(myName, bytes, id: files[myName]?.id);
      state['sent'] = digest;
    }
    await save();
    return received;
  }
}

enum DrivePhase { off, idle, syncing, error }

/// Déclenche la synchronisation : à l'ouverture, au retour au premier plan,
/// 4 s après une modification, puis toutes les 2 minutes.
class DriveController extends ChangeNotifier {
  DriveController(this._engine, this._repo, {required this.deviceName, required this.load, required this.store, this.afterSync});

  final DriveSyncEngine _engine;
  final AppRepository _repo;
  final String Function() deviceName;

  /// Lecture et écriture du compte dans le coffre sécurisé.
  final Future<DriveAccount?> Function() load;
  final Future<void> Function(DriveAccount?) store;

  /// Appelé après chaque synchronisation réussie.
  final Future<void> Function()? afterSync;

  DriveClient? _client;
  Timer? _periodic;
  Timer? _debounce;
  StreamSubscription<void>? _changes;
  bool _again = false;

  DrivePhase phase = DrivePhase.off;
  String? error;
  bool needsLogin = false;
  DateTime? lastSyncAt;

  bool get connected => _client != null;
  DriveAccount? get account => _client?.account;

  Future<void> start() async {
    final a = await load();
    if (a != null) _open(a);
  }

  Future<void> connect(DriveAccount a) async {
    await store(a);
    await _engine.reset();
    _close();
    _open(a);
  }

  /// Oublie le compte sur cet appareil. Les recettes et le Drive restent.
  Future<void> disconnect() async {
    await store(null);
    _close();
    phase = DrivePhase.off;
    error = null;
    needsLogin = false;
    notifyListeners();
  }

  void _open(DriveAccount a) {
    _client = DriveClient(a);
    phase = DrivePhase.idle;
    _changes = _repo.localChanges.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 4), syncNow);
    });
    _periodic = Timer.periodic(const Duration(minutes: 2), (_) => syncNow());
    unawaited(syncNow());
  }

  void _close() {
    _client?.close();
    _client = null;
    _periodic?.cancel();
    _debounce?.cancel();
    _changes?.cancel();
  }

  Future<void> syncNow() async {
    final client = _client;
    if (client == null) return;
    if (phase == DrivePhase.syncing) {
      _again = true;
      return;
    }
    phase = DrivePhase.syncing;
    notifyListeners();
    try {
      await _engine.sync(client, deviceName());
      error = null;
      needsLogin = false;
      lastSyncAt = DateTime.now();
    } on DriveException catch (e) {
      error = e.message;
      needsLogin = e.needsLogin;
    } catch (e) {
      error = 'La synchronisation a échoué : $e';
    }
    // Déconnecté ou reconnecté entre-temps.
    if (_client != client) return;
    phase = error == null ? DrivePhase.idle : DrivePhase.error;
    notifyListeners();
    if (error == null) await afterSync?.call();
    if (_again) {
      _again = false;
      unawaited(syncNow());
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }
}
