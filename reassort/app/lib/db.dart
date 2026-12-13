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
    return openDatabase(path, version: 3, onUpgrade: (d, o, n) async {
      if (o < 3) await d.execute('ALTER TABLE refs ADD COLUMN famille_set INTEGER DEFAULT 0');
      if (o < 2) {
        await d.execute('ALTER TABLE refs ADD COLUMN famille INTEGER DEFAULT 0');
        await d.execute('ALTER TABLE order_lines ADD COLUMN fam INTEGER DEFAULT 0');
      }
    }, onCreate: (d, v) async {
      await d.execute('''CREATE TABLE refs(cip TEXT PRIMARY KEY, name TEXT, depot TEXT, max_qty INTEGER,
          pos INTEGER, hidden INTEGER DEFAULT 0, qty INTEGER, validated INTEGER DEFAULT 0, famille INTEGER DEFAULT 0, famille_set INTEGER DEFAULT 0)''');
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
  /// Ajoute les nouvelles références à la suite (ordre d'apparition des fichiers). Les réglages
  /// des références déjà connues (max, dépôt, masquée, position) ne sont pas modifiés.
  Future<int> importRefs(List<ImportedRef> list) async {
    final d = await db;
    final mx = Sqflite.firstIntValue(await d.rawQuery('SELECT MAX(pos) FROM refs'));
    var pos = (mx ?? -1) + 1;
    var added = 0;
    await d.transaction((t) async {
      for (final r in list) {
        final ex = await t.query('refs', where: 'cip = ?', whereArgs: [r.cip]);
        if (ex.isNotEmpty) {
          // la famille du fichier ne remplace pas un réglage fait à la main
          await t.update('refs', {'famille': r.famille ? 1 : 0}, where: 'cip = ? AND famille_set = 0', whereArgs: [r.cip]);
          continue;
        }
        await t.insert('refs', {'cip': r.cip, 'name': r.name, 'depot': r.depot, 'pos': pos++, 'hidden': 0, 'validated': 0, 'famille': r.famille ? 1 : 0});
        added++;
      }
    });
    return added;
  }

  /// CIP -> maximum, pour l'export (références dont le maximum est renseigné).
  Future<Map<String, int>> allMax() async {
    final rows = await (await db).query('refs', where: 'max_qty IS NOT NULL', orderBy: 'pos');
    return {for (final m in rows) m['cip'] as String: m['max_qty'] as int};
  }

  Future<List<RefExport>> allRefsForExport() async {
    final rows = await (await db).query('refs', orderBy: 'pos');
    return [
      for (final m in rows)
        RefExport(m['cip'] as String, m['name'] as String, m['max_qty'] as int?, m['depot'] as String, ((m['famille'] as int?) ?? 0) == 1)
    ];
  }

  Future<int> applyRefsImport(Map<String, RefImport> data) async {
    final d = await db;
    var n = 0;
    for (final e in data.entries) {
      final v = <String, Object?>{};
      if (e.value.max != null) { v['max_qty'] = e.value.max; v['qty'] = null; }
      if (e.value.depot != null) v['depot'] = e.value.depot;
      if (e.value.famille != null) { v['famille'] = e.value.famille! ? 1 : 0; v['famille_set'] = 1; }
      if (v.isEmpty) continue;
      n += await d.update('refs', v, where: 'cip = ?', whereArgs: [e.key]);
    }
    return n;
  }

  /// Place la référence à l'index [to] de la liste visible.
  Future<void> moveTo(String cip, int to) async {
    final list = await visibleRefs();
    final i = list.indexWhere((r) => r.cip == cip);
    if (i < 0) return;
    final r = list.removeAt(i);
    list.insert(to.clamp(0, list.length), r);
    final d = await db;
    final hidden = await hiddenRefs();
    await d.transaction((t) async {
      var pos = 0;
      for (final x in [...list, ...hidden]) {
        await t.update('refs', {'pos': pos++}, where: 'cip = ?', whereArgs: [x.cip]);
      }
    });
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

  Future<void> setFamille(String cip, bool v) async {
    await updateRef(cip, {'famille': v ? 1 : 0, 'famille_set': 1});
  }

  Future<int> countRefs() async => Sqflite.firstIntValue(await (await db).rawQuery('SELECT COUNT(*) FROM refs')) ?? 0;

  Future<List<Ref>> visibleRefs() async =>
      [for (final m in await (await db).query('refs', where: 'hidden = 0', orderBy: 'pos')) Ref.fromMap(m)];

  Future<List<Ref>> hiddenRefs() async =>
      [for (final m in await (await db).query('refs', where: 'hidden = 1', orderBy: 'pos')) Ref.fromMap(m)];

  Future<void> updateRef(String cip, Map<String, Object?> values) async {
    await (await db).update('refs', values, where: 'cip = ?', whereArgs: [cip]);
  }

  /// Déplace une référence visible : delta -1 (monter), +1 (descendre), ou vers le haut / le bas.
  Future<void> move(String cip, {int delta = 0, bool top = false, bool bottom = false}) async {
    final list = await visibleRefs();
    final i = list.indexWhere((r) => r.cip == cip);
    if (i < 0) return;
    final r = list.removeAt(i);
    var j = top ? 0 : bottom ? list.length : i + delta;
    if (j < 0) j = 0;
    if (j > list.length) j = list.length;
    list.insert(j, r);
    final d = await db;
    final hidden = await hiddenRefs();
    await d.transaction((t) async {
      var pos = 0;
      for (final x in list) {
        await t.update('refs', {'pos': pos++}, where: 'cip = ?', whereArgs: [x.cip]);
      }
      for (final x in hidden) {
        await t.update('refs', {'pos': pos++}, where: 'cip = ?', whereArgs: [x.cip]);
      }
    });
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
    final valid = [for (final m in await d.query('refs', where: 'hidden = 0 AND validated = 1', orderBy: 'pos')) Ref.fromMap(m)];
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
