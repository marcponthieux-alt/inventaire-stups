import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../sync.dart';
import '../ui.dart';

/// Identification de l'opérateur (prénom + 2 premières lettres du nom). Retourne false si annulé.
Future<bool> askCollaborator(BuildContext context, {String title = 'Qui réalise cet inventaire ?'}) async {
  final known = await LocalDb.instance.collaborators();
  if (!context.mounted) return false;
  final first = TextEditingController();
  final last = TextEditingController();
  final chosen = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final n in known)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(n == Prefs.collaborator ? Icons.radio_button_checked : Icons.radio_button_off, color: C.pri),
              title: Text(n, style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => Navigator.pop(ctx, n),
            ),
          if (known.isNotEmpty) const Divider(),
          const Text('Nouveau collaborateur', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          TextField(controller: first, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Prénom')),
          const SizedBox(height: 8),
          TextField(controller: last, decoration: const InputDecoration(labelText: 'Nom', helperText: 'Seules les 2 premières lettres sont gardées')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
          onPressed: () {
            final n = formatCollaborator(first.text, last.text);
            if (n.isNotEmpty) Navigator.pop(ctx, n);
          },
          child: const Text('Ajouter'),
        ),
      ],
    ),
  );
  if (chosen == null) return false;
  await LocalDb.instance.addCollaborator(chosen);
  await Prefs.setCollaborator(chosen);
  return true;
}
