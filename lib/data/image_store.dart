import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:path/path.dart' as p;

/// Stockage local des photos. Chaque fichier est nommé par l'empreinte de
/// son contenu : deux appareils qui ont la même photo ont le même nom, ce qui
/// simplifie la synchronisation et les sauvegardes.
class ImageStore {
  ImageStore(this.dir);
  final Directory dir;

  static String extensionFor(Uint8List bytes) {
    if (bytes.length > 4) {
      if (bytes[0] == 0x89 && bytes[1] == 0x50) return 'png';
      if (bytes[0] == 0x47 && bytes[1] == 0x49) return 'gif';
      if (bytes[0] == 0x52 && bytes[1] == 0x49 && bytes.length > 11 && bytes[8] == 0x57) return 'webp';
    }
    return 'jpg';
  }

  static bool looksLikeImage(Uint8List b) {
    if (b.length < 12) return false;
    final jpg = b[0] == 0xFF && b[1] == 0xD8;
    final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E;
    final gif = b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46;
    final webp = b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45;
    return jpg || png || gif || webp;
  }

  Future<String?> save(Uint8List bytes) async {
    if (!looksLikeImage(bytes)) return null;
    final name = '${sha256.convert(bytes).toString().substring(0, 40)}.${extensionFor(bytes)}';
    if (!await exists(name)) await put(name, bytes);
    return name;
  }

  static bool isValidName(String name) => RegExp(r'^[a-f0-9]{40}\.(jpg|png|gif|webp)$').hasMatch(name);

  File file(String name) => File(p.join(dir.path, name));

  Future<bool> exists(String name) => file(name).exists();

  Future<Uint8List?> read(String name) async {
    if (!isValidName(name)) return null;
    final f = file(name);
    return await f.exists() ? f.readAsBytes() : null;
  }

  Future<void> write(String name, Uint8List bytes) async {
    if (!isValidName(name) || !looksLikeImage(bytes)) return;
    final expected = sha256.convert(bytes).toString().substring(0, 40);
    if (!name.startsWith(expected)) return; // intégrité
    if (!await exists(name)) await put(name, bytes);
  }

  /// Écrit sans contrôle ; passer par [save] ou [write].
  @protected
  Future<void> put(String name, Uint8List bytes) async {
    await dir.create(recursive: true);
    final f = file(name);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  Future<List<String>> list() async {
    if (!await dir.exists()) return [];
    return dir.listSync().whereType<File>().map((f) => p.basename(f.path)).where(isValidName).toList();
  }
}
