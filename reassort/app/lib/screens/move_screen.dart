import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';
import '../zone_schema.dart';

/// Déplacement d'une référence : la ligne lumineuse reste fixe, entre des lignes sombres ;
/// c'est le reste de la liste qui défile autour d'elle à chaque appui.
/// « Colonne précédente / suivante » : la référence arrive en haut de la zone précédente / suivante du plan.
class MoveScreen extends StatefulWidget {
  final Ref ref;
  const MoveScreen({super.key, required this.ref});

  @override
  State<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends State<MoveScreen> {
  List<Zone> _plan = [];
  int _rows = 2, _cols = 6;
  List<String> _seq = []; // zones dans l'ordre du plan ; '' = sans zone (toujours à la fin)
  final Map<String, List<Ref>> _others = {}; // références des autres lignes, par zone
  String _zone = '';
  int _k = 0; // nombre de lignes de la zone situées au-dessus de la ligne lumineuse
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final plan = await Db.instance.zones();
    final sz = await Db.instance.planSize();
    final all = await Db.instance.visibleRefs();
    final names = {for (final z in plan) z.name};
    String key(String z) => names.contains(z) ? z : '';
    final seq = [for (final z in plan) z.name];
    final others = <String, List<Ref>>{};
    String zone = key(widget.ref.zone);
    int k = 0;
    for (final r in all) {
      if (r.cip == widget.ref.cip) {
        k = (others[zone] ?? const []).length;
        continue;
      }
      others.putIfAbsent(key(r.zone), () => []).add(r);
    }
    if (zone.isEmpty || others.containsKey('')) seq.add('');
    if (mounted) {
      setState(() {
        _plan = plan; _rows = sz.rows; _cols = sz.cols; _seq = seq;
        _others..clear()..addAll(others);
        _zone = zone; _k = k; _ready = true;
      });
    }
  }

  List<Ref> _in(String z) => _others[z] ?? const [];
  int get _zi => _seq.indexOf(_zone);

  /// Lignes sombres situées au-dessus, dans l'ordre de la liste (de haut en bas).
  List<Ref> get _above => [
        for (var i = 0; i < _zi; i++) ..._in(_seq[i]),
        ..._in(_zone).take(_k),
      ];

  List<Ref> get _below => [
        ..._in(_zone).skip(_k),
        for (var i = _zi + 1; i < _seq.length; i++) ..._in(_seq[i]),
      ];

  void _up() {
    if (_k > 0) return setState(() => _k--);
    if (_zi > 0) setState(() { _zone = _seq[_zi - 1]; _k = _in(_zone).length; });
  }

  void _down() {
    if (_k < _in(_zone).length) return setState(() => _k++);
    if (_zi < _seq.length - 1) setState(() { _zone = _seq[_zi + 1]; _k = 0; });
  }

  void _prevZone() { if (_zi > 0) setState(() { _zone = _seq[_zi - 1]; _k = 0; }); }
  void _nextZone() { if (_zi < _seq.length - 1) setState(() { _zone = _seq[_zi + 1]; _k = 0; }); }

  Future<void> _done() async {
    await Db.instance.placeInZone(widget.ref.cip, _zone, _k);
    if (mounted) Navigator.pop(context);
  }

  Widget _dark(Ref r) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFF37474F), borderRadius: BorderRadius.circular(10)),
        child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF90A4AE), fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final r = widget.ref;
    final above = _ready ? _above : <Ref>[];
    final below = _ready ? _below : <Ref>[];
    final atTop = _ready && _zi <= 0 && _k == 0;
    final atBottom = _ready && _zi >= _seq.length - 1 && _k >= _in(_zone).length;
    return Scaffold(
      backgroundColor: const Color(0xFF263238),
      appBar: AppBar(title: const Text('Déplacer la référence', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (_plan.isNotEmpty)
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: ZoneSchema(
                    zones: _plan,
                    rows: _rows,
                    cols: _cols,
                    lit: _zone,
                    onTap: (z) => setState(() { _zone = z; _k = 0; }),
                  ),
                ),
              Expanded(
                flex: 2,
                child: ListView(
                  reverse: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  children: [for (final x in above.reversed) _dark(x)],
                ),
              ),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: r.robot ? C.robotBg : C.pharmaBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber, width: 3),
                  boxShadow: const [BoxShadow(color: Colors.amber, blurRadius: 18, spreadRadius: 1)],
                ),
                child: Row(children: [
                  Expanded(child: Text(r.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
                  Text(_zone.isEmpty ? 'sans zone' : 'zone $_zone', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
              Expanded(
                flex: 3,
                child: ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                  children: [for (final x in below) _dark(x)],
                ),
              ),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: SafeArea(
                  top: false,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Expanded(child: OutlinedButton.icon(onPressed: _zi <= 0 ? null : _prevZone, icon: const Icon(Icons.keyboard_double_arrow_up), label: const Text('Colonne précédente'))),
                      const SizedBox(width: 10),
                      Expanded(child: FilledButton.icon(onPressed: atTop ? null : _up, icon: const Icon(Icons.arrow_upward), label: const Text('Monter'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: OutlinedButton.icon(onPressed: _zi >= _seq.length - 1 ? null : _nextZone, icon: const Icon(Icons.keyboard_double_arrow_down), label: const Text('Colonne suivante'))),
                      const SizedBox(width: 10),
                      Expanded(child: FilledButton.icon(onPressed: atBottom ? null : _down, icon: const Icon(Icons.arrow_downward), label: const Text('Descendre'))),
                    ]),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: C.ok, minimumSize: const Size.fromHeight(48)),
                      onPressed: _done,
                      child: const Text('Enregistrer cette position', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
