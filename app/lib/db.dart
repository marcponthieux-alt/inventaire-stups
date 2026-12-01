import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Base locale du téléphone (fonctionne sans réseau).
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Future<Database> get db async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'inventaire.db');
    return openDatabase(path, version: 3, onUpgrade: (d, oldV, newV) async {
      if (oldV < 2) {
        await d.execute('ALTER TABLE sessions ADD COLUMN topo TEXT');
        await d.execute('ALTER TABLE sessions ADD COLUMN finished_at TEXT');
        await d.execute('ALTER TABLE sessions ADD COLUMN synced INTEGER DEFAULT 0');
      }
      if (oldV < 3) {
        await d.execute('ALTER TABLE refs ADD COLUMN lgo_date TEXT');
      }
    }, onCreate: (d, v) async {
      await d.execute('''CREATE TABLE refs(cip TEXT PRIMARY KEY, name TEXT, form TEXT,
          units_per_box INTEGER, active INTEGER, dirty INTEGER DEFAULT 0, lgo_date TEXT)''');
      await d.execute('''CREATE TABLE counts(id TEXT PRIMARY KEY, session_id TEXT, session_type TEXT,
          counted_at TEXT, collaborator TEXT, cip TEXT, name TEXT, units_per_box INTEGER, theo INTEGER,
          boxes INTEGER, units INTEGER, total INTEGER, result TEXT, lot TEXT, exp TEXT, serial TEXT,
          comment TEXT, off_list INTEGER, device TEXT, synced INTEGER DEFAULT 0)''');
      await d.execute('CREATE INDEX counts_cip ON counts(cip, counted_at)');
      await d.execute('CREATE TABLE collaborators(name TEXT PRIMARY KEY)');
      await d.execute('''CREATE TABLE sessions(id TEXT PRIMARY KEY, type TEXT, started_at TEXT,
          collaborator TEXT, items TEXT, finished INTEGER DEFAULT 0, proposal_id TEXT,
          topo TEXT, finished_at TEXT, synced INTEGER DEFAULT 0)''');
      await d.execute('''CREATE TABLE proposals(id TEXT PRIMARY KEY, kind TEXT, cips TEXT,
          created_at TEXT, used INTEGER DEFAULT 0, reported INTEGER DEFAULT 0)''');
      for (final r in _seed) {
        await d.insert('refs', {...r.toMap(), 'dirty': 0});
      }
    });
  }

  static const _seed = [
    Ref(cip: '3400930233337', name: 'ACTISKENAN 2,5MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400922301938', name: 'FENTANYL 12MCG/H MYLAN D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400922302300', name: 'FENTANYL 25MCG/H MYLAN D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400949481507', name: 'MEDIKINET 20mg Gél LM Plq/28', form: 'Gélule LM', unitsPerBox: 28),
    Ref(cip: '3400949478545', name: 'MEDIKINET 5mg Gél LM Plq/28', form: 'Gélule LM', unitsPerBox: 28),
    Ref(cip: '3400930227886', name: 'METHYLPHENIDATE LP 10MG ARW GEL 28', form: 'Gélule LP', unitsPerBox: 28),
    Ref(cip: '3400930227893', name: 'METHYLPHENIDATE LP 20MG ARW GEL 28', form: 'Gélule LP', unitsPerBox: 28),
    Ref(cip: '3400928001306', name: 'METHYLPHENIDATE VTS LP 18mg CPR FL 28', form: 'Comprimé LP', unitsPerBox: 28),
    Ref(cip: '3400934387258', name: 'ORAMORPH SOL BUV 10MG/5ML BOITE DE 10', form: 'Unidose', unitsPerBox: 10),
    Ref(cip: '3400936587281', name: 'ORAMORPH SOL BUV 20MG/ML 1', form: 'Flacon', unitsPerBox: 1),
    Ref(cip: '3400930068519', name: 'OXYCODONE ARRW 5mg Gél Plq/14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400927889370', name: 'OXYCODONE LP 10MG VIATRIS CPR 28', form: 'Comprimé LP', unitsPerBox: 28),
    Ref(cip: '3400927889080', name: 'OXYCODONE VIATRIS LP 5MG 28 CP', form: 'Comprimé LP', unitsPerBox: 28),
  ];

  // ------------------------------------------------------------ références

  Future<List<Ref>> refs({bool includeInactive = false}) async {
    final d = await db;
    final rows = await d.query('refs',
        where: includeInactive ? null : 'active = 1', orderBy: 'name COLLATE NOCASE');
    return rows.map(Ref.fromMap).toList();
  }

  Future<Ref?> refByCip(String cip) async {
    final d = await db;
    final rows = await d.query('refs', where: 'cip = ?', whereArgs: [cip]);
    return rows.isEmpty ? null : Ref.fromMap(rows.first);
  }

  Future<void> addLocalRef(Ref r) async {
    final d = await db;
    await d.insert('refs', {...r.toMap(), 'dirty': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Ref>> dirtyRefs() async {
    final d = await db;
    final rows = await d.query('refs', where: 'dirty = 1');
    return rows.map(Ref.fromMap).toList();
  }

  // ------------------------------------------------------------ comptages

  Future<void> saveCount(CountRecord c) async {
    final d = await db;
    await d.insert('counts', {...c.toMap(), 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<CountRecord>> countsForSession(String sessionId) async {
    final d = await db;
    final rows = await d.query('counts', where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'counted_at');
    return rows.map(CountRecord.fromMap).toList();
  }

  Future<List<CountRecord>> unsyncedCounts() async {
    final d = await db;
    final rows = await d.query('counts', where: 'synced = 0');
    return rows.map(CountRecord.fromMap).toList();
  }

  Future<int> unsyncedCount() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS n FROM counts WHERE synced = 0');
    return (r.first['n'] as num).toInt();
  }

  Future<List<CountRecord>> history({String query = '', String? result, String? day, int limit = 500}) async {
    final d = await db;
    final where = <String>[];
    final args = <Object>[];
    if (query.trim().isNotEmpty) {
      where.add('(name LIKE ? OR cip LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    if (result != null) {
      where.add('result = ?');
      args.add(result);
    }
    if (day != null) {
      where.add('substr(counted_at, 1, 10) = ?');
      args.add(day);
    }
    final rows = await d.query('counts',
        where: where.isEmpty ? null : where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'counted_at DESC',
        limit: limit);
    return rows.map(CountRecord.fromMap).toList();
  }

  Future<Map<String, List<CountRecord>>> _countsByCip() async {
    final d = await db;
    final rows = await d.query('counts', orderBy: 'counted_at');
    final by = <String, List<CountRecord>>{};
    for (final r in rows) {
      final c = CountRecord.fromMap(r);
      by.putIfAbsent(c.cip, () => []).add(c);
    }
    return by;
  }

  /// Écart en cours : dernier ECART non suivi d'un inventaire CONFORME.
  Future<List<ControlEntry>> openEcarts() async {
    final by = await _countsByCip();
    final refs = {for (final r in await this.refs(includeInactive: true)) r.cip: r};
    final out = <ControlEntry>[];
    by.forEach((cip, list) {
      CountRecord? open;
      for (final c in list) {
        if (c.result == Result.ecart) open = c;
        if (c.result == Result.conforme) open = null;
      }
      if (open != null) {
        final ref = refs[cip] ?? Ref(cip: cip, name: open.name, unitsPerBox: open.unitsPerBox);
        out.add(ControlEntry(ref: ref, lastDate: open.countedAt, lastWho: open.collaborator, ecart: open));
      }
    });
    out.sort((a, b) => (b.lastDate ?? '').compareTo(a.lastDate ?? ''));
    return out;
  }

  /// Références non inventoriées depuis [days] jours (ou jamais).
  /// [lgo] = true : selon la date de mise à jour du LGO ; sinon selon AliceInventaireStup.
  Future<List<ControlEntry>> rotations(int days, {bool lgo = false}) async {
    final by = await _countsByCip();
    final now = DateTime.now();
    final out = <ControlEntry>[];
    for (final r in await refs()) {
      final list = by[r.cip];
      final last = (list == null || list.isEmpty) ? null : list.last;
      final refDate = lgo ? r.lgoDate : last?.countedAt;
      if (refDate == null || refDate.isEmpty) {
        out.add(ControlEntry(ref: r, aliceDate: last?.countedAt));
        continue;
      }
      final dt = DateTime.tryParse(refDate) ?? now;
      final age = now.difference(dt).inDays;
      if (age >= days) {
        out.add(ControlEntry(
            ref: r,
            lastDate: refDate,
            lastWho: lgo ? null : last?.collaborator,
            ageDays: age,
            aliceDate: last?.countedAt));
      }
    }
    out.sort((a, b) => (b.ageDays ?? 1 << 30).compareTo(a.ageDays ?? 1 << 30));
    return out;
  }

  // ------------------------------------------------------------ collaborateurs

  Future<List<String>> collaborators() async {
    final d = await db;
    final rows = await d.query('collaborators', orderBy: 'name COLLATE NOCASE');
    return rows.map((r) => r['name'] as String).toList();
  }

  Future<void> addCollaborator(String name) async {
    final d = await db;
    await d.insert('collaborators', {'name': name.trim()}, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  // ------------------------------------------------------------ sessions

  Future<void> saveSession(String id, String type, String collaborator, List<SessionItem> items,
      {String? proposalId, String? startedAt}) async {
    final d = await db;
    final existing = await d.query('sessions', where: 'id = ?', whereArgs: [id]);
    final data = {
      'id': id,
      'type': type,
      'collaborator': collaborator,
      'items': jsonEncode(items.map((e) => e.toMap()).toList()),
      'proposal_id': proposalId,
    };
    if (existing.isEmpty) {
      await d.insert('sessions', {...data, 'started_at': startedAt ?? nowIso(), 'finished': 0});
    } else {
      await d.update('sessions', data, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> finishSession(String id) async {
    final d = await db;
    await d.update('sessions', {'finished': 1, 'finished_at': nowIso()}, where: 'id = ?', whereArgs: [id]);
  }

  /// Enregistre le topo de fin d'inventaire (envoyé au PC à la synchronisation).
  Future<void> saveTopo(String id, String topo) async {
    final d = await db;
    await d.update('sessions', {'topo': topo, 'synced': 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> unsyncedSessions() async {
    final d = await db;
    final rows = await d.query('sessions', where: 'finished = 1 AND topo IS NOT NULL AND synced = 0');
    return rows
        .map((r) => {
              'id': r['id'],
              'type': r['type'],
              'collaborator': r['collaborator'],
              'started_at': r['started_at'],
              'finished_at': r['finished_at'],
              'topo': r['topo'],
            })
        .toList();
  }

  Future<void> markSessionsSynced(List<String> ids) async {
    final d = await db;
    for (final id in ids) {
      await d.update('sessions', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
    }
  }

  /// Dernier comptage enregistré (tous téléphones confondus après synchro).
  Future<CountRecord?> lastCount() async {
    final d = await db;
    final rows = await d.query('counts', orderBy: 'counted_at DESC', limit: 1);
    return rows.isEmpty ? null : CountRecord.fromMap(rows.first);
  }

  Future<void> deleteSession(String id) async {
    final d = await db;
    await d.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<String, dynamic>?> openSession() async {
    final d = await db;
    final rows = await d.query('sessions', where: 'finished = 0', orderBy: 'started_at DESC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static List<SessionItem> decodeItems(String json) =>
      (jsonDecode(json) as List).map((e) => SessionItem.fromMap(Map<String, dynamic>.from(e))).toList();

  // ------------------------------------------------------------ propositions du PC

  Future<List<Proposal>> pendingProposals() async {
    final d = await db;
    final rows = await d.query('proposals', where: 'used = 0', orderBy: 'created_at DESC');
    return rows
        .map((r) => Proposal(
              id: r['id'] as String,
              kind: r['kind'] as String,
              cips: (jsonDecode(r['cips'] as String) as List).cast<String>(),
              createdAt: r['created_at'] as String,
            ))
        .toList();
  }

  Future<void> markProposalUsed(String id) async {
    final d = await db;
    await d.update('proposals', {'used': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<String>> usedUnreportedProposals() async {
    final d = await db;
    final rows = await d.query('proposals', where: 'used = 1 AND reported = 0');
    return rows.map((r) => r['id'] as String).toList();
  }

  // ------------------------------------------------------------ synchronisation

  Future<void> applyServerState(Map<String, dynamic> s, List<String> sentCountIds, List<String> reportedProposals) async {
    final d = await db;
    await d.transaction((t) async {
      final refs = (s['references'] as List).cast<Map>();
      if (refs.isNotEmpty) {
        await t.delete('refs', where: 'dirty = 0');
        for (final r in refs) {
          await t.insert('refs', {...Ref.fromMap(Map<String, dynamic>.from(r)).toMap(), 'dirty': 0},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final c in (s['counts'] as List).cast<Map>()) {
        final rec = CountRecord.fromMap(Map<String, dynamic>.from(c));
        await t.insert('counts', {...rec.toMap(), 'synced': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final id in sentCountIds) {
        await t.update('counts', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
      }
      for (final n in (s['collaborators'] as List).cast<String>()) {
        await t.insert('collaborators', {'name': n}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final id in reportedProposals) {
        await t.update('proposals', {'reported': 1}, where: 'id = ?', whereArgs: [id]);
      }
      for (final pr in (s['proposals'] as List).cast<Map>()) {
        await t.insert(
            'proposals',
            {
              'id': pr['id'],
              'kind': pr['kind'],
              'cips': jsonEncode(pr['cips']),
              'created_at': pr['created_at'],
              'used': 0,
              'reported': 0,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }
}
