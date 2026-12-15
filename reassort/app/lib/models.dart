class Ref {
  final String cip;
  final String name;
  final String depot; // ROBOT | PHARMA
  final int? maxQty;
  final int pos;
  final bool hidden;
  final int? qty;
  final bool validated;
  final String zone; // nom de la zone géographique (C1H…), vide si aucune
  const Ref({
    required this.cip,
    required this.name,
    required this.depot,
    required this.maxQty,
    required this.pos,
    required this.hidden,
    required this.qty,
    required this.validated,
    this.zone = '',
  });

  bool get robot => depot == 'ROBOT';

  /// Quantité affichée : celle saisie, sinon le maximum.
  int get shownQty => qty ?? maxQty ?? 0;

  factory Ref.fromMap(Map<String, Object?> m) => Ref(
        cip: m['cip'] as String,
        name: m['name'] as String,
        depot: m['depot'] as String,
        maxQty: m['max_qty'] as int?,
        pos: (m['pos'] as int?) ?? 0,
        hidden: ((m['hidden'] as int?) ?? 0) == 1,
        qty: m['qty'] as int?,
        validated: ((m['validated'] as int?) ?? 0) == 1,
        zone: (m['zone'] as String?) ?? '',
      );
}

/// Une case du plan des tiroirs (ligne r, colonne c, nom de zone, ordre d'apparition).
class Zone {
  final String name;
  final int ord, r, c;
  const Zone(this.name, this.ord, this.r, this.c);
}

class OrderLine {
  final int id;
  final String cip;
  final String name;
  final String depot;
  final int qty;
  final bool prepared;
  const OrderLine(this.id, this.cip, this.name, this.depot, this.qty, this.prepared);

  factory OrderLine.fromMap(Map<String, Object?> m) => OrderLine(
        m['id'] as int,
        m['cip'] as String,
        m['name'] as String,
        m['depot'] as String,
        m['qty'] as int,
        ((m['prepared'] as int?) ?? 0) == 1,
      );
}

String fmtDateTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}h${two(d.minute)}';
}
