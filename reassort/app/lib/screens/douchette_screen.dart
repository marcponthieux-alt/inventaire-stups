import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter/material.dart';

import '../db.dart';
import '../douchette.dart';
import '../ui.dart';

/// Un code à la fois, à scanner avec la douchette du robot (Datalogic Magellan 1500i).
/// [retablir] = remet le délai d'usine (01 = 10 ms) ; sinon applique le délai choisi.
class DouchetteScreen extends StatefulWidget {
  final bool retablir;
  const DouchetteScreen({super.key, required this.retablir});

  @override
  State<DouchetteScreen> createState() => _DouchetteScreenState();
}

class _DouchetteScreenState extends State<DouchetteScreen> {
  static const _choix = ['03', '05', '10', '20'];
  String _delai = '03';
  int _i = 0;

  @override
  void initState() {
    super.initState();
    Db.instance.meta('delaiDouchette').then((v) {
      if (v != null && _choix.contains(v) && mounted) setState(() => _delai = v);
    });
  }

  List<Reglage> get _steps => sequenceDelai(widget.retablir ? '01' : _delai);

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final s = steps[_i];
    final last = _i == steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.retablir ? 'Rétablir la douchette' : 'Ralentir la douchette', style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!widget.retablir) ...[
          const Text('Pause entre chaque caractère envoyé au robot :', style: TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: [for (final c in _choix) ButtonSegment(value: c, label: Text('${int.parse(c) * 10} ms'))],
            selected: {_delai},
            showSelectedIcon: false,
            onSelectionChanged: (v) async {
              setState(() { _delai = v.first; _i = 0; });
              await Db.instance.setMeta('delaiDouchette', v.first);
            },
          ),
          const SizedBox(height: 4),
          const Text('Commencer par 30 ms. Si le robot perd encore des lignes, passer à 50 ms, puis 100 ms.', style: TextStyle(color: C.muted, fontSize: 12)),
        ] else
          const Text('Remet la pause d\'usine (10 ms) : la douchette lit de nouveau à pleine vitesse.', style: TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 14),
        Text('Étape ${_i + 1} / ${steps.length}', style: const TextStyle(color: C.pri, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(s.titre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text('Scanner ce code avec la douchette du robot, attendre le bip, puis toucher « Suivant ». Luminosité au maximum.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(12),
          child: Center(
            child: s.dataMatrix
                ? bw.BarcodeWidget(barcode: bw.Barcode.dataMatrix(), data: s.texte, width: 260, height: 260, drawText: false)
                : SizedBox(width: double.infinity, height: 150, child: CustomPaint(painter: _Bars(code128A(s.texte)))),
          ),
        ),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: _i == 0 ? null : () => setState(() => _i--),
              child: const Text('Précédent'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: () {
                if (last) {
                  Navigator.pop(context);
                  toast(context, widget.retablir ? 'Douchette rétablie (10 ms)' : 'Douchette ralentie : ${int.parse(_delai) * 10} ms');
                } else {
                  setState(() => _i++);
                }
              },
              child: Text(last ? 'Terminé' : 'Suivant'),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Bars extends CustomPainter {
  final List<bool> modules;
  _Bars(this.modules);

  @override
  void paint(Canvas canvas, Size size) {
    const quiet = 10;
    final w = size.width / (modules.length + 2 * quiet);
    final p = Paint()..color = Colors.black;
    var i = 0;
    while (i < modules.length) {
      if (!modules[i]) { i++; continue; }
      var j = i;
      while (j < modules.length && modules[j]) { j++; }
      canvas.drawRect(Rect.fromLTWH((quiet + i) * w, 0, (j - i) * w, size.height), p);
      i = j;
    }
  }

  @override
  bool shouldRepaint(covariant _Bars old) => old.modules != modules;
}
