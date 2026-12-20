/// Horloge logique hybride (HLC) : horodatage triable lexicographiquement
/// qui reste cohérent même si les horloges des appareils divergent.
/// Format : « 000001734712345678-0000-<appareil> ».
library;

class Hlc {
  Hlc(this.nodeId);

  final String nodeId;
  int _millis = 0;
  int _counter = 0;

  static String format(int millis, int counter, String node) =>
      '${millis.toString().padLeft(15, '0')}-${counter.toRadixString(16).padLeft(4, '0')}-$node';

  static (int, int, String)? parse(String hlc) {
    final parts = hlc.split('-');
    if (parts.length < 3) return null;
    final ms = int.tryParse(parts[0]);
    final c = int.tryParse(parts[1], radix: 16);
    if (ms == null || c == null) return null;
    return (ms, c, parts.sublist(2).join('-'));
  }

  /// Nouvel horodatage pour un changement local.
  String now() {
    final wall = DateTime.now().millisecondsSinceEpoch;
    if (wall > _millis) {
      _millis = wall;
      _counter = 0;
    } else {
      _counter++;
    }
    return format(_millis, _counter, nodeId);
  }

  /// Intègre un horodatage reçu d'un autre appareil.
  void receive(String remote) {
    final p = parse(remote);
    if (p == null) return;
    final wall = DateTime.now().millisecondsSinceEpoch;
    final (rm, rc, _) = p;
    if (wall > _millis && wall > rm) {
      _millis = wall;
      _counter = 0;
    } else if (rm > _millis) {
      _millis = rm;
      _counter = rc + 1;
    } else if (rm == _millis) {
      _counter = (rc > _counter ? rc : _counter) + 1;
    } else {
      _counter++;
    }
  }
}
