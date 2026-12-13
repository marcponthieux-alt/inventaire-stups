import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';

/// Déplacement d'une référence : la ligne lumineuse reste fixe en haut de l'écran, entre des lignes sombres ;
/// c'est le reste de la liste qui défile autour d'elle à chaque appui.
class MoveScreen extends StatefulWidget {
  final Ref ref;
  const MoveScreen({super.key, required this.ref});

  @override
  State<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends State<MoveScreen> {
  List<Ref> _others = [];
  int _p = 0; // nombre de lignes sombres situées au-dessus de la ligne lumineuse
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await Db.instance.visibleRefs();
    final i = all.indexWhere((r) => r.cip == widget.ref.cip);
    final others = [...all]..removeWhere((r) => r.cip == widget.ref.cip);
    if (mounted) setState(() { _others = others; _p = i < 0 ? 0 : i; _ready = true; });
  }

  void _to(int p) => setState(() => _p = p.clamp(0, _others.length));

  Future<void> _done() async {
    await Db.instance.moveTo(widget.ref.cip, _p);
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
    final above = [for (var i = _p - 1; i >= 0; i--) _others[i]]; // la plus proche en premier (liste inversée)
    final below = _others.sublist(_p);
    return Scaffold(
      backgroundColor: const Color(0xFF263238),
      appBar: AppBar(title: const Text('Déplacer la référence', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(
                flex: 2,
                child: ListView(reverse: true, physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), children: [for (final x in above) _dark(x)]),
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
                  Text('n° ${_p + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
              Expanded(
                flex: 3,
                child: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(12, 0, 12, 0), children: [for (final x in below) _dark(x)]),
              ),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: SafeArea(
                  top: false,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Expanded(child: OutlinedButton.icon(onPressed: _p == 0 ? null : () => _to(0), icon: const Icon(Icons.vertical_align_top), label: const Text('Tout en haut'))),
                      const SizedBox(width: 10),
                      Expanded(child: FilledButton.icon(onPressed: _p == 0 ? null : () => _to(_p - 1), icon: const Icon(Icons.arrow_upward), label: const Text('Monter'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: OutlinedButton.icon(onPressed: _p == _others.length ? null : () => _to(_others.length), icon: const Icon(Icons.vertical_align_bottom), label: const Text('Tout en bas'))),
                      const SizedBox(width: 10),
                      Expanded(child: FilledButton.icon(onPressed: _p == _others.length ? null : () => _to(_p + 1), icon: const Icon(Icons.arrow_downward), label: const Text('Descendre'))),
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
