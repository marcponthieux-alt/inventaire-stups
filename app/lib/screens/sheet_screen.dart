import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../db.dart';
import '../models.dart';
import '../sheet_ocr.dart';
import '../ui.dart';
import 'pickers.dart';

class _Line {
  final String cip;
  Ref? ref;
  final TextEditingController stock;
  _Line(this.cip, this.ref, int? s) : stock = TextEditingController(text: s?.toString() ?? '');
}

/// Solution de secours : photo(s) de la feuille imprimée du LGO (« Stupéfiants réceptionnés »
/// ou « Inventaire »), lecture hors ligne des CIP et stocks, vérification, puis retour des stocks.
class SheetScreen extends StatefulWidget {
  final String title;
  const SheetScreen({super.key, this.title = 'Photo de la feuille imprimée'});
  @override
  State<SheetScreen> createState() => _SheetScreenState();
}

class _SheetScreenState extends State<SheetScreen> {
  final List<_Line> _lines = [];
  bool _busy = false;
  String? _error;
  int _pages = 0;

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
      var added = 0;
      for (final l in lines) {
        if (_lines.any((x) => x.cip == l.cip)) continue;
        _lines.add(_Line(l.cip, await LocalDb.instance.refByCip(l.cip), l.stock));
        added++;
      }
      setState(() {
        _pages++;
        if (added == 0) _error = 'Aucun nouveau code CIP lu sur cette photo. Reprenez-la bien à plat, sans ombre.';
      });
    } catch (e) {
      setState(() => _error = 'Lecture impossible. Réessayez avec une photo nette, bien éclairée.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addLine() async {
    final r = await pickRef(context);
    if (r == null) return;
    setState(() => _lines.add(_Line(r.cip, r, null)));
  }

  void _done() {
    final rows = <StockRow>[];
    for (final l in _lines) {
      final st = int.tryParse(l.stock.text.trim());
      if (st == null) continue;
      rows.add(StockRow(
        cip: l.cip,
        name: l.ref?.name ?? 'Référence inconnue',
        unitsPerBox: l.ref?.unitsPerBox ?? 1,
        stock: st,
        known: l.ref != null,
      ));
    }
    if (rows.isEmpty) return toast(context, 'Aucun stock à utiliser');
    Navigator.pop(
      context,
      StockSnapshot(
        type: 'PHOTO',
        source: 'Photo de la feuille',
        generatedAt: nowIso(),
        fetchedAt: DateTime.now(),
        ageAtFetch: 0,
        rows: rows,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: _busy
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('Lecture de la feuille…'),
                ]),
              )
            : Column(children: [
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
                    if (_lines.isEmpty) ...[
                      const Icon(Icons.description_outlined, size: 56, color: C.pri),
                      const SizedBox(height: 10),
                      const Text('Photographiez la feuille imprimée depuis le LGO',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      const Text('Feuille à plat, tableau entier dans le cadre, sans ombre. Plusieurs pages : une photo par page.',
                          textAlign: TextAlign.center, style: TextStyle(color: C.muted)),
                    ] else ...[
                      Text('${_lines.length} références lues ($_pages page(s))',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const Text('Vérifiez chaque stock par rapport à la feuille.', style: TextStyle(color: C.muted)),
                      const SizedBox(height: 10),
                      for (final l in _lines) _row(l),
                      OutlinedButton.icon(onPressed: _addLine, icon: const Icon(Icons.add), label: const Text('Ajouter une ligne')),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: C.ko, fontWeight: FontWeight.w600)),
                      ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => _take(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera),
                      label: Text(_lines.isEmpty ? 'Prendre la photo' : 'Ajouter une page (photo)'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: () => _take(ImageSource.gallery), child: const Text('Choisir une photo existante')),
                  ]),
                ),
                if (_lines.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: FilledButton(onPressed: _done, child: Text('Utiliser ces stocks (${_lines.length})')),
                  ),
              ]),
      ),
    );
  }

  Widget _row(_Line l) => Padding(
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
            IconButton(tooltip: 'Retirer', icon: const Icon(Icons.close), onPressed: () => setState(() => _lines.remove(l))),
          ]),
        ),
      );
}
