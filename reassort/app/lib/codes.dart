/// Format des codes lus par la douchette du robot Mekapharm : CIP ⏎ quantité ⏎ CIP ⏎ quantité ⏎ …
const String kEnter = '\r';
const int kRefsPerCode = 10;

String orderText(List<(String, int)> lines) {
  final b = StringBuffer();
  for (final (cip, qty) in lines) {
    b.write('$cip$kEnter$qty$kEnter');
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
