import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../app/services.dart';
import '../import/photo_search.dart';

/// Clé Pexels, gardée dans le coffre sécurisé de l'ordinateur. Elle n'est ni
/// synchronisée ni sauvegardée. Pas proposée sur la page web : la recherche de
/// photos avec un compte se fait sur l'ordinateur (choix de l'utilisateur).
class PhotoKey {
  const PhotoKey();
  static const _storage = FlutterSecureStorage();
  static const _name = 'pexels.apiKey';

  bool get available => !kIsWeb && AppServices.secureStorageAvailable;

  Future<String?> read() async {
    if (!available) return null;
    try {
      final key = await _storage.read(key: _name);
      return key == null || key.isEmpty ? null : key;
    } catch (_) {
      return null;
    }
  }

  /// Une valeur vide efface la clé.
  Future<void> save(String value) =>
      value.isEmpty ? _storage.delete(key: _name) : _storage.write(key: _name, value: value);
}

/// Recherche de photos prête à servir, avec la clé Pexels si elle existe.
/// Remplaçable dans les tests.
final photoSearchProvider = Provider<Future<PhotoSearch> Function()>((_) => loadPhotoSearch);

Future<PhotoSearch> loadPhotoSearch() async => PhotoSearch(pexelsKey: await const PhotoKey().read());
