import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../codes.dart';
import '../db.dart';
import '../models.dart';
import '../ui.dart';
import 'scan_screen.dart';

class Acquired {
  final Ref ref;
  final BoxCode? code;
  Acquired(this.ref, this.code);
}

/// Scanne une boîte (ou recherche manuelle) et retourne la référence correspondante.
Future<Acquired?> acquireRef(BuildContext context) async {
  final out = await Navigator.push<ScanOutcome>(context, MaterialPageRoute(builder: (_) => const ScanScreen()));
  if (out == null || !context.mounted) return null;
  if (out.manual) {
    final r = await pickRef(context);
    return r == null ? null : Acquired(r, null);
  }
  final code = out.box!;
  var ref = await LocalDb.instance.refByCip(code.cip);
  if (ref == null && context.mounted) {
    ref = await createRefDialog(context, cip: code.cip);
  }
  return ref == null ? null : Acquired(ref, code);
}

/// Recherche d'une référence par nom ou CIP.
Future<Ref?> pickRef(BuildContext context) =>
    Navigator.push<Ref>(context, MaterialPageRoute(builder: (_) => const _RefSearch()));

class _RefSearch extends StatefulWidget {
  const _RefSearch();
  @override
  State<_RefSearch> createState() => _RefSearchState();
}

class _RefSearchState extends State<_RefSearch> {
  List<Ref> _all = [];
  String _q = '';

  @override
  void initState() {
    super.initState();
    LocalDb.instance.refs().then((v) => setState(() => _all = v));
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toUpperCase();
    final list = _all.where((r) => r.name.toUpperCase().contains(q) || r.cip.contains(q)).toList();
    final digits = _q.replaceAll(RegExp(r'\D'), '');
    return Scaffold(
      appBar: AppBar(title: const Text('Choisir une référence')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Dénomination ou CIP'),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CardBox(
                  onTap: () => Navigator.pop(context, r),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text('CIP ${r.cip} · boîte de ${r.unitsPerBox}', style: const TextStyle(fontSize: 12, color: C.muted)),
                  ]),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Créer une nouvelle référence'),
              onPressed: () async {
                final r = await createRefDialog(context, cip: digits.length == 13 ? digits : null);
                if (r != null && context.mounted) Navigator.pop(context, r);
              },
            ),
            const SizedBox(height: 24),
          ]),
        ),
      ]),
    );
  }
}

/// Création d'une référence inconnue (enregistrée localement puis envoyée au PC).
Future<Ref?> createRefDialog(BuildContext context, {String? cip}) async {
  final cipC = TextEditingController(text: cip ?? '');
  final nameC = TextEditingController();
  final formC = TextEditingController();
  final upbC = TextEditingController();
  String? err;
  final r = await showDialog<Ref>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(cip == null ? 'Nouvelle référence' : 'Référence inconnue'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (cip != null)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Ce CIP n\'est pas dans la liste. Complétez-la pour l\'ajouter.'),
              ),
            TextField(
              controller: cipC,
              enabled: cip == null,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'CIP13'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameC,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Dénomination'),
            ),
            const SizedBox(height: 10),
            TextField(controller: formC, decoration: const InputDecoration(labelText: 'Forme (facultatif)')),
            const SizedBox(height: 10),
            TextField(
              controller: upbC,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Unités par boîte'),
            ),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: C.ko))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () {
              final c = cipC.text.replaceAll(RegExp(r'\D'), '');
              final upb = int.tryParse(upbC.text) ?? 0;
              if (!isValidEan13(c)) return setS(() => err = 'CIP invalide (13 chiffres)');
              if (nameC.text.trim().isEmpty) return setS(() => err = 'Dénomination obligatoire');
              if (upb < 1) return setS(() => err = 'Nombre d\'unités par boîte obligatoire');
              Navigator.pop(ctx, Ref(cip: c, name: nameC.text.trim(), form: formC.text.trim(), unitsPerBox: upb));
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  if (r != null) await LocalDb.instance.addLocalRef(r);
  return r;
}

/// Demande un stock théorique facultatif. Retourne (validé, valeur ou null).
Future<(bool, int?)> askTheo(BuildContext context, String name) async {
  final c = TextEditingController();
  final res = await showDialog<(bool, int?)>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Saisir le stock THÉORIQUE',
            style: TextStyle(color: Colors.red, fontWeight: FontWeight.w900, fontSize: 18)),
        const Text('(celui affiché par le logiciel, pas le stock compté)',
            style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 8),
        TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w800, fontSize: 22),
          decoration: const InputDecoration(
            labelText: 'Stock THÉORIQUE (facultatif)',
            labelStyle: TextStyle(color: Colors.red, fontWeight: FontWeight.w800),
            suffixText: 'unités',
          ),
        ),
        const SizedBox(height: 8),
        const Text('Laissé vide : inventaire enregistré sans comparaison.', style: TextStyle(fontSize: 13, color: C.muted)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, (false, null)), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
          onPressed: () => Navigator.pop(ctx, (true, int.tryParse(c.text))),
          child: const Text('Continuer'),
        ),
      ],
    ),
  );
  return res ?? (false, null);
}
