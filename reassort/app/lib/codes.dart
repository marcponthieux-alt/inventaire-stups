/// Format de saisie pour la douchette :
///   référence sans famille substituable : CIP ⏎ FIN quantité ⏎
///   référence avec famille substituable : CIP ⏎ FIN FIN quantité ⏎
/// « FIN » = touche Échap (ESC, caractère 0x1B) ; à régler ici si la touche change.
const String kEnter = '\r';
const String kFin = '\x1B';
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
