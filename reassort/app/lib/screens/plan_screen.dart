import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';

/// Éditeur du plan : x colonnes, y lignes ; chaque case porte un nom de zone et son ordre d'apparition.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  int _rows = 2, _cols = 6;
  final Map<String, ({String name, int ord})> _cells = {}; // "r:c" -> case utilisée
  String? _sel; // case sélectionnée "r:c"
  bool _numbering = false;
  int _next = 1;
  bool _ready = false;
  final _name = TextEditingController();
  final _ord = TextEditingController();

  static String _key(int r, int c) => '$r:$c';

  /// Nom proposé : C{colonne}{H|B}, puis L3… pour d'éventuelles lignes de plus.
  static String _defName(int r, int c) => 'C${c + 1}${r == 0 ? 'H' : r == 1 ? 'B' : 'L${r + 1}'}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final size = await Db.instance.planSize();
    final zs = await Db.instance.zones();
    _rows = size.rows;
    _cols = size.cols;
    _cells.clear();
    if (zs.isEmpty) {
      var o = 1;
      for (var r = 0; r < _rows; r++) {
        for (var c = 0; c < _cols; c++) {
          _cells[_key(r, c)] = (name: _defName(r, c), ord: o++);
        }
      }
    } else {
      for (final z in zs) {
        _cells[_key(z.r, z.c)] = (name: z.name, ord: z.ord);
      }
    }
    if (mounted) setState(() => _ready = true);
  }

  void _resize(int rows, int cols) {
    rows = rows.clamp(1, 8);
    cols = cols.clamp(1, 12);
    setState(() {
      var o = _cells.values.fold<int>(0, (m, v) => v.ord > m ? v.ord : m) + 1;
      _cells.removeWhere((k, _) {
        final p = k.split(':');
        return int.parse(p[0]) >= rows || int.parse(p[1]) >= cols;
      });
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          if ((r >= _rows || c >= _cols) && !_cells.containsKey(_key(r, c))) _cells[_key(r, c)] = (name: _defName(r, c), ord: o++);
        }
      }
      _rows = rows;
      _cols = cols;
      if (_sel != null && !_cells.containsKey(_sel)) _sel = null;
    });
  }

  void _select(String k) {
    setState(() {
      if (_numbering) {
        final cell = _cells[k];
        if (cell != null) {
          _cells[k] = (name: cell.name, ord: _next++);
        }
        return;
      }
      _sel = k;
      final c = _cells[k];
      _name.text = c?.name ?? '';
      _ord.text = c?.ord.toString() ?? '';
    });
  }

  void _edit() {
    final k = _sel;
    if (k == null) return;
    final name = _name.text.trim().toUpperCase();
    final ord = int.tryParse(_ord.text.trim()) ?? (_cells[k]?.ord ?? 999);
    setState(() {
      if (name.isEmpty) {
        _cells.remove(k); // case vide : colonne ou tiroir qui n'existe pas
      } else {
        _cells[k] = (name: name, ord: ord);
      }
    });
  }

  Future<void> _save() async {
    final names = _cells.values.map((v) => v.name).toList();
    if (names.toSet().length != names.length) return toast(context, 'Deux cases portent le même nom : chaque zone doit avoir un nom différent');
    final cells = [
      for (final e in _cells.entries)
        Zone(e.value.name, e.value.ord, int.parse(e.key.split(':')[0]), int.parse(e.key.split(':')[1]))
    ];
    await Db.instance.savePlan(_rows, _cols, cells);
    if (!mounted) return;
    Navigator.pop(context);
    toast(context, 'Plan enregistré : ${cells.length} zones');
  }

  Widget _cell(int r, int c) {
    final k = _key(r, c);
    final cell = _cells[k];
    final sel = _sel == k && !_numbering;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: InkWell(
          onTap: () => _select(k),
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              color: cell == null ? const Color(0xFFECEFF1) : (sel ? const Color(0xFFFFC107) : Colors.white),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: sel ? const Color(0xFFB88700) : const Color(0xFFB0BEC5), width: sel ? 2 : 1),
            ),
            child: cell == null
                ? const Center(child: Text('vide', style: TextStyle(fontSize: 10, color: C.muted)))
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(cell.name, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: C.pri)),
                    Text('${cell.ord}', style: const TextStyle(fontSize: 11, color: C.muted)),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _stepper(String label, int v, void Function(int) set) => Expanded(
        child: Row(children: [
          Text('$label : ', style: const TextStyle(fontWeight: FontWeight.w700)),
          IconButton.filledTonal(visualDensity: VisualDensity.compact, onPressed: () => set(v - 1), icon: const Icon(Icons.remove)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('$v', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
          IconButton.filledTonal(visualDensity: VisualDensity.compact, onPressed: () => set(v + 1), icon: const Icon(Icons.add)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Plan des tiroirs', style: TextStyle(fontWeight: FontWeight.w800))),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(14), children: [
              Row(children: [
                _stepper('Colonnes', _cols, (v) => _resize(_rows, v)),
                _stepper('Lignes', _rows, (v) => _resize(v, _cols)),
              ]),
              const SizedBox(height: 4),
              const Text('Haut = première ligne, Bas = deuxième ligne. Le petit nombre est l\'ordre d\'apparition des zones dans la liste.',
                  style: TextStyle(color: C.muted, fontSize: 12)),
              const SizedBox(height: 10),
              for (var r = 0; r < _rows; r++) Row(children: [for (var c = 0; c < _cols; c++) _cell(r, c)]),
              const SizedBox(height: 14),
              if (_numbering)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF3CD), borderRadius: BorderRadius.circular(10)),
                  child: Text('Touchez les cases dans l\'ordre voulu. Prochain numéro : $_next', style: const TextStyle(fontWeight: FontWeight.w700)),
                )
              else if (_sel != null) ...[
                Text('Case sélectionnée', style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'Nom de la zone (vide = case inutilisée)', border: OutlineInputBorder()),
                      onChanged: (_) => _edit(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _ord,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Ordre', border: OutlineInputBorder()),
                      onChanged: (_) => _edit(),
                    ),
                  ),
                ]),
              ] else
                const Text('Touchez une case pour changer son nom ou son ordre.', style: TextStyle(color: C.muted)),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _numbering = !_numbering;
                  _next = 1;
                  _sel = null;
                }),
                icon: Icon(_numbering ? Icons.check : Icons.format_list_numbered),
                label: Text(_numbering ? 'Terminer la numérotation' : 'Numéroter en touchant les cases dans l\'ordre'),
              ),
              const SizedBox(height: 10),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _save,
                child: const Text('Enregistrer le plan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ]),
    );
  }
}
