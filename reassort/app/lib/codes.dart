/// Deux formats de codes de commande :
///  - Mekapharm (lu par la douchette du robot) : CIP ⏎ quantité ⏎ CIP ⏎ quantité ⏎ …
///  - LGPI (douchette Honeywell) : CIP ⏎ Échap quantité ⏎ ; pour une famille générique (deux bulles
///    d'information à fermer) : CIP ⏎ Échap ⏎ Échap quantité ⏎. Sur Honeywell, la touche Échap est envoyée par le caractère 0x0F.
const String kEnter = '\r';
const String kEsc = '\x0F';
const int kRefsPerCode = 10;

String orderText(List<(String, int, bool)> lines, {bool lgpi = false}) {
  final b = StringBuffer();
  for (final (cip, qty, famille) in lines) {
    final esc = lgpi ? (famille ? '$kEsc$kEnter$kEsc' : kEsc) : '';
    b.write('$cip$kEnter$esc$qty$kEnter');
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
