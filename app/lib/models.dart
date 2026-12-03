// Modèles de données de l'application.

class Ref {
  final String cip;
  final String name;
  final String form;
  final int unitsPerBox;
  final bool active;
  final String? lgoDate; // dernière mise à jour du LGO (génération du fichier d'import)

  const Ref({
    required this.cip,
    required this.name,
    this.form = '',
    this.unitsPerBox = 1,
    this.active = true,
    this.lgoDate,
  });

  factory Ref.fromMap(Map<String, dynamic> m) => Ref(
        cip: m['cip'] as String,
        name: (m['name'] ?? '') as String,
        form: (m['form'] ?? '') as String,
        unitsPerBox: ((m['units_per_box'] ?? 1) as num).toInt(),
        active: ((m['active'] ?? 1) as num).toInt() == 1,
        lgoDate: m['lgo_date'] as String?,
      );

  Map<String, dynamic> toMap() => {
        'cip': cip,
        'name': name,
        'form': form,
        'units_per_box': unitsPerBox,
        'active': active ? 1 : 0,
        'lgo_date': lgoDate,
      };
}

/// Types d'inventaire.
class SessionType {
  static const reception = 'RECEPTION';
  static const rotation = 'ROTATION';
  static const ecart = 'ECART';
  static const libre = 'LIBRE';

  static String label(String t) => switch (t) {
        reception => 'Inventaire réception',
        rotation => 'Faibles rotations',
        ecart => 'Contrôle des écarts',
        libre => 'Inventaire libre',
        _ => t,
      };

  static String hashtag(String t) => switch (t) {
        reception => '#INV_RECEPTION',
        rotation => '#INV_ROTATION',
        ecart => '#INV_ECART',
        libre => '#INV_LIBRE',
        _ => '#INVENTAIRE',
      };
}

class Result {
  static const conforme = 'CONFORME';
  static const ecart = 'ECART';
  static const sansTheo = 'SANSTHEO';

  static String compute(int? theo, int total) {
    if (theo == null) return sansTheo;
    return theo == total ? conforme : ecart;
  }

  static String label(String r) => r == sansTheo ? 'SANS THÉO' : r;
}

/// Une ligne à inventorier dans une session.
class SessionItem {
  final String cip;
  String name;
  int unitsPerBox;
  int? theo;
  bool offList;

  SessionItem({
    required this.cip,
    required this.name,
    required this.unitsPerBox,
    this.theo,
    this.offList = false,
  });

  factory SessionItem.fromMap(Map<String, dynamic> m) => SessionItem(
        cip: m['cip'] as String,
        name: m['name'] as String,
        unitsPerBox: (m['upb'] as num).toInt(),
        theo: (m['theo'] as num?)?.toInt(),
        offList: m['off'] == true,
      );

  Map<String, dynamic> toMap() => {
        'cip': cip,
        'name': name,
        'upb': unitsPerBox,
        'theo': theo,
        'off': offList,
      };
}

class CountRecord {
  final String id;
  final String sessionId;
  final String sessionType;
  final String countedAt;
  final String collaborator;
  final String cip;
  final String name;
  final int unitsPerBox;
  final int? theo;
  final int boxes;
  final int units;
  final int total;
  final String result;
  final String lot;
  final String exp;
  final String serial;
  final String comment;
  final bool offList;
  final String device;

  const CountRecord({
    required this.id,
    required this.sessionId,
    required this.sessionType,
    required this.countedAt,
    required this.collaborator,
    required this.cip,
    required this.name,
    required this.unitsPerBox,
    required this.theo,
    required this.boxes,
    required this.units,
    required this.total,
    required this.result,
    this.lot = '',
    this.exp = '',
    this.serial = '',
    this.comment = '',
    this.offList = false,
    this.device = '',
  });

  int? get diff => theo == null ? null : total - theo!;

  factory CountRecord.fromMap(Map<String, dynamic> m) => CountRecord(
        id: m['id'] as String,
        sessionId: (m['session_id'] ?? '') as String,
        sessionType: (m['session_type'] ?? '') as String,
        countedAt: (m['counted_at'] ?? '') as String,
        collaborator: (m['collaborator'] ?? '') as String,
        cip: (m['cip'] ?? '') as String,
        name: (m['name'] ?? '') as String,
        unitsPerBox: ((m['units_per_box'] ?? 1) as num).toInt(),
        theo: (m['theo'] as num?)?.toInt(),
        boxes: ((m['boxes'] ?? 0) as num).toInt(),
        units: ((m['units'] ?? 0) as num).toInt(),
        total: ((m['total'] ?? 0) as num).toInt(),
        result: (m['result'] ?? '') as String,
        comment: (m['comment'] ?? '') as String,
        offList: ((m['off_list'] ?? 0) as num).toInt() == 1,
        device: (m['device'] ?? '') as String,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'session_id': sessionId,
        'session_type': sessionType,
        'counted_at': countedAt,
        'collaborator': collaborator,
        'cip': cip,
        'name': name,
        'units_per_box': unitsPerBox,
        'theo': theo,
        'boxes': boxes,
        'units': units,
        'total': total,
        'result': result,
        'lot': '',
        'exp': '',
        'serial': '',
        'comment': comment,
        'off_list': offList ? 1 : 0,
        'device': device,
      };
}

/// Élément d'une liste de contrôle (rotations / écarts).
class ControlEntry {
  final Ref ref;
  final String? lastDate;
  final String? lastWho;
  final int? ageDays;
  final CountRecord? ecart;
  final String? aliceDate;

  ControlEntry({required this.ref, this.lastDate, this.lastWho, this.ageDays, this.ecart, this.aliceDate});
}

class Proposal {
  final String id;
  final String kind;
  final List<String> cips;
  final String createdAt;

  Proposal({required this.id, required this.kind, required this.cips, required this.createdAt});
}

String nowIso() {
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

/// "2026-11-30T21:52:00" -> "30/11/2026 21:52"
String fmtDateTime(String iso) {
  if (iso.length < 16) return iso;
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)} ${iso.substring(11, 16)}';
}

String fmtDate(String iso) =>
    iso.length < 10 ? iso : '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

/// 39 unités, 5 par boîte -> "7 bt + 4 u"
String decomp(int total, int upb) {
  final u = upb <= 0 ? 1 : upb;
  return '${total ~/ u} bt + ${total % u} u';
}

/// Prénom + 2 premières lettres du nom : ("marie", "dupont") -> "Marie Du."
String formatCollaborator(String first, String last) {
  String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
  final f = first.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) => w.split('-').map(cap).join('-')).join(' ');
  final l = last.trim().replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
  if (f.isEmpty) return '';
  if (l.isEmpty) return f;
  final two = l.length >= 2 ? l.substring(0, 2) : l;
  return '$f ${cap(two)}.';
}


/// Stocks lus par le PC dans un PDF du LGO (ou par photo de la feuille imprimée).
class StockRow {
  final String cip;
  final String name;
  final int unitsPerBox;
  final int stock;
  final int? received;
  final bool known;
  StockRow({required this.cip, required this.name, required this.unitsPerBox, required this.stock, this.received, this.known = true});

  factory StockRow.fromMap(Map<String, dynamic> m) => StockRow(
        cip: m['cip'] as String,
        name: (m['name'] ?? '') as String,
        unitsPerBox: ((m['units_per_box'] ?? 1) as num).toInt(),
        stock: (m['stock'] as num).toInt(),
        received: (m['received'] as num?)?.toInt(),
        known: m['known'] != false,
      );
}

class StockSnapshot {
  final String type; // RECEPTIONNES ou INVENTAIRE (ou PHOTO)
  final String source; // texte affiché : « PDF du LGO … » / « photo de la feuille »
  final String generatedAt;
  final DateTime fetchedAt;
  final int ageAtFetch; // minutes
  final List<StockRow> rows;
  final List<String>? list; // liste de contrôle proposée par le PC (faibles rotations / écarts)
  final String? listKind;

  StockSnapshot({
    required this.type,
    required this.source,
    required this.generatedAt,
    required this.fetchedAt,
    required this.ageAtFetch,
    required this.rows,
    this.list,
    this.listKind,
  });

  bool get hasStocks => rows.isNotEmpty;
  bool get isReceptionList => type == 'RECEPTIONNES' || type == 'PHOTO';

  int get ageMinutes => ageAtFetch + DateTime.now().difference(fetchedAt).inMinutes;
  Map<String, int> get stocks => {for (final r in rows) r.cip: r.stock};

  String get label => hasStocks
      ? '$source · généré il y a $ageMinutes min · ${rows.length} produit(s)'
      : '$source · sans stocks';
}
