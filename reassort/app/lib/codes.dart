/// Format de saisie pour la douchette :
///   référence sans famille substituable : CIP ⏎ FIN quantité ⏎
///   référence avec famille substituable : CIP ⏎ FIN FIN quantité ⏎
/// « FIN » = touche Fin (End) du clavier. Pour la douchette Honeywell (réglage « Transmit Alternate Extended ASCII »,
/// actif par défaut), le caractère 0x87 (135) est transmis comme la touche Fin. L'ESC (0x1B) n'était pas reconnu.
const String kEnter = '\r';
const String kFin = '\u0087';
const int kRefsPerCode = 10;

String orderText(List<(String, int, bool)> lines) {
  final b = StringBuffer();
  for (final (cip, qty, famille) in lines) {
    b.write('$cip$kEnter${famille ? '$kFin$kFin' : kFin}$qty$kEnter');
  }
  return b.toString();
}

List<List<T>> chunksOf<T>(List<T> all, [int size = kRefsPerCode]) {
  final out = <List<T>>[];
  for (var i = 0; i < all.length; i += size) {
    out.add(all.sublist(i, i + size > all.length ? all.length : i + size));
  }
  return out;
}
