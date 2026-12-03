import 'dart:async';

import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../db.dart';
import '../models.dart';
import '../optical.dart';
import '../sync.dart';
import '../ui.dart';

// ---------------------------------------------------------------- téléphone -> PC (DataMatrix, douchette)

/// Construit le message des inventaires terminés non encore transmis.
Future<(Map<String, dynamic>, List<String>, int)> buildInventoriesMessage() async {
  final db = LocalDb.instance;
  final sessions = await db.pendingOpticalSessions();
  final localRefs = await db.dirtyRefs();
  final local = {for (final r in localRefs) r.cip: r};
  String short(String cip) => cip.length == 13 && cip.startsWith('34009') ? cip.substring(5) : cip;
  final out = <Map<String, dynamic>>[];
  var lines = 0;
  for (final s in sessions) {
    final id = s['id'] as String;
    final counts = await db.countsForSession(id);
    if (counts.isEmpty) continue;
    final start = DateTime.tryParse((s['started_at'] ?? '') as String) ?? DateTime.now();
    final l = <List<Object?>>[];
    final newRefs = <List<Object?>>[];
    for (final c in counts) {
      final minutes = (DateTime.tryParse(c.countedAt) ?? start).difference(start).inMinutes;
      final line = <Object?>[short(c.cip), c.theo, c.total, minutes < 0 ? 0 : minutes];
      if (c.offList || c.comment.isNotEmpty) line.addAll([c.offList ? 1 : 0, c.comment]);
      l.add(line);
      final r = local[c.cip];
      if (r != null) newRefs.add([short(r.cip), r.name, r.unitsPerBox, r.form]);
    }
    lines += l.length;
    out.add({
      'i': id,
      'y': s['type'],
      'c': s['collaborator'],
      'a': s['started_at'],
      'f': s['finished_at'],
      'l': l,
      'r': newRefs,
    });
  }
  return ({'v': 1, 'd': Prefs.device, 's': out}, [for (final s in out) s['i'] as String], lines);
}

class OpticalSendScreen extends StatefulWidget {
  const OpticalSendScreen({super.key});
  @override
  State<OpticalSendScreen> createState() => _OpticalSendScreenState();
}

class _OpticalSendScreenState extends State<OpticalSendScreen> {
  List<String> _frames = [];
  List<String> _sessionIds = [];
  int _lines = 0;
  int _idx = 0;
  bool _auto = true;
  bool _loading = true;
  Timer? _timer;
  final _pc = PageController();

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final (msg, ids, lines) = await buildInventoriesMessage();
    final frames = ids.isEmpty ? <String>[] : opticalEncode(msg, kindInventaires, chunk: 1000);
    if (!mounted) return;
    setState(() {
      _frames = frames;
      _sessionIds = ids;
      _lines = lines;
      _loading = false;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
      if (_auto && _frames.length > 1 && _pc.hasClients) {
        _pc.animateToPage((_idx + 1) % _frames.length, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _done() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Le PC a tout reçu ?'),
        content: const Text('Confirmez seulement si le PC affiche « Transfert terminé ». '
            'Les inventaires ne seront plus proposés au transfert.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui, le PC a tout reçu')),
        ],
      ),
    );
    if (ok != true) return;
    await LocalDb.instance.markSessionsTransferred(_sessionIds);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final n = _frames.length;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(backgroundColor: Colors.white, title: const Text('Transfert vers le PC')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : n == 0
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucun inventaire à transmettre.', style: TextStyle(fontSize: 16, color: C.muted)),
                    ),
                  )
                : Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        '${_sessionIds.length} inventaire(s) · $_lines ligne(s) · $n code(s)\n'
                        'Sur le PC : onglet « Échange optique », cliquez dans le champ, puis scannez avec la douchette. '
                        'Luminosité de l\'écran au maximum.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: C.muted, fontSize: 13),
                      ),
                    ),
                    Expanded(
                      child: PageView.builder(
                        controller: _pc,
                        itemCount: n,
                        onPageChanged: (i) => setState(() => _idx = i),
                        itemBuilder: (_, i) => Center(
                          child: Container(
                            color: Colors.white,
                            padding: const EdgeInsets.all(24),
                            child: bw.BarcodeWidget(
                              barcode: bw.Barcode.dataMatrix(),
                              data: _frames[i],
                              width: 300,
                              height: 300,
                              drawText: false,
                              errorBuilder: (_, e) => Text('Code impossible à afficher : $e'),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(n > 1 ? 'Code ${_idx + 1} / $n' : 'Code unique',
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                    if (n > 1)
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        IconButton(
                          iconSize: 32,
                          onPressed: () => _pc.animateToPage((_idx - 1 + n) % n,
                              duration: const Duration(milliseconds: 150), curve: Curves.easeOut),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        FilterChip(
                          label: Text(_auto ? 'Défilement auto' : 'Défilement manuel'),
                          selected: _auto,
                          onSelected: (v) => setState(() => _auto = v),
                        ),
                        IconButton(
                          iconSize: 32,
                          onPressed: () => _pc.animateToPage((_idx + 1) % n,
                              duration: const Duration(milliseconds: 150), curve: Curves.easeOut),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ]),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: C.ok),
                        onPressed: _done,
                        icon: const Icon(Icons.check),
                        label: const Text('Le PC a tout reçu'),
                      ),
                    ),
                  ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- PC -> téléphone (QR codes, caméra)

/// Lit les QR codes des stocks affichés par le PC. Retourne un [StockSnapshot] ou null.
class OpticalReceiveScreen extends StatefulWidget {
  final Set<String> accept; // RECEPTIONNES, INVENTAIRE, LISTE
  const OpticalReceiveScreen({super.key, required this.accept});
  @override
  State<OpticalReceiveScreen> createState() => _OpticalReceiveScreenState();
}

class _OpticalReceiveScreenState extends State<OpticalReceiveScreen> {
  final _ctrl = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  final _asm = OpticalAssembler(kindStocks);
  String? _hint;
  bool _done = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    if (_done) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      try {
        final msg = _asm.add(raw);
        if (msg == null) {
          setState(() => _hint = 'Code ${_asm.parts.length} / ${_asm.total} lu… gardez l\'écran du PC dans le cadre');
          continue;
        }
        _done = true;
        final m = Map<String, dynamic>.from(msg as Map);
        if (m['k'] == 'REFS') {
          if (!widget.accept.contains('REFS')) {
            _done = false;
            setState(() => _hint = 'Ce code met à jour les références : utilisez Réglages › « Mettre à jour les références (PC) ».');
            return;
          }
          String full(String c) => c.length == 8 ? '34009$c' : c;
          final refs = [
            for (final r in (m['refs'] as List))
              Ref(cip: full(r[0].toString()), name: r[1] as String, unitsPerBox: (r[2] as num).toInt(), active: (r[3] as num).toInt() == 1)
          ];
          final n = await LocalDb.instance.applyPcRefs(refs);
          if (mounted) Navigator.pop(context, n);
          return;
        }
        final snap = await _toSnapshot(m);
        if (!mounted) return;
        if (!widget.accept.contains(snap.type)) {
          _done = false;
          setState(() => _hint = 'Ce code (${_typeLabel(snap.type)}) n\'est pas prévu pour cet écran : '
              'sur le PC, choisissez ${widget.accept.map(_typeLabel).join(' ou ')}.');
          return;
        }
        Navigator.pop(context, snap);
        return;
      } on FormatException catch (e) {
        setState(() => _hint = e.message);
      }
    }
  }

  static String _typeLabel(String t) => switch (t) {
        'RECEPTIONNES' => '« Stupéfiants réceptionnés »',
        'INVENTAIRE' => '« Inventaire »',
        'LISTE' => 'une liste de contrôle',
        'REFS' => 'mise à jour des références',
        _ => t,
      };

  Future<StockSnapshot> _toSnapshot(Map<String, dynamic> m) async {
    final db = LocalDb.instance;
    String full(String c) => c.length == 8 ? '34009$c' : c;
    // dates de dernière mise à jour du LGO (pour les faibles rotations « selon le LGO »)
    final lgo = <String, String>{};
    (m['lgo'] as Map? ?? {}).forEach((k, v) {
      final d = v as String;
      if (d.length == 8) lgo[full(k as String)] = '${d.substring(0, 4)}-${d.substring(4, 6)}-${d.substring(6, 8)}T00:00:00';
    });
    await db.setLgoDates(lgo);
    final rows = <StockRow>[];
    for (final r in (m['r'] as List)) {
      final cip = full(r[0].toString());
      final ref = await db.refByCip(cip);
      rows.add(StockRow(
        cip: cip,
        name: ref?.name ?? 'Référence inconnue (CIP $cip)',
        unitsPerBox: ref?.unitsPerBox ?? 1,
        stock: (r[1] as num).toInt(),
        known: ref != null,
      ));
    }
    final n = DateTime.tryParse(m['n'] as String) ?? DateTime.now();
    final g = DateTime.tryParse((m['g'] ?? '') as String) ?? n;
    final type = m['k'] as String;
    final list = (m['list'] as List?)?.map((e) => full(e.toString())).toList();
    return StockSnapshot(
      type: type,
      source: switch (type) {
        'RECEPTIONNES' => 'QR du PC · « Stupéfiants réceptionnés »',
        'LISTE' => rows.isEmpty ? 'Liste du PC (${list?.length ?? 0} réf.)' : 'Liste du PC (${list?.length ?? 0} réf.) + PDF « Inventaire »',
        _ => 'QR du PC · « Inventaire »',
      },
      generatedAt: (m['g'] ?? m['n']) as String,
      fetchedAt: DateTime.now(),
      ageAtFetch: n.difference(g).inMinutes,
      rows: rows,
      list: list,
      listKind: m['lk'] as String?,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Lire les stocks du PC')),
      body: Stack(children: [
        MobileScanner(controller: _ctrl, onDetect: _onDetect),
        Center(
          child: Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(16)),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 30,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
            child: Text(
              _hint ??
                  (widget.accept.contains('REFS') ? 'Sur le PC : onglet « Échange optique » › lien « Mettre à jour les références du téléphone ». Visez l\'écran (les codes défilent seuls).' :
                  'Sur le PC : onglet « Échange optique » › ${widget.accept.where((t) => t != 'LISTE').map(_typeLabel).join(' ou ')}'
                      '${widget.accept.contains('LISTE') ? ', ou bouton « Envoyer cette liste au téléphone »' : ''}. '
                      'Visez le QR code affiché à l\'écran (plusieurs codes : ils défilent seuls).'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ]),
    );
  }
}
