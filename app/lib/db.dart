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
    return openDatabase(path, version: 6, onUpgrade: (d, oldV, newV) async {
      if (oldV < 2) {
        await d.execute('ALTER TABLE sessions ADD COLUMN topo TEXT');
        await d.execute('ALTER TABLE sessions ADD COLUMN finished_at TEXT');
        await d.execute('ALTER TABLE sessions ADD COLUMN synced INTEGER DEFAULT 0');
      }
      if (oldV < 3) {
        await d.execute('ALTER TABLE refs ADD COLUMN lgo_date TEXT');
      }
      if (oldV < 4) {
        await d.execute('ALTER TABLE sessions ADD COLUMN stocks TEXT');
        await d.execute(_photosTable);
      }
      if (oldV < 5) {
        // lot, péremption et n° de série : ne sont plus conservés
        await d.execute("UPDATE counts SET lot = '', exp = '', serial = ''");
      }
      if (oldV < 6) await d.execute(_fixesTable);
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
          topo TEXT, finished_at TEXT, synced INTEGER DEFAULT 0, stocks TEXT)''');
      await d.execute(_photosTable);
      await d.execute(_fixesTable);
      await d.execute('''CREATE TABLE proposals(id TEXT PRIMARY KEY, kind TEXT, cips TEXT,
          created_at TEXT, used INTEGER DEFAULT 0, reported INTEGER DEFAULT 0)''');
      for (final r in _seed) {
        await d.insert('refs', {...r.toMap(), 'dirty': 0});
      }
    });
  }

  static const _fixesTable = 'CREATE TABLE ecart_fixes(cip TEXT PRIMARY KEY, fixed_at TEXT, collaborator TEXT)';

  static const _photosTable = '''CREATE TABLE photos(id TEXT PRIMARY KEY, session_id TEXT, taken_at TEXT,
      collaborator TEXT, path TEXT, synced INTEGER DEFAULT 0)''';

  // ------------------------------------------------------------ bons de livraison (photos)

  Future<void> savePhoto(String id, String? sessionId, String collaborator, String path) async {
    final d = await db;
    await d.insert('photos', {
      'id': id,
      'session_id': sessionId,
      'taken_at': nowIso(),
      'collaborator': collaborator,
      'path': path,
      'synced': 0,
    });
  }

  Future<List<Map<String, dynamic>>> unsyncedPhotos() async {
    final d = await db;
    return d.query('photos', where: 'synced = 0');
  }

  Future<void> markPhotoSynced(String id) async {
    final d = await db;
    await d.update('photos', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
  }

  /// Tous les bons de livraison archivés (du plus récent au plus ancien), éventuellement d'un seul jour.
  Future<List<Map<String, dynamic>>> allPhotos({String? day}) async {
    final d = await db;
    return d.query('photos',
        where: day == null ? null : 'taken_at LIKE ?',
        whereArgs: day == null ? null : ['$day%'],
        orderBy: 'taken_at DESC');
  }

  Future<List<String>> photoPathsForSession(String sessionId) async {
    final d = await db;
    final r = await d.query('photos', where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'taken_at');
    return [for (final x in r) x['path'] as String];
  }

  Future<int> photoCount(String sessionId) async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS n FROM photos WHERE session_id = ?', [sessionId]);
    return (r.first['n'] as num).toInt();
  }

  static const _seed = [
    Ref(cip: '3400939104355', name: 'ABSTRAL 100MCG CPR SUBLING 30 = FENTANYL GE BGR', form: 'Comprimé sublingual', unitsPerBox: 30),
    Ref(cip: '3400939104584', name: 'ABSTRAL 200MCG CPR SUBLING 30', form: 'Comprimé sublingual', unitsPerBox: 30),
    Ref(cip: '3400934951374', name: 'ACTISKENAN 5MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400934990007', name: 'ACTISKENAN 10MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400934991295', name: 'ACTISKENAN 20MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400934992308', name: 'ACTISKENAN 30MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400930233351', name: 'ACTISKENAN 10MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400930233313', name: 'ACTISKENAN 1MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400930233337', name: 'ACTISKENAN 2,5MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400930233368', name: 'ACTISKENAN 20MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400930233375', name: 'ACTISKENAN 30MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400930233344', name: 'ACTISKENAN 5MG CPR ORO 14X1', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400938873573', name: 'BUPRENORP BGR 8mg Cpr subl Plq/7 NPC VIATRIS', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400938200867', name: 'BUPRENORP MYLA 1MG CPR SUBL 7', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400937050432', name: 'BUPRENORPHINE 0,4MG VIATRIS CPR 7', form: 'Comprimé', unitsPerBox: 7),
    Ref(cip: '3400937464215', name: 'BUPRENORPHINE 2MG VIATRIS CPR SUBL 7', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400938201000', name: 'BUPRENORPHINE 4MG VIATRIS CPR SUBL 7', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400938201239', name: 'BUPRENORPHINE VIATRIS 6MG CPR SUBL 7', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400936155411', name: 'CONCERTA LP 18MG CPR 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400936155589', name: 'CONCERTA LP 36MG CPR 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400930220139', name: 'FENTANYL 100MCG BGR CP SUB 30X1 NPC VIATRIS', form: 'Comprimé sublingual', unitsPerBox: 30),
    Ref(cip: '3400922303420', name: 'FENTANYL 100MCG/H VIATRIS D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400922301938', name: 'FENTANYL 12MCG/H MYLAN D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400938149500', name: 'FENTANYL 12MCG/H SANDOZ D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400922302300', name: 'FENTANYL 25MCG/H MYLAN D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400922302768', name: 'FENTANYL 50MCG/H MYLAN D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400922303079', name: 'FENTANYL 75MCG/H VIATRIS D/TRANS 5', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400949914531', name: 'FENTANYL BGR 50µg/h DISP TRANS B/5 NPC VIATRIS', form: 'Dispositif transdermique', unitsPerBox: 5),
    Ref(cip: '3400949481385', name: 'MEDIKINET 10mg Gél LM Plq/28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949481507', name: 'MEDIKINET 20mg Gél LM Plq/28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949481736', name: 'MEDIKINET 30mg Gél LM Plq/28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949482108', name: 'MEDIKINET 40mg Gél LM Plq/28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949478545', name: 'MEDIKINET 5mg Gél LM Plq/28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400937914628', name: 'METHADONE CHLORHYD 1MG GELU 7', form: 'Gélule', unitsPerBox: 7),
    Ref(cip: '3400933894580', name: 'METHADONE CHLORHYD 5MG 3ML75', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400937914796', name: 'METHADONE CHLORHYD 5MG GELU 7', form: 'Gélule', unitsPerBox: 7),
    Ref(cip: '3400933894351', name: 'METHADONE CHLORHYD 10MG 7ML5', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400937914857', name: 'METHADONE CHLORHYD 10MG GELU 7', form: 'Gélule', unitsPerBox: 7),
    Ref(cip: '3400933894412', name: 'METHADONE CHLORHYD 20MG 15ML', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400937914918', name: 'METHADONE CHLORHYD 20MG GELU 7', form: 'Gélule', unitsPerBox: 7),
    Ref(cip: '3400934004155', name: 'METHADONE CHLORHYD 40MG 15ML', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400938050813', name: 'METHADONE CHLORHYD 40MG GELU 7', form: 'Gélule', unitsPerBox: 7),
    Ref(cip: '3400934004216', name: 'METHADONE CHLORHYD 60MG 15ML', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400928001535', name: 'METHYLPHEN MYL PH 36mg Cpr LP Fl/28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400930227886', name: 'METHYLPHENIDATE LP 10MG ARW GEL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400930227893', name: 'METHYLPHENIDATE LP 20MG ARW GEL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400930227909', name: 'METHYLPHENIDATE LP 30MG ARW GEL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400930227916', name: 'METHYLPHENIDATE LP 40MG ARW GEL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400928001825', name: 'METHYLPHENIDATE LP 54MG VTS CPR28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400928001306', name: 'METHYLPHENIDATE VTS LP 18mg CPR FL 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400934410932', name: 'MORPHINE 20MG/ML LAV AMP 1ML 10', form: 'Ampoule injectable', unitsPerBox: 10),
    Ref(cip: '3400936905771', name: 'MORPHINE 40MG/ML AGUET AMP 10ML 10', form: 'Ampoule injectable', unitsPerBox: 10),
    Ref(cip: '3400934291234', name: 'MORPHINE 50MG/5ML LAV AMP 5ML 10', form: 'Ampoule injectable', unitsPerBox: 10),
    Ref(cip: '3400936911635', name: 'MORPHINE CHL AGT 100mg/10ml S inj 10Amp NPD', form: 'Ampoule injectable', unitsPerBox: 10),
    Ref(cip: '3400936907553', name: 'MORPHINE COOPER 10MG/1ML BT10 AMPOULES', form: 'Ampoule injectable', unitsPerBox: 10),
    Ref(cip: '3400934387258', name: 'ORAMORPH SOL BUV 10MG/5ML BOITE DE 10', form: 'Solution buvable', unitsPerBox: 10),
    Ref(cip: '3400936587281', name: 'ORAMORPH SOL BUV 20MG/ML 1', form: 'Solution buvable', unitsPerBox: 1),
    Ref(cip: '3400930068571', name: 'OXYCODONE ARRW 10mg Gél Plq/14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400930068519', name: 'OXYCODONE ARRW 5mg Gél Plq/14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400927789045', name: 'OXYCODONE BGR LP 30mg Cpr pe Plq/28x1NPC', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400927889370', name: 'OXYCODONE LP 10MG VIATRIS CPR 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400930306932', name: 'OXYCODONE LP 15MG VIATRIS CPR 28X1', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400927889721', name: 'OXYCODONE LP 20MG VIATRIS CPR 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400930306949', name: 'OXYCODONE LP 30MG VIATRIS CPR 28X1', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400927890031', name: 'OXYCODONE LP 40mg MYLAN CP 28', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400927889080', name: 'OXYCODONE VIATRIS LP cinq MG 28 CP', form: 'Comprimé', unitsPerBox: 28),
    Ref(cip: '3400938042139', name: 'OXYNORMORO 5MG CPR ORODISP 14CP', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400938042597', name: 'OXYNORMORO 10MG CPR ORODISP 14 CP', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400938042887', name: 'OXYNORMORO 20MG CPR ORODISP 14', form: 'Comprimé orodispersible', unitsPerBox: 14),
    Ref(cip: '3400949726165', name: 'QUASYM LP 10MG GELU BT 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949726226', name: 'QUASYM LP 20MG GELU BT 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400949726745', name: 'QUASYM LP 30MG GELU BT 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400930299944', name: 'RITALIN 30MG GELULE 30 AET', form: 'Gélule', unitsPerBox: 30),
    Ref(cip: '3400933929404', name: 'RITALINE 10MG CPR SEC BT 30', form: 'Comprimé', unitsPerBox: 30),
    Ref(cip: '3400941686535', name: 'RITALINE LP 10MG GELU FL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400936534933', name: 'RITALINE LP 20MG GELU FL 28', form: 'Gélule', unitsPerBox: 28),
    Ref(cip: '3400933323523', name: 'SKENAN LP 10MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400933323691', name: 'SKENAN LP 30MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400933323752', name: 'SKENAN LP 60MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400933323813', name: 'SKENAN LP 100MG GELU BT 14', form: 'Gélule', unitsPerBox: 14),
    Ref(cip: '3400933951405', name: 'SUBUTEX 2MG CPR SUBLING BT 7', form: 'Comprimé sublingual', unitsPerBox: 7),
    Ref(cip: '3400933943998', name: 'SUBUTEX 8MG CPR SUBLING BT 7', form: 'Comprimé sublingual', unitsPerBox: 7),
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
    final fixes = {for (final f in await (await db).query('ecart_fixes')) f['cip'] as String: (f['fixed_at'] as String?) ?? ''};
    by.forEach((cip, list) {
      CountRecord? open;
      for (final c in list) {
        if (c.result == Result.ecart) open = c;
        if (c.result == Result.conforme) open = null;
      }
      final fx = fixes[cip];
      if (open != null && fx != null && fx.compareTo(open.countedAt) >= 0) open = null; // corrigé dans LGPI
      if (open != null) {
        final ref = refs[cip] ?? Ref(cip: cip, name: open.name, unitsPerBox: open.unitsPerBox);
        out.add(ControlEntry(ref: ref, lastDate: open.countedAt, lastWho: open.collaborator, ecart: open));
      }
    });
    out.sort((a, b) => (b.lastDate ?? '').compareTo(a.lastDate ?? ''));
    return out;
  }

  /// Écarts déclarés corrigés dans LGPI : ils quittent la liste « Écarts en cours ».
  Future<void> markEcartsFixed(List<String> cips, String who) async {
    final d = await db;
    final now = nowIso();
    for (final c in cips) {
      await d.insert('ecart_fixes', {'cip': c, 'fixed_at': now, 'collaborator': who}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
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
      {String? proposalId, String? startedAt, String? stocks}) async {
    final d = await db;
    final existing = await d.query('sessions', where: 'id = ?', whereArgs: [id]);
    final data = {
      'id': id,
      'type': type,
      'collaborator': collaborator,
      'items': jsonEncode(items.map((e) => e.toMap()).toList()),
      'proposal_id': proposalId,
      if (stocks != null) 'stocks': stocks,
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

  // ------------------------------------------------------------ transfert optique

  /// Inventaires terminés pas encore transmis au PC.
  Future<List<Map<String, dynamic>>> pendingOpticalSessions() async {
    final d = await db;
    return d.query('sessions', where: 'finished = 1 AND synced = 0', orderBy: 'started_at');
  }

  Future<int> pendingOpticalCount() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS n FROM sessions WHERE finished = 1 AND synced = 0');
    return (r.first['n'] as num).toInt();
  }

  Future<void> markSessionsTransferred(List<String> ids) async {
    final d = await db;
    await d.transaction((t) async {
      for (final id in ids) {
        await t.update('sessions', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
        await t.update('counts', {'synced': 1}, where: 'session_id = ?', whereArgs: [id]);
      }
      await t.update('refs', {'dirty': 0}, where: 'dirty = 1');
    });
  }

  /// Références reçues du PC (QR « mise à jour des références ») : ajoutées ou corrigées.
  Future<int> applyPcRefs(List<Ref> refs) async {
    final d = await db;
    await d.transaction((t) async {
      for (final r in refs) {
        final n = await t.update('refs', {'name': r.name, 'units_per_box': r.unitsPerBox, 'active': r.active ? 1 : 0, 'dirty': 0},
            where: 'cip = ?', whereArgs: [r.cip]);
        if (n == 0) await t.insert('refs', {...r.toMap(), 'dirty': 0});
      }
    });
    return refs.length;
  }

  /// Dates de mise à jour LGO reçues du PC (QR des stocks).
  Future<void> setLgoDates(Map<String, String> dates) async {
    final d = await db;
    for (final e in dates.entries) {
      await d.update('refs', {'lgo_date': e.value}, where: 'cip = ?', whereArgs: [e.key]);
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
