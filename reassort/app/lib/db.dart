import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'csv_import.dart';
import 'models.dart';

/// Base locale du téléphone (fonctionne sans réseau).
class Db {
  Db._();
  static final Db instance = Db._();
  Database? _db;

  Future<Database> get db async => _db ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'reassort.db');
    return openDatabase(path, version: 4, onUpgrade: (d, o, n) async {
      if (o < 4) {
        await d.execute("ALTER TABLE refs ADD COLUMN zone TEXT DEFAULT ''");
        await d.execute('CREATE TABLE zones(r INTEGER, c INTEGER, name TEXT, ord INTEGER, PRIMARY KEY(r, c))');
      }
      if (o < 3) await d.execute('ALTER TABLE refs ADD COLUMN famille_set INTEGER DEFAULT 0');
      if (o < 2) {
        await d.execute('ALTER TABLE refs ADD COLUMN famille INTEGER DEFAULT 0');
        await d.execute('ALTER TABLE order_lines ADD COLUMN fam INTEGER DEFAULT 0');
      }
    }, onCreate: (d, v) async {
      await d.execute('''CREATE TABLE refs(cip TEXT PRIMARY KEY, name TEXT, depot TEXT, max_qty INTEGER,
          pos INTEGER, hidden INTEGER DEFAULT 0, qty INTEGER, validated INTEGER DEFAULT 0, famille INTEGER DEFAULT 0, famille_set INTEGER DEFAULT 0, zone TEXT DEFAULT '')''');
      await d.execute('CREATE TABLE zones(r INTEGER, c INTEGER, name TEXT, ord INTEGER, PRIMARY KEY(r, c))');
      await d.execute('CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT, created_at TEXT)');
      await d.execute('''CREATE TABLE order_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, order_id INTEGER,
          cip TEXT, name TEXT, depot TEXT, qty INTEGER, pos INTEGER, prepared INTEGER DEFAULT 0, fam INTEGER DEFAULT 0)''');
      await d.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
    });
  }

  // ------------------------------------------------------------------ méta
  Future<String?> meta(String k) async {
    final r = await (await db).query('meta', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> setMeta(String k, String v) async {
    await (await db).insert('meta', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> get reassortActive async => (await meta('active')) == '1';

  // ------------------------------------------------------------------ références
  /// Importe les références d'un fichier. [zone] : zone choisie pour tout le fichier (import zone par zone) ;
  /// un fichier multi-zone porte sa zone sur chaque ligne. Les nouvelles références arrivent en haut de leur zone,
  /// dans l'ordre du fichier. Une référence déjà connue sans zone reçoit la zone ; sinon ses réglages ne changent pas
  /// (sauf si le fichier donne explicitement une zone différente).
  Future<({int added, int assigned})> importRefs(List<ImportedRef> list, {String zone = ''}) async {
    final d = await db;
    var added = 0, assigned = 0;
    await d.transaction((t) async {
      final fresh = <String, List<ImportedRef>>{};
      for (final r in list) {
        final z = r.zone ?? zone;
        final ex = await t.query('refs', where: 'cip = ?', whereArgs: [r.cip]);
        if (ex.isNotEmpty) {
          final old = (ex.first['zone'] as String?) ?? '';
          if (z.isNotEmpty && (old.isEmpty || (r.zone != null && r.zone != old))) {
            await t.update('refs', {'zone': z}, where: 'cip = ?', whereArgs: [r.cip]);
            assigned++;
          }
          // la famille du fichier ne remplace pas un réglage fait à la main
          if (r.famille != null) {
            await t.update('refs', {'famille': r.famille! ? 1 : 0}, where: 'cip = ? AND famille_set = 0', whereArgs: [r.cip]);
          }
          continue;
        }
        fresh.putIfAbsent(z, () => []).add(r);
      }
      for (final e in fresh.entries) {
        final mn = Sqflite.firstIntValue(await t.rawQuery('SELECT MIN(pos) FROM refs WHERE zone = ?', [e.key])) ?? 0;
        var pos = mn - e.value.length;
        for (final r in e.value) {
          await t.insert('refs', {'cip': r.cip, 'name': r.name, 'depot': r.depot, 'pos': pos++, 'hidden': 0, 'validated': 0, 'zone': e.key, 'famille': r.famille == true ? 1 : 0});
          added++;
        }
      }
    });
    return (added: added, assigned: assigned);
  }

  // ------------------------------------------------------------------ plan des tiroirs
  Future<List<Zone>> zones() async => [
        for (final m in await (await db).query('zones', orderBy: 'ord, r, c')) Zone(m['name'] as String, m['ord'] as int, m['r'] as int, m['c'] as int)
      ];

  Future<({int rows, int cols})> planSize() async => (
        rows: int.tryParse(await meta('planRows') ?? '') ?? 2,
        cols: int.tryParse(await meta('planCols') ?? '') ?? 6,
      );

  /// Enregistre le plan. Une case rebaptisée entraîne le changement de zone de ses références.
  Future<void> savePlan(int rows, int cols, List<Zone> cells) async {
    final d = await db;
    final old = {for (final z in await zones()) '${z.r}:${z.c}': z.name};
    final sorted = [...cells]..sort((a, b) => a.ord != b.ord ? a.ord.compareTo(b.ord) : a.r != b.r ? a.r.compareTo(b.r) : a.c.compareTo(b.c));
    await d.transaction((t) async {
      for (final z in sorted) {
        final o = old['${z.r}:${z.c}'];
        if (o != null && o != z.name) await t.update('refs', {'zone': z.name}, where: 'zone = ?', whereArgs: [o]);
      }
      await t.delete('zones');
      var n = 1;
      for (final z in sorted) {
        await t.insert('zones', {'r': z.r, 'c': z.c, 'name': z.name, 'ord': n++});
      }
    });
    await setMeta('planRows', '$rows');
    await setMeta('planCols', '$cols');
  }

  /// Ordre d'une zone dans le plan ; zone inconnue ou vide : à la fin.
  static int zoneOrd(Map<String, int> ords, String z) => ords[z] ?? 1 << 20;

  List<Map<String, Object?>> _sorted(List<Map<String, Object?>> rows, Map<String, int> ords) {
    final l = [...rows];
    l.sort((a, b) {
      final za = zoneOrd(ords, (a['zone'] as String?) ?? ''), zb = zoneOrd(ords, (b['zone'] as String?) ?? '');
      if (za != zb) return za.compareTo(zb);
      final pa = (a['pos'] as int?) ?? 0, pb = (b['pos'] as int?) ?? 0;
      return pa != pb ? pa.compareTo(pb) : (a['cip'] as String).compareTo(b['cip'] as String);
    });
    return l;
  }

  Future<Map<String, int>> _ords() async => {for (final z in await zones()) z.name: z.ord};

  /// Place la référence à l'index [k] de [zone] (la zone '' = références sans zone connue).
  Future<void> placeInZone(String cip, String zone, int k) async {
    final d = await db;
    final names = {for (final z in await zones()) z.name};
    final key = names.contains(zone) ? zone : '';
    final all = await visibleRefs();
    final group = [for (final r in all) if (r.cip != cip && (names.contains(r.zone) ? r.zone : '') == key) r];
    final ref = all.firstWhere((r) => r.cip == cip);
    final ordered = [...group]..insert(k.clamp(0, group.length), ref);
    await d.transaction((t) async {
      var pos = 0;
      for (final r in ordered) {
        await t.update('refs', r.cip == cip ? {'pos': pos++, 'zone': key} : {'pos': pos++}, where: 'cip = ?', whereArgs: [r.cip]);
      }
    });
  }

  Future<void> setZoneTop(String cip, String zone) async {
    final mn = Sqflite.firstIntValue(await (await db).rawQuery('SELECT MIN(pos) FROM refs WHERE zone = ?', [zone])) ?? 0;
    await updateRef(cip, {'zone': zone, 'pos': mn - 1});
  }

  Future<void> toBottomOfZone(String cip) async {
    final d = await db;
    final r = await d.query('refs', where: 'cip = ?', whereArgs: [cip]);
    if (r.isEmpty) return;
    final z = (r.first['zone'] as String?) ?? '';
    final mx = Sqflite.firstIntValue(await d.rawQuery('SELECT MAX(pos) FROM refs WHERE zone = ?', [z])) ?? 0;
    await updateRef(cip, {'pos': mx + 1});
  }

  /// CIP -> maximum, pour l'export (références dont le maximum est renseigné).
  Future<Map<String, int>> allMax() async {
    final rows = await (await db).query('refs', where: 'max_qty IS NOT NULL', orderBy: 'pos');
    return {for (final m in rows) m['cip'] as String: m['max_qty'] as int};
  }

  Future<List<RefExport>> allRefsForExport() async {
    final rows = _sorted(await (await db).query('refs'), await _ords());
    return [
      for (final m in rows)
        RefExport(m['cip'] as String, m['name'] as String, m['max_qty'] as int?, m['depot'] as String, (m['zone'] as String?) ?? '', ((m['famille'] as int?) ?? 0) == 1)
    ];
  }

  Future<int> applyRefsImport(Map<String, RefImport> data) async {
    final d = await db;
    var n = 0;
    for (final e in data.entries) {
      final v = <String, Object?>{};
      if (e.value.max != null) { v['max_qty'] = e.value.max; v['qty'] = null; }
      if (e.value.depot != null) v['depot'] = e.value.depot;
      if (e.value.zone != null) v['zone'] = e.value.zone;
      if (e.value.famille != null) { v['famille'] = e.value.famille! ? 1 : 0; v['famille_set'] = 1; }
      if (v.isEmpty) continue;
      n += await d.update('refs', v, where: 'cip = ?', whereArgs: [e.key]);
    }
    return n;
  }

  /// État des lignes déjà commandées depuis le début du réassort en cours : CIP -> préparée ?
  Future<Map<String, bool>> orderStatuses() async {
    final start = await meta('reassort_start') ?? '';
    final rows = await (await db).rawQuery(
        'SELECT l.cip AS cip, l.prepared AS prepared FROM order_lines l JOIN orders o ON o.id = l.order_id WHERE o.created_at >= ? ORDER BY l.id',
        [start]);
    final out = <String, bool>{};
    for (final r in rows) {
      out[r['cip'] as String] = ((r['prepared'] as int?) ?? 0) == 1;
    }
    return out;
  }

  Future<int> countRefs() async => Sqflite.firstIntValue(await (await db).rawQuery('SELECT COUNT(*) FROM refs')) ?? 0;

  /// Références visibles dans l'ordre du plan : zone par zone, puis position dans la zone.
  Future<List<Ref>> visibleRefs() async =>
      [for (final m in _sorted(await (await db).query('refs', where: 'hidden = 0'), await _ords())) Ref.fromMap(m)];

  Future<List<Ref>> hiddenRefs() async =>
      [for (final m in await (await db).query('refs', where: 'hidden = 1', orderBy: 'pos')) Ref.fromMap(m)];

  Future<void> updateRef(String cip, Map<String, Object?> values) async {
    await (await db).update('refs', values, where: 'cip = ?', whereArgs: [cip]);
  }

  // ------------------------------------------------------------------ réassort
  Future<void> startReassort() async {
    await (await db).update('refs', {'qty': null, 'validated': 0});
    await setMeta('active', '1');
    await setMeta('reassort_start', DateTime.now().toIso8601String());
  }

  /// Crée la commande avec les lignes validées ; les lignes non validées restent dans le réassort en cours.
  Future<int?> commander() async {
    final d = await db;
    final valid = [for (final r in await visibleRefs()) if (r.validated) r];
    if (valid.isEmpty) return null;
    late int id;
    await d.transaction((t) async {
      id = await t.insert('orders', {'created_at': DateTime.now().toIso8601String()});
      var pos = 0;
      for (final r in valid) {
        await t.insert('order_lines', {
          'order_id': id,
          'cip': r.cip,
          'name': r.name,
          'depot': r.depot,
          'qty': r.shownQty,
          'pos': pos++,
          'prepared': 0,
          'fam': r.famille ? 1 : 0,
        });
        await t.update('refs', {'qty': null, 'validated': 0}, where: 'cip = ?', whereArgs: [r.cip]);
      }
    });
    await setMeta('active', '1');
    return id;
  }

  // ------------------------------------------------------------------ commandes
  Future<({int id, DateTime at})?> lastOrder() async {
    final r = await (await db).query('orders', orderBy: 'id DESC', limit: 1);
    if (r.isEmpty) return null;
    return (id: r.first['id'] as int, at: DateTime.tryParse(r.first['created_at'] as String) ?? DateTime.now());
  }

  Future<List<OrderLine>> orderLines(int orderId) async => [
        for (final m in await (await db).query('order_lines', where: 'order_id = ?', whereArgs: [orderId], orderBy: 'pos'))
          OrderLine.fromMap(m)
      ];

  Future<void> setPrepared(int lineId, bool v) async {
    await (await db).update('order_lines', {'prepared': v ? 1 : 0}, where: 'id = ?', whereArgs: [lineId]);
  }
}
