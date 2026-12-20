/// Synchronisation directe entre appareils sur le réseau local.
///
/// - Aucun serveur externe : chaque appareil ouvert expose un petit serveur
///   HTTP sur le réseau local, annoncé par Bonjour/mDNS (« _mijote._tcp »).
/// - Appairage unique par code (8 caractères) ; ensuite tous les échanges
///   sont chiffrés et authentifiés (AES-256-GCM) avec un secret partagé.
/// - Algorithme : chaque côté compare l'inventaire (id → horodatage HLC) de
///   l'autre ; la version la plus récente gagne ; une modification
///   simultanée d'une recette conserve l'autre version dans « Conflits ».
/// - Les photos sont identifiées par leur empreinte et copiées si absentes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:http/http.dart' as http;

import '../db/database.dart';
import '../image_store.dart';
import '../repository.dart';
import 'sync_crypto.dart';

const syncServiceType = '_mijote._tcp';
const defaultSyncPort = 47862;
const protocolVersion = 1;

class SyncException implements Exception {
  SyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SyncResult {
  int received = 0;
  int sent = 0;
  int conflicts = 0;
  int imagesReceived = 0;
  int imagesSent = 0;
  String describe() {
    if (received == 0 && sent == 0 && imagesReceived == 0 && imagesSent == 0) return 'Déjà à jour';
    final parts = <String>[];
    if (received > 0) parts.add('$received reçu${received > 1 ? 's' : ''}');
    if (sent > 0) parts.add('$sent envoyé${sent > 1 ? 's' : ''}');
    if (imagesReceived + imagesSent > 0) parts.add('${imagesReceived + imagesSent} photo(s)');
    if (conflicts > 0) parts.add('$conflicts conflit(s) conservé(s)');
    return parts.join(' · ');
  }
}

class PairingSession {
  PairingSession(this.code, this.expiresAt);
  final String code;
  final DateTime expiresAt;
  int attempts = 0;
  bool get expired => DateTime.now().isAfter(expiresAt) || attempts >= 5;
}

/// Serveur + client de synchronisation.
class SyncEngine {
  SyncEngine({required this.repo, required this.images, required this.deviceName, http.Client? client})
      : _client = client ?? http.Client();

  final AppRepository repo;
  final ImageStore images;
  String deviceName;
  final http.Client _client;

  HttpServer? _server;
  PairingSession? pairing;
  final _peerSyncedController = StreamController<String>.broadcast();

  /// Émis quand un appareil distant vient de se synchroniser avec nous.
  Stream<String> get onRemoteSync => _peerSyncedController.stream;

  int? get port => _server?.port;
  bool get isRunning => _server != null;

  Future<void> start({int port = defaultSyncPort}) async {
    if (_server != null) return;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    } on SocketException {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server!.idleTimeout = const Duration(seconds: 30);
    _server!.listen(_handle, onError: (_) {});
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  /// Ouvre une fenêtre d'appairage de 3 minutes et renvoie le code à afficher.
  String startPairing() {
    pairing = PairingSession(generatePairingCode(), DateTime.now().add(const Duration(minutes: 3)));
    return pairing!.code;
  }

  void cancelPairing() => pairing = null;

  // ------------------------------------------------------------- Serveur

  Future<void> _handle(HttpRequest req) async {
    try {
      req.response.headers.contentType = ContentType.json;
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/mijote/info') {
        _json(req, {'app': 'mijote', 'deviceId': repo.deviceId, 'name': deviceName, 'protocol': protocolVersion});
        return;
      }
      if (req.method != 'POST') {
        _error(req, 404, 'not found');
        return;
      }
      final body = await utf8.decoder.bind(req).join().timeout(const Duration(seconds: 60));
      if (body.length > 50 * 1024 * 1024) {
        _error(req, 413, 'too large');
        return;
      }
      final envelope = jsonDecode(body) as Map<String, dynamic>;
      if (path == '/mijote/pair') {
        await _handlePair(req, envelope);
      } else if (path == '/mijote/rpc') {
        await _handleRpc(req, envelope);
      } else {
        _error(req, 404, 'not found');
      }
    } catch (e) {
      _error(req, 400, 'bad request');
    }
  }

  Future<void> _handlePair(HttpRequest req, Map<String, dynamic> env) async {
    final session = pairing;
    if (session == null || session.expired) {
      _error(req, 403, 'pairing closed');
      return;
    }
    session.attempts++;
    final key = await SyncCrypto.pairingKey(session.code, repo.deviceId);
    Map<String, dynamic> msg;
    try {
      msg = await SyncCrypto.decrypt(key, env['data'] as String);
    } catch (_) {
      _error(req, 401, 'bad code');
      return;
    }
    final peerId = msg['deviceId'] as String;
    final peerName = msg['name'] as String;
    final half = base64Decode(msg['half'] as String);
    final myHalf = randomBytes(32);
    final secret = await SyncCrypto.combineSecret(half, myHalf);
    await repo.savePeer(SyncPeersCompanion.insert(
      deviceId: peerId,
      name: peerName,
      secret: secret,
      lastAddress: Value(req.connectionInfo?.remoteAddress.address),
      lastPort: Value(msg['port'] as int?),
    ));
    pairing = null;
    final reply = await SyncCrypto.encrypt(key, {
      'deviceId': repo.deviceId,
      'name': deviceName,
      'half': base64Encode(myHalf),
    });
    _json(req, {'data': reply});
  }

  Future<void> _handleRpc(HttpRequest req, Map<String, dynamic> env) async {
    final peerId = env['from'] as String?;
    final peer = peerId == null ? null : await repo.getPeer(peerId);
    if (peer == null) {
      _error(req, 401, 'unknown device');
      return;
    }
    final key = base64Decode(peer.secret);
    final Map<String, dynamic> msg;
    try {
      msg = await SyncCrypto.decrypt(key, env['data'] as String);
    } catch (_) {
      _error(req, 401, 'auth failed');
      return;
    }
    final op = msg['op'] as String?;
    Map<String, dynamic> result;
    switch (op) {
      case 'manifest':
        result = {'manifest': await _manifest(), 'images': (await repo.referencedImages()).toList()};
      case 'get':
        final ids = Set<String>.from(msg['keys'] as List);
        final all = await repo.changesSince('');
        result = {'entities': all.where((e) => ids.contains('${e.type}:${e.id}')).map((e) => e.toJson()).toList()};
      case 'put':
        final entities = (msg['entities'] as List).map((e) => SyncEntity.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        final report = await repo.mergeEntities(entities, fromDevice: peer.deviceId, lastSyncedLocalHlc: peer.pushedUpTo);
        result = {'applied': report.applied, 'conflicts': report.conflicts};
      case 'imageGet':
        final bytes = await images.read(msg['name'] as String);
        result = {'data': bytes == null ? null : base64Encode(bytes)};
      case 'imagePut':
        await images.write(msg['name'] as String, base64Decode(msg['data'] as String));
        result = {'ok': true};
      case 'done':
        final ownMax = (await repo.changesSince('')).fold<String>('', (m, e) => e.hlc.compareTo(m) > 0 ? e.hlc : m);
        await repo.updatePeer(peer.deviceId, SyncPeersCompanion(
          pushedUpTo: Value(ownMax),
          lastSyncAt: Value(DateTime.now()),
          lastAddress: Value(req.connectionInfo?.remoteAddress.address),
          lastPort: Value(msg['port'] as int?),
          lastError: const Value(null),
        ));
        _peerSyncedController.add(peer.name);
        result = {'ok': true};
      default:
        _error(req, 400, 'unknown op');
        return;
    }
    _json(req, {'data': await SyncCrypto.encrypt(key, result)});
  }

  Future<Map<String, String>> _manifest() async {
    final all = await repo.changesSince('');
    return {for (final e in all) '${e.type}:${e.id}': e.hlc};
  }

  void _json(HttpRequest req, Map<String, dynamic> body) {
    req.response.statusCode = 200;
    req.response.write(jsonEncode(body));
    req.response.close();
  }

  void _error(HttpRequest req, int code, String msg) {
    req.response.statusCode = code;
    req.response.write(jsonEncode({'error': msg}));
    req.response.close();
  }

  // -------------------------------------------------------------- Client

  Future<Map<String, dynamic>?> probe(String host, int port) async {
    try {
      final res = await _client.get(Uri.parse('http://${_host(host)}:$port/mijote/info')).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      return j['app'] == 'mijote' ? j : null;
    } catch (_) {
      return null;
    }
  }

  String _host(String h) => h.contains(':') && !h.startsWith('[') ? '[$h]' : h;

  /// Appaire cet appareil avec l'hôte qui affiche [code].
  Future<String> pairWith(String host, int port, String code) async {
    final info = await probe(host, port);
    if (info == null) throw SyncException('Aucun appareil Clairemomix ne répond à cette adresse.');
    final hostId = info['deviceId'] as String;
    if (hostId == repo.deviceId) throw SyncException('Impossible de s\'appairer avec soi-même.');
    final key = await SyncCrypto.pairingKey(code, hostId);
    final myHalf = randomBytes(32);
    final payload = await SyncCrypto.encrypt(key, {
      'deviceId': repo.deviceId,
      'name': deviceName,
      'half': base64Encode(myHalf),
      'port': this.port,
    });
    final http.Response res;
    try {
      res = await _client
          .post(Uri.parse('http://${_host(host)}:$port/mijote/pair'), body: jsonEncode({'data': payload}))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw SyncException('La connexion à l\'autre appareil a échoué.');
    }
    if (res.statusCode == 401) throw SyncException('Code incorrect.');
    if (res.statusCode == 403) throw SyncException('L\'autre appareil n\'attend pas d\'appairage (code expiré ?).');
    if (res.statusCode != 200) throw SyncException('Appairage refusé (${res.statusCode}).');
    final reply = await SyncCrypto.decrypt(key, (jsonDecode(res.body) as Map)['data'] as String);
    final secret = await SyncCrypto.combineSecret(myHalf, base64Decode(reply['half'] as String));
    await repo.savePeer(SyncPeersCompanion.insert(
      deviceId: reply['deviceId'] as String,
      name: reply['name'] as String,
      secret: secret,
      lastAddress: Value(host),
      lastPort: Value(port),
    ));
    return reply['name'] as String;
  }

  Future<Map<String, dynamic>> _rpc(SyncPeerRow peer, String host, int port, Map<String, dynamic> msg) async {
    final key = base64Decode(peer.secret);
    final data = await SyncCrypto.encrypt(key, msg);
    final http.Response res;
    try {
      res = await _client
          .post(Uri.parse('http://${_host(host)}:$port/mijote/rpc'), body: jsonEncode({'from': repo.deviceId, 'data': data}))
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw SyncException('${peer.name} est injoignable.');
    }
    if (res.statusCode == 401) {
      throw SyncException('${peer.name} ne reconnaît plus cet appareil : refaites l\'appairage.');
    }
    if (res.statusCode != 200) throw SyncException('Erreur de synchronisation (${res.statusCode}).');
    return SyncCrypto.decrypt(key, (jsonDecode(res.body) as Map)['data'] as String);
  }

  /// Synchronisation complète et bidirectionnelle avec un appareil appairé.
  Future<SyncResult> syncWith(SyncPeerRow peer, String host, int port) async {
    final result = SyncResult();
    try {
      final remote = await _rpc(peer, host, port, {'op': 'manifest'});
      final remoteManifest = Map<String, String>.from(remote['manifest'] as Map);
      final remoteImages = Set<String>.from(remote['images'] as List);
      final local = await repo.changesSince('');
      final localManifest = {for (final e in local) '${e.type}:${e.id}': e};

      // 1. Récupère ce qui est plus récent chez l'autre.
      final toGet = <String>[];
      remoteManifest.forEach((k, h) {
        final mine = localManifest[k];
        if (mine == null || h.compareTo(mine.hlc) > 0) toGet.add(k);
      });
      for (var i = 0; i < toGet.length; i += 200) {
        final chunk = toGet.sublist(i, (i + 200).clamp(0, toGet.length));
        final got = await _rpc(peer, host, port, {'op': 'get', 'keys': chunk});
        final entities = (got['entities'] as List).map((e) => SyncEntity.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        final report = await repo.mergeEntities(entities, fromDevice: peer.deviceId, lastSyncedLocalHlc: peer.pushedUpTo);
        result.received += report.applied;
        result.conflicts += report.conflicts;
      }

      // 2. Envoie ce qui est plus récent ici.
      final toPut = local.where((e) {
        final theirs = remoteManifest['${e.type}:${e.id}'];
        return theirs == null || e.hlc.compareTo(theirs) > 0;
      }).toList();
      for (var i = 0; i < toPut.length; i += 100) {
        final chunk = toPut.sublist(i, (i + 100).clamp(0, toPut.length));
        final r = await _rpc(peer, host, port, {'op': 'put', 'entities': chunk.map((e) => e.toJson()).toList()});
        result.sent += (r['applied'] as int? ?? 0);
        result.conflicts += (r['conflicts'] as int? ?? 0);
      }

      // 3. Photos.
      final mineImages = await repo.referencedImages();
      for (final name in remoteImages) {
        if (!ImageStore.isValidName(name) || await images.exists(name)) continue;
        final r = await _rpc(peer, host, port, {'op': 'imageGet', 'name': name});
        final d = r['data'] as String?;
        if (d != null) {
          await images.write(name, Uint8List.fromList(base64Decode(d)));
          result.imagesReceived++;
        }
      }
      for (final name in mineImages.difference(remoteImages)) {
        final bytes = await images.read(name);
        if (bytes == null) continue;
        await _rpc(peer, host, port, {'op': 'imagePut', 'name': name, 'data': base64Encode(bytes)});
        result.imagesSent++;
      }

      // 4. Clôture : chacun mémorise l'état synchronisé.
      final localMax = (await repo.changesSince('')).fold<String>('', (m, e) => e.hlc.compareTo(m) > 0 ? e.hlc : m);
      await _rpc(peer, host, port, {'op': 'done', 'localMax': localMax, 'port': this.port});
      await repo.updatePeer(peer.deviceId, SyncPeersCompanion(
        pushedUpTo: Value(localMax),
        lastSyncAt: Value(DateTime.now()),
        lastAddress: Value(host),
        lastPort: Value(port),
        lastError: const Value(null),
      ));
      return result;
    } on SyncException catch (e) {
      await repo.updatePeer(peer.deviceId, SyncPeersCompanion(lastError: Value(e.message)));
      rethrow;
    }
  }

  void dispose() {
    stop();
    _peerSyncedController.close();
    _client.close();
  }
}
