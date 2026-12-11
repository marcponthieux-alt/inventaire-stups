import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../db.dart';
import '../models.dart';
import '../sync.dart';
import '../ui.dart';
import 'collaborator_dialog.dart';
import 'pickers.dart';
import 'start_screens.dart';
import 'theo_screen.dart';

/// Listes de contrôle : faibles rotations (non inventoriées depuis X jours) ou écarts en cours.
class ControlScreen extends StatefulWidget {
  final String kind; // SessionType.rotation ou SessionType.ecart
  final Proposal? proposal;
  const ControlScreen({super.key, required this.kind, this.proposal});

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> with StocksFetcher {
  List<ControlEntry> _entries = [];
  final Set<String> _selected = {};
  int _days = Prefs.rotationDays;
  bool _lgo = Prefs.rotationLgo;
  bool _loading = true;
  String _syncMsg = '';

  bool get _isRot => widget.kind == SessionType.rotation;

  @override
  void initState() {
    super.initState();
    _load();
    if (!initFromStore() && !kOptique) fetchStocks('INVENTAIRE');
    if (widget.proposal == null && !kOptique) {
      SyncService.run().then((r) {
        if (!mounted) return;
        setState(() => _syncMsg = r.ok ? 'Données à jour avec le PC' : 'Hors connexion : données du ${_lastSync()}');
        _load();
      });
    }
  }

  String _lastSync() {
    final s = Prefs.lastSync;
    return s.isEmpty ? 'téléphone' : fmtDateTime(s);
  }

  Future<void> _load() async {
    final db = LocalDb.instance;
    List<ControlEntry> list;
    if (widget.proposal != null) {
      list = [];
      for (final cip in widget.proposal!.cips) {
        final r = await db.refByCip(cip);
        if (r != null) list.add(ControlEntry(ref: r));
      }
    } else {
      list = _isRot ? await db.rotations(_days, lgo: _lgo) : await db.openEcarts();
    }
    final extra = _entries.where((e) => !list.any((x) => x.ref.cip == e.ref.cip) && _selected.contains(e.ref.cip));
    if (!mounted) return;
    setState(() {
      final firstLoad = _loading;
      _entries = [...list, ...extra];
      if (firstLoad) _selected.addAll(list.map((e) => e.ref.cip));
      _selected.removeWhere((c) => !_entries.any((e) => e.ref.cip == c));
      _loading = false;
    });
  }

  /// Liste proposée par le PC (QR) : elle remplace la liste calculée par le téléphone.
  @override
  void onSnapshot(StockSnapshot s) {
    final list = s.list;
    if (list == null) return;
    () async {
      final entries = <ControlEntry>[];
      for (final cip in list) {
        final r = await LocalDb.instance.refByCip(cip);
        if (r != null) entries.add(ControlEntry(ref: r));
      }
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _selected
          ..clear()
          ..addAll(entries.map((e) => e.ref.cip));
        _syncMsg = 'Liste reçue du PC : ${entries.length} référence(s)';
      });
    }();
  }

  Future<void> _changeDays(int d) async {
    _days = d < 1 ? 1 : d;
    await Prefs.setRotationDays(_days);
    _selected.clear();
    _loading = true;
    await _load();
  }

  Future<void> _addRef() async {
    final r = await pickRef(context);
    if (r == null) return;
    setState(() {
      if (!_entries.any((e) => e.ref.cip == r.cip)) _entries.add(ControlEntry(ref: r));
      _selected.add(r.cip);
    });
  }

  Future<void> _next() async {
    final items = _entries
        .where((e) => _selected.contains(e.ref.cip))
        .map((e) => SessionItem(cip: e.ref.cip, name: e.ref.name, unitsPerBox: e.ref.unitsPerBox))
        .toList();
    if (items.isEmpty) return toast(context, 'Sélectionnez au moins une référence');
    // stocks théoriques repris des stocks récupérés (PDF du LGO / photo) ; saisie manuelle seulement pour les manquants
    final stocks = snapshot?.stocks ?? {};
    for (final it in items) {
      it.theo = stocks[it.cip];
    }
    final missing = items.where((i) => i.theo == null).toList();
    if (missing.isNotEmpty) {
      final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TheoScreen(items: missing)));
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
    await launchSession(context, type: widget.kind, items: items, snapshot: snapshot, proposalId: widget.proposal?.id);
  }


  /// Déclare des écarts « corrigés dans LGPI » : sélection, confirmation, puis proposition WhatsApp.
  Future<void> _fixEcarts() async {
    final ecarts = _entries.where((e) => e.ecart != null).toList();
    if (ecarts.isEmpty) return toast(context, 'Aucun écart en cours');
    final picked = <String>{};
    final sel = await showDialog<List<ControlEntry>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Écarts corrigés dans LGPI'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              const Text('Cochez les écarts que vous avez corrigés dans LGPI.', style: TextStyle(color: C.muted, fontSize: 13)),
              for (final e in ecarts)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: picked.contains(e.ref.cip),
                  title: Text(e.ref.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text('Écart du ${fmtDate(e.ecart!.countedAt)} · ${(e.ecart!.diff ?? 0) > 0 ? '+' : ''}${e.ecart!.diff ?? 0}'),
                  onChanged: (v) => set(() => v == true ? picked.add(e.ref.cip) : picked.remove(e.ref.cip)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, [for (final e in ecarts) if (picked.contains(e.ref.cip)) e]),
              child: Text('Continuer (${picked.length})'),
            ),
          ],
        ),
      ),
    );
    if (sel == null || sel.isEmpty || !mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer'),
        content: Text('Confirmez-vous que ${sel.length} écart(s) ont été corrigés dans LGPI ?\nIls disparaîtront de la liste.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui, corrigés')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (!await askCollaborator(context, title: 'Qui a corrigé ces écarts ?') || !mounted) return;
    final who = Prefs.collaborator;
    await LocalDb.instance.markEcartsFixed([for (final e in sel) e.ref.cip], who);
    _selected.removeAll(sel.map((e) => e.ref.cip));
    await _load();
    if (!mounted) return;
    final lines = [
      '✅ ${sel.length} écart(s) corrigé(s) dans LGPI #ECART_CORRIGE',
      '${fmtDate(nowIso())} · $who',
      '',
      for (final e in sel) '✅ ${e.ref.name} (écart du ${fmtDate(e.ecart!.countedAt)})',
    ];
    final text = lines.join('\n');
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Écarts corrigés'),
        content: SingleChildScrollView(child: Text('Envoyer le message sur WhatsApp ?\n\n$text', style: const TextStyle(fontSize: 13))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.send), label: const Text('WhatsApp')),
        ],
      ),
    );
    if (send != true) return;
    try {
      if (await launchUrl(Uri.parse('whatsapp://send?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await Share.share(text);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.proposal != null
        ? 'Liste proposée par le PC'
        : _isRot
            ? 'Faibles rotations'
            : 'Écarts en cours';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              StocksCard(
                snapshot: snapshot,
                loading: loadingStocks,
                error: stocksError,
                fetchLabel: 'Récupérer les stocks du LGO',
                maxMinutes: 30,
                onFetch: () => fetchStocks('INVENTAIRE', accept: {'INVENTAIRE', 'LISTE'}),
                onPhoto: photoStocks,
              ),
              const SizedBox(height: 12),
              if (_isRot && widget.proposal == null) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('AliceInventaireStup')),
                    ButtonSegment(value: true, label: Text('LGO')),
                  ],
                  selected: {_lgo},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) async {
                    _lgo = v.first;
                    await Prefs.setRotationLgo(_lgo);
                    _selected.clear();
                    _loading = true;
                    await _load();
                  },
                ),
                const SizedBox(height: 8),
                CardBox(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(_lgo ? 'Pas de MAJ LGO\ndepuis' : 'Non inventoriées\ndepuis',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    IconButton.outlined(onPressed: () => _changeDays(_days - 5), icon: const Icon(Icons.remove)),
                    SizedBox(
                      width: 64,
                      child: Column(children: [
                        Text('$_days', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                        const Text('jours', style: TextStyle(fontSize: 12, color: C.muted)),
                      ]),
                    ),
                    IconButton.outlined(onPressed: () => _changeDays(_days + 5), icon: const Icon(Icons.add)),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              if (!_isRot && widget.proposal == null)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('Une référence reste ici tant qu\'un nouvel inventaire CONFORME n\'a pas été fait.',
                      style: TextStyle(color: C.muted)),
                ),
              if (_syncMsg.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_syncMsg, style: const TextStyle(fontSize: 12, color: C.muted)),
                ),
              Text(
                _loading ? 'Chargement…' : '${_selected.length} / ${_entries.length} référence(s) sélectionnée(s)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (!_loading && _entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _isRot ? 'Toutes les références ont été inventoriées récemment.' : 'Aucun écart en cours. Tout est conforme.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: C.muted),
                  ),
                ),
              for (final e in _entries) _row(e),
              const SizedBox(height: 6),
              OutlinedButton.icon(onPressed: _addRef, icon: const Icon(Icons.add), label: const Text('Ajouter une référence')),
              if (!_isRot && widget.proposal == null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _fixEcarts,
                  icon: const Icon(Icons.task_alt),
                  label: const Text('Écarts corrigés dans LGPI'),
                ),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: FilledButton(
              onPressed: _selected.isEmpty ? null : _next,
              child: Text(snapshot != null
                  ? 'Démarrer l\'inventaire (${_selected.length})'
                  : 'Saisir les stocks théoriques (${_selected.length})'),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _row(ControlEntry e) {
    final sel = _selected.contains(e.ref.cip);
    String sub;
    Widget chip;
    final ec = e.ecart;
    if (ec != null) {
      final d = ec.diff ?? 0;
      sub = 'Écart du ${fmtDate(ec.countedAt)} · ${ec.collaborator}\nthéo ${ec.theo} / compté ${ec.total}'
          '${ec.comment.isNotEmpty ? ' · « ${ec.comment} »' : ''}';
      chip = Chip2('${d > 0 ? '+' : ''}$d', C.koBg, C.ko);
    } else if (e.lastDate != null) {
      sub = _lgo
          ? 'MAJ LGO : ${fmtDate(e.lastDate!)}${e.aliceDate != null ? ' · inv. Alice : ${fmtDate(e.aliceDate!)}' : ''}'
          : 'Dernier : ${fmtDate(e.lastDate!)} · ${e.lastWho ?? ''}';
      chip = Chip2('${e.ageDays} j', C.warnBg, C.warn);
    } else if (widget.proposal != null) {
      sub = 'CIP ${e.ref.cip}';
      chip = const SizedBox.shrink();
    } else {
      sub = _lgo ? 'Jamais mise à jour dans le LGO' : 'Jamais inventoriée';
      chip = const Chip2('jamais', C.warnBg, C.warn);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
        onTap: () => setState(() => sel ? _selected.remove(e.ref.cip) : _selected.add(e.ref.cip)),
        child: Row(children: [
          Checkbox(
            value: sel,
            onChanged: (v) => setState(() => v == true ? _selected.add(e.ref.cip) : _selected.remove(e.ref.cip)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.ref.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(fontSize: 12, color: C.muted)),
            ]),
          ),
          chip,
        ]),
      ),
    );
  }
}
