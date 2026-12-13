class Ref {
  final String cip;
  final String name;
  final String depot; // ROBOT | PHARMA
  final int? maxQty;
  final int pos;
  final bool hidden;
  final int? qty;
  final bool validated;
  final bool famille;
  const Ref({
    required this.cip,
    required this.name,
    required this.depot,
    required this.maxQty,
    required this.pos,
    required this.hidden,
    required this.qty,
    required this.validated,
    this.famille = false,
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
        famille: ((m['famille'] as int?) ?? 0) == 1,
      );
}

class OrderLine {
  final int id;
  final String cip;
  final String name;
  final String depot;
  final int qty;
  final bool prepared;
  final bool famille;
  const OrderLine(this.id, this.cip, this.name, this.depot, this.qty, this.prepared, [this.famille = false]);

  factory OrderLine.fromMap(Map<String, Object?> m) => OrderLine(
        m['id'] as int,
        m['cip'] as String,
        m['name'] as String,
        m['depot'] as String,
        m['qty'] as int,
        ((m['prepared'] as int?) ?? 0) == 1,
        ((m['fam'] as int?) ?? 0) == 1,
      );
}

String fmtDateTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}h${two(d.minute)}';
}
