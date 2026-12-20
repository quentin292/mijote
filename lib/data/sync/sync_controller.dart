/// Pilote la synchronisation automatique : serveur local, annonce
/// Bonjour/mDNS, découverte des appareils appairés, synchronisation
/// périodique et après chaque modification.
library;

import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../repository.dart';
import 'sync_service.dart';

class DiscoveredDevice {
  DiscoveredDevice(this.deviceId, this.name, this.host, this.port);
  final String deviceId;
  final String name;
  final String host;
  final int port;
}

enum SyncPhase { idle, syncing, error }

class SyncController extends ChangeNotifier {
  SyncController(this.engine, this.repo);

  final SyncEngine engine;
  final AppRepository repo;

  final Map<String, DiscoveredDevice> discovered = {};
  final Map<String, String> peerStatus = {};
  SyncPhase phase = SyncPhase.idle;
  String? lastMessage;
  DateTime? lastSyncAt;
  bool enabled = true;
  bool discoveryAvailable = true;
  List<String> localAddresses = [];

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  Timer? _periodic;
  Timer? _debounce;
  StreamSubscription<void>? _changesSub;
  StreamSubscription<String>? _remoteSub;
  bool _busy = false;

  Future<void> start() async {
    if (!enabled) return;
    try {
      await engine.start();
    } catch (e) {
      lastMessage = 'Le serveur de synchronisation n\'a pas pu démarrer : $e';
      phase = SyncPhase.error;
      notifyListeners();
      return;
    }
    localAddresses = await _localIps();
    await _startBonjour();
    _changesSub ??= repo.localChanges.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 4), () => syncAll(silent: true));
    });
    _remoteSub ??= engine.onRemoteSync.listen((name) {
      lastMessage = 'Synchronisé avec $name';
      lastSyncAt = DateTime.now();
      notifyListeners();
    });
    _periodic ??= Timer.periodic(const Duration(minutes: 2), (_) => syncAll(silent: true));
    notifyListeners();
    unawaited(syncAll(silent: true));
  }

  Future<void> stop() async {
    _periodic?.cancel();
    _periodic = null;
    _debounce?.cancel();
    await _changesSub?.cancel();
    _changesSub = null;
    await _remoteSub?.cancel();
    _remoteSub = null;
    try {
      await _broadcast?.stop();
      await _discovery?.stop();
    } catch (_) {}
    _broadcast = null;
    _discovery = null;
    await engine.stop();
    notifyListeners();
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await repo.setSetting('sync.enabled', v ? '1' : '0');
    if (v) {
      await start();
    } else {
      await stop();
    }
  }

  Future<List<String>> _localIps() async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      return [for (final i in ifs) for (final a in i.addresses) a.address];
    } catch (_) {
      return [];
    }
  }

  Future<void> _startBonjour() async {
    final port = engine.port;
    if (port == null) return;
    try {
      _broadcast = BonsoirBroadcast(
        service: BonsoirService(
          name: 'Mijote ${engine.deviceName}',
          type: syncServiceType,
          port: port,
          attributes: {'id': repo.deviceId.substring(0, 36.clamp(0, repo.deviceId.length)), 'v': '$protocolVersion'},
        ),
      );
      await _broadcast!.initialize();
      await _broadcast!.start();

      _discovery = BonsoirDiscovery(type: syncServiceType);
      await _discovery!.initialize();
      _discovery!.eventStream?.listen((event) {
        switch (event) {
          case BonsoirDiscoveryServiceFoundEvent():
            final d = _discovery;
            if (d != null) event.service.resolve(d.serviceResolver);
          case BonsoirDiscoveryServiceResolvedEvent():
            _onResolved(event.service);
          case BonsoirDiscoveryServiceUpdatedEvent():
            _onResolved(event.service);
          case BonsoirDiscoveryServiceLostEvent():
            discovered.removeWhere((_, d) => d.name == event.service.name.replaceFirst('Mijote ', ''));
            notifyListeners();
          default:
            break;
        }
      });
      await _discovery!.start();
    } catch (e) {
      discoveryAvailable = false;
      debugPrint('Bonjour indisponible : $e');
    }
  }

  void _onResolved(BonsoirService s) {
    final id = s.attributes['id'];
    if (id == null || id == repo.deviceId) return;
    final host = s.hostAddresses.where((a) => !a.contains(':')).firstOrNull ?? s.hostAddresses.firstOrNull ?? s.hostname;
    if (host == null) return;
    discovered[id] = DiscoveredDevice(id, s.name.replaceFirst('Mijote ', ''), host, s.port);
    notifyListeners();
    unawaited(_syncKnown(id, silent: true));
  }

  Future<void> _syncKnown(String deviceId, {bool silent = false}) async {
    final peer = await repo.getPeer(deviceId);
    if (peer != null) await syncPeer(peer, silent: silent);
  }

  /// Adresse à essayer pour un pair : découverte en cours, sinon dernière connue.
  (String, int)? addressFor(SyncPeerRow peer) {
    final d = discovered[peer.deviceId];
    if (d != null) return (d.host, d.port);
    if (peer.lastAddress != null) return (peer.lastAddress!, peer.lastPort ?? defaultSyncPort);
    return null;
  }

  Future<void> syncAll({bool silent = false}) async {
    if (!enabled || !engine.isRunning) return;
    final peers = await repo.loadPeers();
    for (final p in peers) {
      await syncPeer(p, silent: silent);
    }
  }

  Future<SyncResult?> syncPeer(SyncPeerRow peer, {bool silent = false}) async {
    if (_busy) return null;
    final addr = addressFor(peer);
    if (addr == null) {
      peerStatus[peer.deviceId] = 'Introuvable sur le réseau';
      notifyListeners();
      return null;
    }
    _busy = true;
    phase = SyncPhase.syncing;
    peerStatus[peer.deviceId] = 'Synchronisation…';
    notifyListeners();
    try {
      final r = await engine.syncWith(peer, addr.$1, addr.$2);
      peerStatus[peer.deviceId] = r.describe();
      lastMessage = 'Synchronisé avec ${peer.name} : ${r.describe()}';
      lastSyncAt = DateTime.now();
      phase = SyncPhase.idle;
      return r;
    } on SyncException catch (e) {
      peerStatus[peer.deviceId] = e.message;
      if (!silent) lastMessage = e.message;
      phase = silent ? SyncPhase.idle : SyncPhase.error;
      if (!silent) rethrow;
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
