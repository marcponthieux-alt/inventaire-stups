import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../config.dart';
import '../db.dart';
import '../models.dart';
import '../stocks_store.dart';
import 'collaborator_dialog.dart';
import '../sync.dart';
import '../ui.dart';
import 'control_screen.dart';
import 'delivery_notes_screen.dart';
import 'history_screen.dart';
import 'optical_screens.dart';
import 'session_screen.dart';
import 'settings_screen.dart';
import 'start_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _pending = 0;
  int _opticalPending = 0;
  int _ecarts = 0;
  bool _syncing = false;
  String _syncMsg = '';
  bool _syncOk = false;
  Map<String, dynamic>? _open;
  List<Proposal> _proposals = [];
  Timer? _tick;
  bool _stocksLoading = false;
  String? _stocksError;

  @override
  void initState() {
    super.initState();
    _refresh();
    _sync();
    // l'ancienneté des stocks chargés s'affiche en direct
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Charge les stocks théoriques (PDF du LGO) : valables 30 min pour plusieurs inventaires à la suite.
  Future<void> _loadStocks() async {
    setState(() {
      _stocksLoading = true;
      _stocksError = null;
    });
    StockSnapshot? snap;
    String? err;
    if (kOptique) {
      snap = await Navigator.push<StockSnapshot>(
          context, MaterialPageRoute(builder: (_) => const OpticalReceiveScreen(accept: {'RECEPTIONNES', 'INVENTAIRE'})));
    } else {
      final r = await StocksService.fetch('INVENTAIRE');
      snap = r.$1;
      err = r.$2;
    }
    if (!mounted) return;
    setState(() {
      _stocksLoading = false;
      if (snap == null) {
        _stocksError = err;
      } else if (snap.hasStocks && snap.ageMinutes > StocksStore.maxMinutes) {
        _stocksError = 'Le PDF lu sur le PC date de ${snap.ageMinutes} min (maximum 30 min) : regénérez-le depuis le LGO.';
      } else {
        StocksStore.put(snap);
      }
    });
  }

  Widget _stocksCard() {
    final cur = StocksStore.current;
    final valid = StocksStore.valid;
    final expired = StocksStore.expired;
    final String text;
    if (valid) {
      text = 'Stocks théoriques chargés · PDF de il y a ${cur!.ageMinutes} min · ${cur.rows.length} produits\n'
          'Utilisables encore ${StocksStore.remaining} min, pour plusieurs inventaires';
    } else if (expired) {
      text = 'Stocks périmés (PDF de ${cur!.ageMinutes} min, maximum 30 min). Rechargez-les avant l\'inventaire.';
    } else {
      text = 'Aucun stock chargé. Chargez les stocks théoriques pour comparer chaque inventaire.';
    }
    return CardBox(
      color: valid ? C.okBg : (expired ? C.koBg : C.priBg),
      border: Colors.transparent,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(valid ? Icons.check_circle : (expired ? Icons.timer_off : Icons.inventory_2_outlined),
              color: valid ? C.ok : (expired ? C.ko : C.pri)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
        if (_stocksError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_stocksError!, style: const TextStyle(fontSize: 12, color: C.ko, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _stocksLoading ? null : _loadStocks,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(valid ? 'Recharger les stocks théoriques' : 'Charger les stocks théoriques avant inventaire'),
        ),
      ]),
    );
  }

  Future<void> _refresh() async {
    final db = LocalDb.instance;
    final pending = await db.unsyncedCount();
    final opticalPending = await db.pendingOpticalCount();
    final ecarts = (await db.openEcarts()).length;
    final open = await db.openSession();
    final props = await db.pendingProposals();
    if (mounted) {
      setState(() {
        _pending = pending;
        _opticalPending = opticalPending;
        _ecarts = ecarts;
        _open = open;
        _proposals = props;
      });
    }
  }

  Future<void> _sync() async {
    if (kOptique) return _refresh();
    if (Prefs.serverUrl.isEmpty) {
      setState(() => _syncMsg = 'PC non configuré : ouvrez les Réglages');
      return;
    }
    setState(() => _syncing = true);
    final r = await SyncService.run();
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _syncOk = r.ok;
      _syncMsg = r.ok ? 'Synchronisé avec le PC · ${fmtDateTime(nowIso()).substring(11)}' : r.message;
    });
    _refresh();
  }

  Future<bool> _ensureCollaborator() async {
    if (Prefs.collaborator.isNotEmpty) return true;
    return askCollaborator(context);
  }

  Future<void> _go(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _refresh();
  }

  Future<void> _resume() async {
    final o = _open!;
    Map<String, int>? stocks;
    String? label;
    final raw = o['stocks'] as String?;
    if (raw != null && raw.isNotEmpty) {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      stocks = (m['stocks'] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
      label = m['label'] as String?;
    }
    await _go(SessionScreen(
      sessionId: o['id'] as String,
      type: o['type'] as String,
      items: LocalDb.decodeItems(o['items'] as String),
      proposalId: o['proposal_id'] as String?,
      startedAt: o['started_at'] as String,
      stocks: stocks,
      stocksLabel: label,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          const Flexible(
            child: Text('Inventaire stupéfiants', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          ),
          if (kOptique) ...[
            const SizedBox(width: 8),
            const Chip2('OPTIQUE', C.naBg, C.na),
          ],
        ]),
        actions: [
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
              _refresh();
              setState(() => _syncMsg = Prefs.serverUrl.isEmpty ? _syncMsg : 'Réglages enregistrés');
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _sync,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          if (kOptique) ...[
            if (Prefs.pcTransfer)
            CardBox(
              color: _opticalPending > 0 ? C.warnBg : C.okBg,
              border: Colors.transparent,
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const OpticalSendScreen()));
                _refresh();
              },
              child: Row(children: [
                Icon(_opticalPending > 0 ? Icons.qr_code_2 : Icons.check_circle,
                    color: _opticalPending > 0 ? C.warn : C.ok),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _opticalPending > 0
                        ? '$_opticalPending inventaire(s) à transmettre au PC\nTouchez pour afficher les codes (douchette)'
                        : 'Tous les inventaires ont été transmis au PC',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _opticalPending > 0 ? C.warn : C.ok),
                  ),
                ),
                if (_opticalPending > 0) const Icon(Icons.chevron_right, color: C.warn),
              ]),
            ),
          ] else
          CardBox(
            color: _syncOk ? C.okBg : C.naBg,
            border: Colors.transparent,
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            onTap: _syncing ? null : _sync,
            child: Row(children: [
              _syncing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_syncOk ? Icons.check_circle : Icons.sync, size: 20, color: _syncOk ? C.ok : C.na),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${_syncing ? 'Synchronisation…' : _syncMsg}'
                  '${_pending > 0 ? '\n$_pending comptage(s) en attente d\'envoi' : ''}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _syncOk ? C.ok : C.na),
                ),
              ),
              const Icon(Icons.refresh, size: 20, color: C.muted),
              const SizedBox(width: 8),
            ]),
          ),
          const SizedBox(height: 12),
          _stocksCard(),
          if (_open != null) ...[
            const SizedBox(height: 12),
            CardBox(
              color: C.priBg,
              border: C.pri,
              onTap: _resume,
              child: Row(children: [
                const Icon(Icons.play_circle_fill, color: C.pri, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Reprendre : ${SessionType.label(_open!['type'] as String)}\ncommencé le ${fmtDateTime(_open!['started_at'] as String)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
          ],
          for (final p in _proposals) ...[
            const SizedBox(height: 12),
            CardBox(
              color: C.warnBg,
              border: C.warn,
              onTap: () => _go(ControlScreen(kind: p.kind, proposal: p)),
              child: Row(children: [
                const Icon(Icons.assignment_outlined, color: C.warn, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Liste proposée par le PC : ${SessionType.label(p.kind)} · ${p.cips.length} réf.',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 6),
            child: Text('PRODUITS RÉCEPTIONNÉS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: C.muted, letterSpacing: .5)),
          ),
          _module(Icons.local_shipping_outlined, C.priBg, C.pri, 'Inventaire à réception',
              'Liste et stocks du PDF « Stupéfiants réceptionnés »', () => _go(const ReceptionStartScreen())),
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 6),
            child: Text('AUTRES INVENTAIRES', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: C.muted, letterSpacing: .5)),
          ),
          _module(Icons.qr_code_scanner, C.okBg, C.ok, 'Inventaire libre', 'Scannez les boîtes de votre choix',
              () => _go(const LibreStartScreen())),
          _module(Icons.schedule, C.warnBg, C.warn, 'Faibles rotations', 'Références non inventoriées depuis X jours',
              () => _go(const ControlScreen(kind: SessionType.rotation))),
          _module(Icons.error_outline, C.koBg, C.ko, 'Écarts en cours',
              _ecarts == 0 ? 'Aucun écart en attente' : '$_ecarts référence(s) à recontrôler',
              () => _go(const ControlScreen(kind: SessionType.ecart)),
              badge: _ecarts),
          _module(Icons.search, C.naBg, C.na, 'Historique des contrôles', 'Recherche par dénomination',
              () => _go(const HistoryScreen())),
          _module(Icons.receipt_long, C.naBg, C.na, 'Bons de livraison', 'Consulter les photos, par date',
              () => _go(const DeliveryNotesScreen())),
          OutlinedButton.icon(
            onPressed: () async {
              if (!await _ensureCollaborator() || !mounted) return;
              if (await takeDeliveryPhotos(context) > 0) _sync();
            },
            icon: const Icon(Icons.receipt_long),
            label: const Text('Archiver un bon de livraison (sans inventaire)'),
          ),
          const SizedBox(height: 12),
          Text(kOptique ? 'Fonctionne sans aucun réseau · échanges par codes à l\'écran' : 'Fonctionne sans internet · envoi au PC par le Wi-Fi de l\'officine',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.muted)),
          const SizedBox(height: 10),
          const Center(child: BrandMark()),
        ]),
      ),
    );
  }

  Widget _module(IconData icon, Color bg, Color fg, String title, String sub, VoidCallback onTap, {int badge = 0}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: CardBox(
          padding: const EdgeInsets.all(18),
          onTap: onTap,
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: fg, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(sub, style: const TextStyle(fontSize: 14, color: C.muted)),
              ]),
            ),
            if (badge > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: C.ko, borderRadius: BorderRadius.circular(12)),
                child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              )
            else
              const Icon(Icons.chevron_right, color: C.muted),
          ]),
        ),
      );
}
