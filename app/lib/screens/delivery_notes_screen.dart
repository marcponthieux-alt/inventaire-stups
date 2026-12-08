import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';

/// Consultation des bons de livraison photographiés (archivés sur le téléphone), par date.
class DeliveryNotesScreen extends StatefulWidget {
  const DeliveryNotesScreen({super.key});
  @override
  State<DeliveryNotesScreen> createState() => _DeliveryNotesScreenState();
}

class _DeliveryNotesScreenState extends State<DeliveryNotesScreen> {
  DateTime? _day;
  List<Map<String, dynamic>> _rows = [];

  String? get _dayIso => _day == null
      ? null
      : '${_day!.year}-${_day!.month.toString().padLeft(2, '0')}-${_day!.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await LocalDb.instance.allPhotos(day: _dayIso);
    final ok = [for (final x in r) if (File(x['path'] as String).existsSync()) x];
    if (mounted) setState(() => _rows = ok);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(2024),
      lastDate: now,
      helpText: 'Bons de livraison du…',
    );
    if (d == null) return;
    _day = d;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // regroupement par jour (date de la photo)
    final days = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      days.putIfAbsent((r['taken_at'] as String).substring(0, 10), () => []).add(r);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Bons de livraison')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            OutlinedButton.icon(
              onPressed: _pickDay,
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(_day == null ? 'Choisir une date' : fmtDate(_dayIso!)),
            ),
            if (_day != null)
              TextButton(
                onPressed: () {
                  _day = null;
                  _load();
                },
                child: const Text('Tous'),
              ),
            const Spacer(),
            Text('${_rows.length} photo(s)', style: const TextStyle(color: C.muted)),
          ]),
        ),
        Expanded(
          child: _rows.isEmpty
              ? const Center(child: Text('Aucun bon de livraison', style: TextStyle(color: C.muted)))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  for (final e in days.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 8),
                      child: Text(fmtDate(e.key), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in e.value)
                        GestureDetector(
                          onTap: () => Navigator.push(
                              context, MaterialPageRoute(builder: (_) => _NoteViewer(path: r['path'] as String, takenAt: r['taken_at'] as String))),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(File(r['path'] as String), width: 104, height: 140, fit: BoxFit.cover, cacheWidth: 300),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 10),
                  ],
                ]),
        ),
      ]),
    );
  }
}

class _NoteViewer extends StatelessWidget {
  final String path;
  final String takenAt;
  const _NoteViewer({required this.path, required this.takenAt});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('Bon du ${fmtDateTime(takenAt)}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () => Share.shareXFiles([XFile(path, mimeType: 'image/jpeg')]),
            ),
          ],
        ),
        backgroundColor: Colors.black,
        body: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(File(path)))),
      );
}
