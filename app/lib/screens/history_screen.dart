import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';

/// Historique des contrôles, recherche par dénomination (données du téléphone, mises à jour à chaque synchro).
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _q = '';
  String? _result;
  List<CountRecord> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await LocalDb.instance.history(query: _q, result: _result);
    if (mounted) setState(() => _rows = r);
  }

  @override
  Widget build(BuildContext context) {
    Widget filter(String label, String? value) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            label: Text(label),
            selected: _result == value,
            onSelected: (_) {
              _result = value;
              _load();
            },
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Historique des contrôles')),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Dénomination ou CIP'),
              onChanged: (v) {
                _q = v;
                _load();
              },
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              filter('Tous', null),
              filter('Écarts', Result.ecart),
              filter('Conformes', Result.conforme),
              filter('Sans théo', Result.sansTheo),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _rows.isEmpty
                ? const Center(child: Text('Aucun inventaire trouvé.', style: TextStyle(color: C.muted)))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: _rows.length,
                    itemBuilder: (_, i) {
                      final c = _rows[i];
                      final d = c.diff;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: CardBox(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(
                                child: Text(c.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                              ),
                              Chip2.result(c.result),
                            ]),
                            const SizedBox(height: 4),
                            Text('${fmtDateTime(c.countedAt)} · ${c.collaborator} · ${SessionType.label(c.sessionType)}',
                                style: const TextStyle(fontSize: 12, color: C.muted)),
                            Text(
                              'Compté ${c.total} u (${decomp(c.total, c.unitsPerBox)})'
                              '${c.theo != null ? ' · théo ${c.theo}' : ''}'
                              '${d != null && d != 0 ? ' · écart ${d > 0 ? '+' : ''}$d' : ''}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            if (c.lot.isNotEmpty || c.exp.isNotEmpty)
                              Text('Lot ${c.lot} · Exp ${c.exp}', style: const TextStyle(fontSize: 12, color: C.muted)),
                            if (c.comment.isNotEmpty)
                              Text('« ${c.comment} »', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
