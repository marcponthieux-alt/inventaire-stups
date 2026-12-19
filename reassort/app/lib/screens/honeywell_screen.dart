import 'package:flutter/material.dart';

import '../db.dart';
import '../douchette.dart';
import '../ui.dart';
import 'douchette_screen.dart';

/// Réglage des pauses de la douchette Honeywell 3320g (saisie dans LGPI). Un code à la fois.
class HoneywellScreen extends StatefulWidget {
  final bool retablir;
  const HoneywellScreen({super.key, required this.retablir});

  @override
  State<HoneywellScreen> createState() => _HoneywellScreenState();
}

class _HoneywellScreenState extends State<HoneywellScreen> {
  static const _entree = [500, 1000, 1500, 2000];
  static const _commande = [200, 500, 1000];
  int _e = 1000, _c = 500, _i = 0;

  @override
  void initState() {
    super.initState();
    Future.wait([Db.instance.meta('hwEntree'), Db.instance.meta('hwCommande')]).then((v) {
      if (!mounted) return;
      setState(() {
        _e = int.tryParse(v[0] ?? '') ?? _e;
        _c = int.tryParse(v[1] ?? '') ?? _c;
      });
    });
  }

  String _s(int ms) => '${(ms / 1000).toString().replaceAll('.', ',')} s';

  Widget _choice(String label, List<int> values, int sel, Future<void> Function(int) set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            segments: [for (final v in values) ButtonSegment(value: v, label: Text(_s(v)))],
            selected: {sel},
            showSelectedIcon: false,
            onSelectionChanged: (v) => set(v.first),
          ),
          const SizedBox(height: 12),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final steps = widget.retablir ? retablirHoneywell() : sequenceHoneywell(_e, _c);
    final s = steps[_i];
    final last = _i == steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.retablir ? 'Rétablir la Honeywell' : 'Ralentir la Honeywell', style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!widget.retablir) ...[
          _choice('Pause après Entrée (le temps que LGPI affiche la bulle après le CIP) :', _entree, _e, (v) async {
            setState(() { _e = v; _i = 0; });
            await Db.instance.setMeta('hwEntree', '$v');
          }),
          _choice('Pause après Entrée et Échap (le temps que la bulle se ferme avant la quantité) :', _commande, _c, (v) async {
            setState(() { _c = v; _i = 0; });
            await Db.instance.setMeta('hwCommande', '$v');
          }),
        ] else
          const Text('Remet le réglage de l\'inventaire stupéfiants : 0,3 s après Entrée, pas de pause après Échap.',
              style: TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 6),
        Text('Code ${_i + 1} / ${steps.length}', style: const TextStyle(color: C.pri, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(s.titre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text('Scanner ce code avec la douchette Honeywell, attendre le bip, puis toucher « Suivant ». Luminosité au maximum.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(12),
          child: SizedBox(width: double.infinity, height: 150, child: CustomPaint(painter: Bars(code128A(s.texte)))),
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
                  toast(context, widget.retablir ? 'Honeywell rétablie' : 'Honeywell ralentie : ${_s(_e)} après Entrée, ${_s(_c)} après Échap');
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
