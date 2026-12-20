/// Chiffrement des échanges de synchronisation (AES-256-GCM) et
/// dérivation de clé à partir du code d'appairage (PBKDF2).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

final _rand = Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList(List.generate(n, (_) => _rand.nextInt(256)));

const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // sans 0/O/1/I

/// Code d'appairage lisible, 8 caractères (≈ 40 bits), ex. « K7QF-M2XA ».
String generatePairingCode() {
  final c = List.generate(8, (_) => _codeAlphabet[_rand.nextInt(_codeAlphabet.length)]).join();
  return '${c.substring(0, 4)}-${c.substring(4)}';
}

String normalizePairingCode(String input) =>
    input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '').replaceAll('0', 'O').replaceAll('1', 'I');

class SyncCrypto {
  static final _aes = AesGcm.with256bits();

  /// Clé temporaire d'appairage dérivée du code et de l'appareil hôte.
  static Future<List<int>> pairingKey(String code, String hostDeviceId) async {
    final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 60000, bits: 256);
    final key = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(normalizePairingCode(code))),
      nonce: utf8.encode('mijote-pair:$hostDeviceId'),
    );
    return key.extractBytes();
  }

  /// Secret partagé final à partir des deux moitiés aléatoires.
  static Future<String> combineSecret(List<int> a, List<int> b) async {
    final h = await Sha256().hash([...a, ...b]);
    return base64Encode(h.bytes);
  }

  static Future<String> encrypt(List<int> key, Map<String, dynamic> payload) async {
    final nonce = randomBytes(12);
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode({...payload, '_ts': DateTime.now().millisecondsSinceEpoch})),
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    return base64Encode(box.concatenation());
  }

  /// Déchiffre et vérifie l'intégrité et la fraîcheur du message.
  static Future<Map<String, dynamic>> decrypt(List<int> key, String data) async {
    final bytes = base64Decode(data.trim());
    final box = SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16);
    final clear = await _aes.decrypt(box, secretKey: SecretKey(key));
    final j = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    final ts = j['_ts'] as int? ?? 0;
    if ((DateTime.now().millisecondsSinceEpoch - ts).abs() > const Duration(minutes: 10).inMilliseconds) {
      throw const FormatException('Message expiré : vérifiez l\'heure des appareils.');
    }
    return j;
  }
}
