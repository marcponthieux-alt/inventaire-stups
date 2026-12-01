import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../codes.dart';
import '../db.dart';
import '../models.dart';
import '../sync.dart';
import '../ui.dart';

/// Saisie de l'inventaire d'une référence : x boîtes + y unités, rouge/vert selon le théorique.
class CountScreen extends StatefulWidget {
  final String sessionId;
  final String sessionType;
  final SessionItem item;
  final BoxCode? code;
  final CountRecord? existing;
  final DateTime? deadline;

  const CountScreen({
    super.key,
    required this.sessionId,
    required this.sessionType,
    required this.item,
    this.code,
    this.existing,
    this.deadline,
  });

  @override
  State<CountScreen> createState() => _CountScreenState();
}

class _CountScreenState extends State<CountScreen> {
  late final TextEditingController _boxes;
  late final TextEditingController _units;
  late final TextEditingController _comment;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _boxes = TextEditingController(text: '${e?.boxes ?? 0}');
    _units = TextEditingController(text: '${e?.units ?? 0}');
    _comment = TextEditingController(text: e?.comment ?? '');
  }

  int get _b => int.tryParse(_boxes.text) ?? 0;
  int get _u => int.tryParse(_units.text) ?? 0;
  int get _upb => widget.item.unitsPerBox <= 0 ? 1 : widget.item.unitsPerBox;
  int get _total => _b * _upb + _u;

  void _step(TextEditingController c, int d) {
    final v = (int.tryParse(c.text) ?? 0) + d;
    setState(() => c.text = '${v < 0 ? 0 : v}');
  }

  Future<void> _save() async {
    final dl = widget.deadline;
    if (dl != null && DateTime.now().isAfter(dl)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Temps écoulé'),
          content: const Text('La durée maximale de 60 minutes est atteinte : l\'inventaire est clos. Cette saisie n\'est pas enregistrée.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      if (mounted) Navigator.pop(context, false);
      return;
    }
    final it = widget.item;
    final code = widget.code;
    final e = widget.existing;
    final rec = CountRecord(
      id: '${widget.sessionId}_${it.cip}',
      sessionId: widget.sessionId,
      sessionType: widget.sessionType,
      countedAt: nowIso(),
      collaborator: Prefs.collaborator,
      cip: it.cip,
      name: it.name,
      unitsPerBox: _upb,
      theo: it.theo,
      boxes: _b,
      units: _u,
      total: _total,
      result: Result.compute(it.theo, _total),
      lot: code?.lot ?? e?.lot ?? '',
      exp: code?.exp ?? e?.exp ?? '',
      serial: code?.serial ?? e?.serial ?? '',
      comment: _comment.text.trim(),
      offList: it.offList,
      device: Prefs.device,
    );
    await LocalDb.instance.saveCount(rec);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final theo = it.theo;
    final total = _total;
    final result = Result.compute(theo, total);
    final (bg, fg) = resultColors(result);
    final diff = theo == null ? 0 : total - theo;
    final code = widget.code;
    final status = switch (result) {
      Result.conforme => 'CONFORME\néquilibre',
      Result.ecart => 'ECART\n${diff > 0 ? '+' : ''}$diff unités',
      _ => 'SANS THÉO\nnon comparé',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Saisie inventaire')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Text(it.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.15)),
          const SizedBox(height: 4),
          Text('Boîte de $_upb${it.offList ? ' · hors liste' : ''}', style: const TextStyle(color: C.muted, fontSize: 14)),
          if (code != null && (code.lot.isNotEmpty || code.exp.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Chip2('DataMatrix lu · Lot ${code.lot.isEmpty ? '?' : code.lot} · Exp ${code.exp.isEmpty ? '?' : code.exp}', C.naBg, C.na),
              ),
            ),
          const SizedBox(height: 14),
          if (theo != null)
            TheoBox(theo: theo, upb: _upb)
          else
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.naBg, borderRadius: BorderRadius.circular(12)),
              child: const Text('Pas de stock théorique : la saisie sera enregistrée sans comparaison.',
                  style: TextStyle(fontWeight: FontWeight.w600, color: C.na)),
            ),
          const SizedBox(height: 14),
          CardBox(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(children: [
              _stepper('Boîtes pleines', null, _boxes),
              const Divider(height: 1),
              _stepper('Unités', 'boîte entamée', _units),
            ]),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: fg, width: 2)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Total compté', style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('$total unités', style: TextStyle(color: fg, fontSize: 30, fontWeight: FontWeight.w800)),
                ]),
              ),
              Text(status, textAlign: TextAlign.right, style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w800)),
            ]),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _comment,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Commentaire (facultatif)', hintText: 'ex. 1 patch au retour patient'),
          ),
          const SizedBox(height: 18),
          FilledButton(onPressed: _save, child: const Text('Valider')),
        ]),
      ),
    );
  }

  Widget _stepper(String label, String? sub, TextEditingController c) {
    Widget btn(String t, int d) => SizedBox(
          width: 52,
          height: 52,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(52, 52)),
            onPressed: () => _step(c, d),
            child: Text(t, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            if (sub != null) Text(sub, style: const TextStyle(fontSize: 12, color: C.muted)),
          ]),
        ),
        btn('−', -1),
        SizedBox(
          width: 70,
          child: TextField(
            controller: c,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(filled: false, border: InputBorder.none, isDense: true),
            onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
            onChanged: (_) => setState(() {}),
          ),
        ),
        btn('+', 1),
      ]),
    );
  }
}
