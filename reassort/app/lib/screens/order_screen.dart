import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter/material.dart';

import '../codes.dart';
import '../db.dart';
import '../models.dart';
import '../qr_view.dart';
import '../ui.dart';
import 'douchette_screen.dart';
import 'honeywell_screen.dart';

class OrderScreen extends StatefulWidget {
  final int orderId;
  const OrderScreen({super.key, required this.orderId});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  List<OrderLine> _lines = [];
  int _per = kRefsPerCode; // références par code (1 = un code par ligne : pause naturelle entre deux lectures)
  bool _dm = true; // true : DataMatrix, false : QR code
  bool _lgpi = false; // format LGPI (Honeywell, avec Échap) ou Mekapharm (robot)
  int? _open; // ligne dépliée (1er clic) : le 2e clic la marque préparée

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Db.instance.orderLines(widget.orderId);
    final t = await Db.instance.meta('codeType');
    final per = int.tryParse(await Db.instance.meta('perCode') ?? '') ?? kRefsPerCode;
    final mode = await Db.instance.meta('codeMode');
    if (mounted) setState(() { _lines = l; _dm = t != 'QR'; _per = per; _lgpi = mode == 'LGPI'; });
  }

  Future<void> _setPer(int n) async {
    setState(() { _per = n; _open = null; });
    await Db.instance.setMeta('perCode', '$n');
  }

  Future<void> _setMode(bool lgpi) async {
    setState(() => _lgpi = lgpi);
    await Db.instance.setMeta('codeMode', lgpi ? 'LGPI' : 'MEKA');
  }

  Future<void> _setType(bool dm) async {
    setState(() => _dm = dm);
    await Db.instance.setMeta('codeType', dm ? 'DM' : 'QR');
  }

  Future<void> _prepared(OrderLine l, bool v) async {
    await Db.instance.setPrepared(l.id, v);
    _open = null;
    _load();
  }

  Widget _lineRow(OrderLine l) {
    final open = _open == l.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: l.prepared ? Colors.white : (l.depot == 'ROBOT' ? C.robotBg : C.pharmaBg),
        borderRadius: BorderRadius.circular(10),
        border: l.prepared ? Border.all(color: C.ok, width: 2) : null,
      ),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _open = open ? null : l.id),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Icon(l.prepared ? Icons.check_circle : Icons.radio_button_unchecked, color: l.prepared ? C.ok : C.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, decoration: l.prepared ? TextDecoration.lineThrough : null)),
                  Row(children: [if (l.famille) const GBadge(), Text(l.cip, style: const TextStyle(fontSize: 11, color: C.muted))]),
                ]),
              ),
              Text('× ${l.qty}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            ]),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: SizedBox(
              width: double.infinity,
              child: l.prepared
                  ? OutlinedButton(onPressed: () => _prepared(l, false), child: const Text('Annuler : pas préparée'))
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: C.ok, minimumSize: const Size.fromHeight(46)),
                      onPressed: () => _prepared(l, true),
                      icon: const Icon(Icons.check),
                      label: const Text('Ligne préparée'),
                    ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final robot = _lines.where((l) => l.depot == 'ROBOT').toList();
    final pharma = _lines.where((l) => l.depot != 'ROBOT').toList();
    final chunks = chunksOf(robot, _per);
    final done = _lines.where((l) => l.prepared).length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Commande · $done / ${_lines.length} préparées', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          bottom: TabBar(tabs: [Tab(text: 'ROBOT (${robot.length})'), Tab(text: 'PHARMA (${pharma.length})')]),
        ),
        body: TabBarView(children: [
          // ---- ROBOT : codes à scanner, 10 références maximum par code
          robot.isEmpty
              ? const Center(child: Text('Aucune ligne ROBOT', style: TextStyle(color: C.muted)))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('LGPI (Honeywell)')),
                      ButtonSegment(value: false, label: Text('Mekapharm')),
                    ],
                    selected: {_lgpi},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _setMode(s.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                      _lgpi
                          ? 'Codes à scanner dans LGPI : CIP, Entrée, Échap (pour « G » : Échap, Entrée, Échap), quantité, Entrée. Luminosité de l\'écran au maximum.'
                          : 'Codes à scanner avec la douchette du robot : CIP, Entrée, quantité, Entrée. Luminosité de l\'écran au maximum.',
                      style: const TextStyle(color: C.muted, fontSize: 12)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _lgpi ? const HoneywellScreen(retablir: false) : const DouchetteScreen(retablir: false))),
                        icon: const Icon(Icons.slow_motion_video),
                        label: const Text('1. Ralentir la douchette'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _lgpi ? const HoneywellScreen(retablir: true) : const DouchetteScreen(retablir: true))),
                        icon: const Icon(Icons.speed),
                        label: const Text('3. Rétablir'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('DataMatrix')),
                      ButtonSegment(value: false, label: Text('QR code')),
                    ],
                    selected: {_dm},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _setType(s.first),
                  ),
                  const SizedBox(height: 8),
                  const Text('Références par code (1 = un code par ligne, si le robot lit trop vite) :', style: TextStyle(color: C.muted, fontSize: 12)),
                  const SizedBox(height: 4),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 1, label: Text('1')),
                      ButtonSegment(value: 3, label: Text('3')),
                      ButtonSegment(value: 5, label: Text('5')),
                      ButtonSegment(value: 10, label: Text('10')),
                    ],
                    selected: {_per},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _setPer(s.first),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < chunks.length; i++) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFD6DEE7))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Code ${i + 1} / ${chunks.length} · ${chunks[i].length} référence(s)',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 8),
                        Center(
                          child: Container(
                            color: Colors.white,
                            padding: const EdgeInsets.all(10),
                            child: _dm
                                ? bw.BarcodeWidget(
                                    barcode: bw.Barcode.dataMatrix(),
                                    data: orderText([for (final l in chunks[i]) (l.cip, l.qty, l.famille)], lgpi: _lgpi),
                                    width: 300,
                                    height: 300,
                                    drawText: false,
                                  )
                                : QrWidget(text: orderText([for (final l in chunks[i]) (l.cip, l.qty, l.famille)], lgpi: _lgpi), size: 300),
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final l in chunks[i]) _lineRow(l),
                      ]),
                    ),
                    const SizedBox(height: 14),
                  ],
                ]),
          // ---- PHARMA : validation ligne par ligne
          pharma.isEmpty
              ? const Center(child: Text('Aucune ligne PHARMA', style: TextStyle(color: C.muted)))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
                  const Text('Toucher une ligne, puis « Ligne préparée ».', style: TextStyle(color: C.muted, fontSize: 12)),
                  const SizedBox(height: 10),
                  for (final l in pharma) _lineRow(l),
                ]),
        ]),
      ),
    );
  }
}
