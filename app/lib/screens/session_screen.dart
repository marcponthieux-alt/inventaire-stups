import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../codes.dart';
import '../config.dart';
import '../db.dart';
import '../models.dart';
import '../sync.dart';
import '../ui.dart';
import 'count_screen.dart';
import 'optical_screens.dart';
import 'pickers.dart';
import 'start_screens.dart';
import 'lgpi_screen.dart';
import '../lgpi.dart';

/// Durée maximale d'une séance d'inventaire.
const sessionMaxMinutes = 60;

/// Une séance d'inventaire (réception, faibles rotations ou contrôle des écarts).
class SessionScreen extends StatefulWidget {
  final String sessionId;
  final String type;
  final List<SessionItem> items;
  final String? proposalId;
  final String startedAt;
  final Map<String, int>? stocks; // stocks théoriques récupérés (PDF du LGO ou photo)
  final String? stocksLabel;

  const SessionScreen({
    super.key,
    required this.sessionId,
    required this.type,
    required this.items,
    required this.startedAt,
    this.proposalId,
    this.stocks,
    this.stocksLabel,
  });

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late List<SessionItem> _items;
  Map<String, CountRecord> _counts = {};
  late final DateTime _deadline;
  Timer? _timer;
  Duration _left = const Duration(minutes: sessionMaxMinutes);
  bool _closing = false;
  int _photos = 0;

  @override
  void initState() {
    super.initState();
    _items = widget.items;
    _deadline = (DateTime.tryParse(widget.startedAt) ?? DateTime.now()).add(const Duration(minutes: sessionMaxMinutes));
    _persist();
    _reload();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    final left = _deadline.difference(DateTime.now());
    if (left <= Duration.zero) {
      _timer?.cancel();
      _autoClose();
      return;
    }
    if (mounted) setState(() => _left = left);
  }

  /// Au bout de 60 minutes, l'inventaire est clos automatiquement.
  Future<void> _autoClose() async {
    if (_closing) return;
    _closing = true;
    await _reload();
    if (_counts.isEmpty) {
      await LocalDb.instance.deleteSession(widget.sessionId);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      toast(context, 'Inventaire clos automatiquement (60 min) : aucune référence comptée.');
      return;
    }
    await LocalDb.instance.finishSession(widget.sessionId);
    if (widget.proposalId != null) await LocalDb.instance.markProposalUsed(widget.proposalId!);
    if (!mounted) return;
    final missing = _items.where((i) => !_counts.containsKey(i.cip)).map((m) => m.name).toList();
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(
      builder: (_) => SummaryScreen(sessionId: widget.sessionId, type: widget.type, missing: missing, autoClosed: true),
    ));
  }

  String get _leftText {
    final m = _left.inMinutes;
    final sec = _left.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  Future<void> _persist() => LocalDb.instance
      .saveSession(widget.sessionId, widget.type, Prefs.collaborator, _items, proposalId: widget.proposalId);

  Future<void> _reload() async {
    final list = await LocalDb.instance.countsForSession(widget.sessionId);
    final photos = await LocalDb.instance.photoCount(widget.sessionId);
    if (mounted) {
      setState(() {
        _counts = {for (final c in list) c.cip: c};
        _photos = photos;
      });
    }
  }

  Future<void> _count(SessionItem item, {BoxCode? code}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CountScreen(
          sessionId: widget.sessionId,
          sessionType: widget.type,
          item: item,
          code: code,
          existing: _counts[item.cip],
          deadline: _deadline,
        ),
      ),
    );
    await _reload();
  }

  Future<void> _scan() async {
    final a = await acquireRef(context);
    if (a == null || !mounted) return;
    final found = _items.where((i) => i.cip == a.ref.cip);
    if (found.isNotEmpty) {
      await _count(found.first, code: a.code);
    } else {
      await _addOffList(a);
    }
  }

  Future<void> _addOffList([Acquired? a]) async {
    a ??= await acquireRef(context);
    if (a == null || !mounted) return;
    final existing = _items.where((i) => i.cip == a!.ref.cip);
    if (existing.isNotEmpty) return _count(existing.first, code: a.code);
    int? theo;
    final known = widget.stocks?[a.ref.cip];
    if (known != null) {
      theo = known; // stock repris du PDF du LGO / de la feuille
    } else if (widget.stocks != null) {
      final (ok, t) = await askTheo(context, '${a.ref.name}\n(absent des stocks récupérés)');
      if (!ok || !mounted) return;
      theo = t;
    } else {
      final (ok, t) = await askTheo(context, a.ref.name);
      if (!ok || !mounted) return;
      theo = t;
    }
    if (!mounted) return;
    final item = SessionItem(cip: a.ref.cip, name: a.ref.name, unitsPerBox: a.ref.unitsPerBox, theo: theo, offList: true);
    setState(() => _items = [..._items, item]);
    await _persist();
    await _count(item, code: a.code);
  }

  Future<void> _finish() async {
    final missing = _items.where((i) => !_counts.containsKey(i.cip)).toList();
    if (_counts.isEmpty) {
      final quit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Aucune référence inventoriée'),
          content: const Text('Abandonner cet inventaire ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Continuer')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Abandonner')),
          ],
        ),
      );
      if (quit == true) {
        await LocalDb.instance.deleteSession(widget.sessionId);
        if (mounted) Navigator.pop(context);
      }
      return;
    }
    if (missing.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${missing.length} référence(s) non inventoriée(s)'),
          content: Text(missing.map((m) => '• ${m.name}').join('\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Continuer l\'inventaire')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terminer quand même')),
          ],
        ),
      );
      if (go != true) return;
    }
    _timer?.cancel();
    _closing = true;
    await LocalDb.instance.finishSession(widget.sessionId);
    if (widget.proposalId != null) await LocalDb.instance.markProposalUsed(widget.proposalId!);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => SummaryScreen(sessionId: widget.sessionId, type: widget.type, missing: missing.map((m) => m.name).toList()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final done = _items.where((i) => _counts.containsKey(i.cip)).length;
    final todo = _items.where((i) => !_counts.containsKey(i.cip)).toList();
    final counted = _items.where((i) => _counts.containsKey(i.cip)).toList();
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(SessionType.label(widget.type), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text('${fmtDate(nowIso())} · ${Prefs.collaborator}', style: const TextStyle(fontSize: 13, color: C.muted)),
          ]),
          actions: [
            // 15 dernières minutes : le temps restant clignote (une seconde sur deux)
            Opacity(
              opacity: _left.inMinutes < 15 && _left.inSeconds.isOdd ? 0.25 : 1,
              child: Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _left.inMinutes < 5 ? C.koBg : C.naBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.timer_outlined, size: 18, color: _left.inMinutes < 5 ? C.ko : C.na),
                const SizedBox(width: 4),
                Text(_leftText,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: _left.inMinutes < 5 ? C.ko : C.na)),
              ]),
            )),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
                if (widget.stocksLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text('Stocks théoriques : ${widget.stocksLabel}',
                        style: const TextStyle(fontSize: 12, color: C.muted)),
                  ),
                if (widget.type == SessionType.reception)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CardBox(
                      color: _photos > 0 ? C.okBg : C.warnBg,
                      border: Colors.transparent,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      onTap: () async {
                        await takeDeliveryPhotos(context, sessionId: widget.sessionId);
                        await _reload();
                      },
                      child: Row(children: [
                        Icon(_photos > 0 ? Icons.check_circle : Icons.receipt_long, color: _photos > 0 ? C.ok : C.warn),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _photos == 0
                                ? 'Photographier le bon de livraison'
                                : (_photos == 1 ? '1 bon de livraison photographié' : '$_photos photos de bons de livraison') +
                                    ' · toucher pour en ajouter',
                            style: TextStyle(fontWeight: FontWeight.w700, color: _photos > 0 ? C.ok : C.warn),
                          ),
                        ),
                        Icon(Icons.photo_camera, color: _photos > 0 ? C.ok : C.warn),
                      ]),
                    ),
                  ),
                if (_items.isNotEmpty) ...[
                  Row(children: [
                    const Expanded(child: Text('Progression', style: TextStyle(fontWeight: FontWeight.w600))),
                    Text('$done / ${_items.length} inventoriées', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _items.isEmpty ? 0 : done / _items.length,
                      minHeight: 8,
                      backgroundColor: C.line,
                      color: C.pri,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                FilledButton.icon(
                  onPressed: _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scanner une boîte (DataMatrix)'),
                ),
                const SizedBox(height: 14),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Scannez chaque boîte à inventorier.\nLe stock théorique est repris des stocks récupérés (sinon saisie facultative).',
                        textAlign: TextAlign.center, style: TextStyle(color: C.muted)),
                  ),
                for (final it in [...todo, ...counted]) _row(it),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => _addOffList(), child: const Text('+ Hors liste'))),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: C.ink, minimumSize: const Size.fromHeight(50)),
                    onPressed: _finish,
                    child: const Text('Terminer'),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _row(SessionItem it) {
    final c = _counts[it.cip];
    final theoTxt = it.theo == null ? 'Théo : non renseigné' : 'Théo : ${it.theo} u = ${decomp(it.theo!, it.unitsPerBox)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onTap: () => _count(it),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(theoTxt, style: const TextStyle(fontSize: 12, color: C.muted)),
              if (c != null)
                Text('Compté : ${c.total} u (${decomp(c.total, it.unitsPerBox)})',
                    style: const TextStyle(fontSize: 12, color: C.ink, fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(width: 8),
          c == null ? const Chip2('À FAIRE', C.naBg, C.na) : Chip2.result(c.result),
        ]),
      ),
    );
  }
}

/// Fin d'inventaire : bilan, synchronisation et résumé WhatsApp.
class SummaryScreen extends StatefulWidget {
  final String sessionId;
  final String type;
  final List<String> missing;
  final bool autoClosed;
  const SummaryScreen({super.key, required this.sessionId, required this.type, this.missing = const [], this.autoClosed = false});

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  List<CountRecord> _counts = [];
  List<String> _photoPaths = [];
  SyncResult? _sync;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final v = await LocalDb.instance.countsForSession(widget.sessionId);
    final ph = await LocalDb.instance.photoPathsForSession(widget.sessionId);
    if (!mounted) return;
    setState(() {
      _counts = v;
      _photoPaths = ph;
    });
    await LocalDb.instance.saveTopo(widget.sessionId, _text());
    if (!kOptique) await _doSync();
  }

  Future<void> _doSync() async {
    setState(() => _syncing = true);
    final r = await SyncService.run();
    if (mounted) setState(() {
      _sync = r;
      _syncing = false;
    });
  }

  int _n(String r) => _counts.where((c) => c.result == r).length;

  String _text() {
    final b = StringBuffer();
    final when = _counts.isEmpty ? nowIso() : _counts.last.countedAt;
    b.writeln('${SessionType.hashtag(widget.type)} ${fmtDateTime(when)}');
    b.writeln('Par : ${Prefs.collaborator} · ${_counts.length} réf.');
    b.writeln('BILAN :');
    b.writeln('${_n(Result.ecart)} ❌ #ECART');
    b.writeln('${_n(Result.conforme)} ✅ #CONFORME');
    if (_n(Result.sansTheo) > 0) b.writeln('${_n(Result.sansTheo)} ⚪ #SANSTHEO');
    final attention = <String>[], conformes = <String>[];
    for (final c in _counts) {
      final String line;
      final List<String> grp;
      switch (c.result) {
        case Result.conforme:
          grp = conformes;
          line = '✅ ${c.name} : ${c.total} u (${decomp(c.total, c.unitsPerBox)})';
        case Result.ecart:
          grp = attention;
          final d = c.diff!;
          line = '❌ #ECART ${c.name} : ${c.total} u / théo ${c.theo} (${d > 0 ? '+' : ''}$d)';
        default:
          grp = attention;
          line = '⚪ #SANSTHEO ${c.name} : ${c.total} u (${decomp(c.total, c.unitsPerBox)})';
      }
      grp.add(line);
      if (c.comment.isNotEmpty) grp.add('     « ${c.comment} »');
    }
    // écarts d'abord ; 2 lignes vides avant les conformes
    b.writeln();
    b.write([attention, conformes].where((g) => g.isNotEmpty).map((g) => g.join('\n')).join('\n\n\n'));
    if (widget.missing.isNotEmpty) {
      b.writeln();
      b.writeln('⚠️ #NONINVENTORIE : ${widget.missing.join(', ')}');
    }
    return b.toString().trim();
  }

  List<XFile> get _photoFiles => [for (final p in _photoPaths) XFile(p, mimeType: 'image/jpeg')];

  /// WhatsApp tronque la légende d'une image au-delà d'environ 1 000 caractères.
  bool get _longText => _text().length > 950;

  /// Texte + photos du ou des bons de livraison, dans un seul message (choisir WhatsApp dans la liste).
  Future<void> _whatsappWithPhotos() async {
    await Share.shareXFiles(_photoFiles, text: _text());
  }

  Future<void> _photosOnly() async {
    await Share.shareXFiles(_photoFiles);
  }

  Future<void> _whatsapp() async {
    final t = _text();
    try {
      final ok = await launchUrl(Uri.parse('whatsapp://send?text=${Uri.encodeComponent(t)}'),
          mode: LaunchMode.externalApplication);
      if (ok) return;
    } catch (_) {}
    await Share.share(t);
  }

  @override
  Widget build(BuildContext context) {
    final text = _text();
    Widget tile(int n, String label, String r) {
      final (bg, fg) = resultColors(r);
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text('$n', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: fg)),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
          ]),
        ),
      );
    }

    final syncOk = _sync?.ok == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Inventaire terminé')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          if (widget.autoClosed)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.warnBg, borderRadius: BorderRadius.circular(10)),
              child: const Text('Inventaire clos automatiquement : durée maximale de 60 minutes atteinte.',
                  style: TextStyle(fontWeight: FontWeight.w700, color: C.warn)),
            ),
          Row(children: [
            tile(_n(Result.conforme), 'CONFORME', Result.conforme),
            const SizedBox(width: 8),
            tile(_n(Result.ecart), 'ECART', Result.ecart),
            const SizedBox(width: 8),
            tile(_n(Result.sansTheo), 'SANS THÉO', Result.sansTheo),
          ]),
          const SizedBox(height: 12),
          if (lgpiChunks(_counts).isNotEmpty) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LgpiCodesScreen(counts: _counts))),
              icon: const Icon(Icons.qr_code_2),
              label: Text('Codes pour LGPI (${_n(Result.conforme)} conformes)'),
            ),
            const SizedBox(height: 12),
          ],
          if (kOptique) ...[
            if (Prefs.pcTransfer)
            CardBox(
              color: C.priBg,
              border: C.pri,
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Enregistré sur le téléphone. Transmettez-le au PC par la douchette '
                    '(dans les 30 min pour pouvoir mettre à jour le LGO).',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OpticalSendScreen())),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Transférer au PC (douchette)'),
                ),
              ]),
            ),
          ] else
          CardBox(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              _syncing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(syncOk ? Icons.check_circle : Icons.cloud_off, color: syncOk ? C.ok : C.warn, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _syncing
                      ? 'Envoi au PC de la pharmacie…'
                      : syncOk
                          ? 'Enregistré et envoyé au PC de la pharmacie'
                          : 'Enregistré sur le téléphone. ${_sync?.message ?? ''}\nL\'envoi se fera à la prochaine connexion.',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (!_syncing && !syncOk) TextButton(onPressed: _doSync, child: const Text('Réessayer')),
            ]),
          ),
          const SizedBox(height: 14),
          const Text('Résumé WhatsApp', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          CardBox(child: SelectableText(text, style: const TextStyle(fontSize: 13, height: 1.45))),
          const SizedBox(height: 16),
          if (_photoPaths.isNotEmpty && !_longText) ...[
            FilledButton.icon(
              onPressed: _whatsappWithPhotos,
              icon: const Icon(Icons.send),
              label: Text(_photoPaths.length == 1
                  ? 'Envoyer sur WhatsApp (texte + 1 photo)'
                  : 'Envoyer sur WhatsApp (texte + ${_photoPaths.length} photos)'),
            ),
            const SizedBox(height: 4),
            const Text('Dans la liste qui s\'ouvre, choisissez WhatsApp puis la discussion.',
                style: TextStyle(fontSize: 12, color: C.muted)),
          ] else ...[
            FilledButton.icon(onPressed: _whatsapp, icon: const Icon(Icons.send), label: const Text('Envoyer sur WhatsApp')),
            if (_photoPaths.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _photosOnly,
                icon: const Icon(Icons.photo_library),
                label: Text(_photoPaths.length == 1 ? 'Joindre la photo du bon' : 'Joindre les ${_photoPaths.length} photos des bons'),
              ),
              const SizedBox(height: 4),
              const Text('Texte long : envoyez d\'abord le texte, puis les photos dans la même discussion.',
                  style: TextStyle(fontSize: 12, color: C.muted)),
            ],
          ],
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  toast(context, 'Texte copié');
                },
                child: const Text('Copier'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => Share.share(text), child: const Text('Partager…'))),
          ]),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour à l\'accueil')),
        ]),
      ),
    );
  }
}
