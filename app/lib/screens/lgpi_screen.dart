import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter/material.dart';

import '../db.dart';
import '../lgpi.dart';
import '../models.dart';
import '../ui.dart';

/// Codes à scanner avec la douchette dans la saisie libre de l'inventaire LGPI (références conformes).
class LgpiCodesScreen extends StatefulWidget {
  final List<CountRecord> counts;
  const LgpiCodesScreen({super.key, required this.counts});
  @override
  State<LgpiCodesScreen> createState() => _LgpiCodesScreenState();
}

class _LgpiCodesScreenState extends State<LgpiCodesScreen> {
  late final List<List<CountRecord>> _chunks = lgpiChunks(widget.counts);
  int _i = 0;

  @override
  void initState() {
    super.initState();
    // Les codes sont générés : la date de dernier inventaire (LGO) des conformes est mise à jour, et d'eux seuls.
    final now = nowIso();
    final dates = {for (final c in _chunks.expand((x) => x)) c.cip: now};
    if (dates.isNotEmpty) LocalDb.instance.setLgoDates(dates);
  }

  @override
  Widget build(BuildContext context) {
    final manual = [for (final c in widget.counts) if (c.result != Result.conforme) c];
    final total = _chunks.fold<int>(0, (a, c) => a + c.length);
    final first = _chunks.take(_i).fold<int>(0, (a, c) => a + c.length);
    final n = _chunks.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Codes pour LGPI')),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 140 + MediaQuery.of(context).padding.bottom), children: [
        if (n == 0)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: Text('Aucune référence conforme à transmettre.', style: TextStyle(color: C.muted))),
          )
        else ...[
          const Text('Placez le curseur dans la saisie libre de l\'inventaire LGPI, puis scannez le code avec la douchette.',
              style: TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 12),
          Center(
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(20),
              child: bw.BarcodeWidget(
                barcode: bw.Barcode.dataMatrix(),
                data: lgpiText(_chunks[_i]),
                width: 320,
                height: 320,
                drawText: false,
                errorBuilder: (_, e) => Text('Code impossible à afficher : $e'),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text('Code ${_i + 1} / $n', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          ),
          Center(
            child: Text('références ${first + 1} à ${first + _chunks[_i].length} sur $total',
                style: const TextStyle(color: C.muted, fontSize: 13)),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _i > 0 ? () => setState(() => _i--) : null,
                icon: const Icon(Icons.chevron_left),
                label: const Text('Précédent'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _i < n - 1 ? () => setState(() => _i++) : null,
                icon: const Icon(Icons.chevron_right),
                label: const Text('Code suivant'),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          CardBox(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Dans ce code', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              for (final c in _chunks[_i])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(children: [
                    Expanded(child: Text(c.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                    Text('${c.total} u', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
        ],
        if (manual.isNotEmpty) ...[
          const SizedBox(height: 14),
          CardBox(
            color: C.warnBg,
            border: Colors.transparent,
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('À saisir à la main dans LGPI (${manual.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: C.warn)),
              const SizedBox(height: 4),
              for (final c in manual)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(children: [
                    Text(c.result == Result.ecart ? '❌ ' : '⚪ '),
                    Expanded(child: Text(c.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                    Text('${c.total} u', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}
