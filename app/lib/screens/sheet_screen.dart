import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../db.dart';
import '../models.dart';
import '../sheet_ocr.dart';
import '../ui.dart';
import 'pickers.dart';
import 'session_screen.dart';

class _Line {
  final String cip;
  Ref? ref;
  final TextEditingController stock;
  _Line(this.cip, this.ref, int? s) : stock = TextEditingController(text: s?.toString() ?? '');
}

/// Inventaire réception : photo de la feuille A4, vérification des stocks lus, puis démarrage.
class SheetScreen extends StatefulWidget {
  const SheetScreen({super.key});
  @override
  State<SheetScreen> createState() => _SheetScreenState();
}

class _SheetScreenState extends State<SheetScreen> {
  List<_Line>? _lines;
  bool _busy = false;
  String? _error;

  Future<void> _take(ImageSource src) async {
    if (src == ImageSource.camera) {
      final st = await Permission.camera.request();
      if (!st.isGranted) {
        setState(() => _error = 'Autorisez l\'appareil photo dans les réglages du téléphone.');
        return;
      }
    }
    final img = await ImagePicker().pickImage(source: src, imageQuality: 95, maxWidth: 3000);
    if (img == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lines = await readSheet(img.path);
      final out = <_Line>[];
      for (final l in lines) {
        out.add(_Line(l.cip, await LocalDb.instance.refByCip(l.cip), l.stock));
      }
      setState(() {
        _lines = out;
        if (out.isEmpty) _error = 'Aucun code CIP lu. Reprenez la photo bien à plat, sans ombre, en cadrant le tableau.';
      });
    } catch (e) {
      setState(() => _error = 'Lecture impossible. Réessayez avec une photo nette, bien éclairée.\n(${e.toString().split('\n').first})');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addLine() async {
    final r = await pickRef(context);
    if (r == null) return;
    setState(() => (_lines ??= []).add(_Line(r.cip, r, null)));
  }

  Future<void> _start() async {
    final lines = _lines ?? [];
    for (final l in lines.where((l) => l.ref == null)) {
      final r = await createRefDialog(context, cip: l.cip);
      if (r == null) return;
      setState(() => l.ref = r);
      if (!mounted) return;
    }
    final items = lines
        .map((l) => SessionItem(
              cip: l.cip,
              name: l.ref!.name,
              unitsPerBox: l.ref!.unitsPerBox,
              theo: int.tryParse(l.stock.text.trim()),
            ))
        .toList();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => SessionScreen(sessionId: const Uuid().v4(), type: SessionType.reception, items: items),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return Scaffold(
      appBar: AppBar(title: const Text('Inventaire réception')),
      body: SafeArea(
        child: _busy
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('Lecture de la feuille…'),
                ]),
              )
            : lines == null || lines.isEmpty
                ? _intro()
                : _review(lines),
      ),
    );
  }

  Widget _intro() => ListView(padding: const EdgeInsets.all(16), children: [
        const Icon(Icons.description_outlined, size: 64, color: C.pri),
        const SizedBox(height: 12),
        const Text('Photographiez la feuille A4 des stupéfiants réceptionnés',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Feuille bien à plat, tableau entier dans le cadre, sans ombre sur la colonne Stock.',
            textAlign: TextAlign.center, style: TextStyle(color: C.muted)),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: C.ko, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => _take(ImageSource.camera),
          icon: const Icon(Icons.photo_camera),
          label: const Text('Prendre la photo'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => _take(ImageSource.gallery), child: const Text('Choisir une photo existante')),
        const SizedBox(height: 28),
        const Divider(),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => SessionScreen(sessionId: const Uuid().v4(), type: SessionType.reception, items: const []),
            ),
          ),
          child: const Text('Inventorier sans la feuille'),
        ),
      ]);

  Widget _review(List<_Line> lines) => Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text('${lines.length} références lues', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Vérifiez chaque stock par rapport à la feuille. Corrigez si besoin.',
                style: TextStyle(color: C.muted)),
            const SizedBox(height: 12),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CardBox(
                  border: l.ref == null || l.stock.text.isEmpty ? C.warn : null,
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.ref?.name ?? 'Référence inconnue',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: l.ref == null ? C.warn : C.ink)),
                        Text('CIP ${l.cip}', style: const TextStyle(fontSize: 12, color: C.muted)),
                      ]),
                    ),
                    SizedBox(
                      width: 84,
                      child: TextField(
                        controller: l.stock,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        decoration: const InputDecoration(isDense: true, labelText: 'Stock'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Retirer',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => lines.remove(l)),
                    ),
                  ]),
                ),
              ),
            OutlinedButton.icon(onPressed: _addLine, icon: const Icon(Icons.add), label: const Text('Ajouter une ligne')),
            const SizedBox(height: 8),
            TextButton(onPressed: () => _take(ImageSource.camera), child: const Text('Reprendre la photo')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: FilledButton(onPressed: _start, child: Text('Démarrer l\'inventaire (${lines.length})')),
        ),
      ]);
}
