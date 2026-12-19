import 'package:flutter/material.dart';

class C {
  static const pri = Color(0xFF0F5C8C);
  static const warn = Color(0xFFB93815);
  static const muted = Color(0xFF6B7A8A);
  static const robotBg = Color(0xFFD6E9F8); // bleu clair
  static const pharmaBg = Color(0xFFDDF1DD); // vert clair
  static const ok = Color(0xFF1B8A3A);
}

void toast(BuildContext c, String m) {
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

Future<bool> confirm(BuildContext c, String title, String body, {String yes = 'Oui'}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return r == true;
}

/// Demande un nombre entier (quantité max). Retourne null si annulé.
Future<int?> askNumber(BuildContext c, String title, {String? hint, int? initial}) async {
  final ctrl = TextEditingController(text: initial?.toString() ?? '');
  final r = await showDialog<int>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(hint)),
        TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          decoration: const InputDecoration(labelText: 'Quantité maximale'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(
          onPressed: () {
            final v = int.tryParse(ctrl.text.trim());
            if (v != null && v > 0) Navigator.pop(ctx, v);
          },
          child: const Text('Valider'),
        ),
      ],
    ),
  );
  return r;
}

/// Petit « G » discret : famille générique (deux Échap dans le code LGPI).
class GBadge extends StatelessWidget {
  const GBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 16,
        height: 16,
        alignment: Alignment.center,
        margin: const EdgeInsets.only(right: 5),
        decoration: BoxDecoration(color: Colors.white54, shape: BoxShape.circle, border: Border.all(color: C.muted, width: 1)),
        child: const Text('G', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: C.muted, height: 1)),
      );
}
