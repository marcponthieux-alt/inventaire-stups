import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'dart:convert';
import 'dart:typed_data';

import '../csv_import.dart';
import '../db.dart';
import '../models.dart';
import '../ui.dart';
import 'douchette_screen.dart';
import 'list_screen.dart';
import 'order_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _active = false;
  ({int id, DateTime at})? _order;
  int _lines = 0;
  int _todo = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await Db.instance.reassortActive;
    final o = await Db.instance.lastOrder();
    var n = 0, todo = 0;
    if (o != null) {
      final l = await Db.instance.orderLines(o.id);
      n = l.length;
      todo = l.where((x) => !x.prepared).length;
    }
    if (mounted) setState(() { _active = a; _order = o; _lines = n; _todo = todo; });
  }

  Future<void> _open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _load();
  }

  Future<void> _start() async {
    if (_active && !await confirm(context, 'Nouveau réassort', 'Un réassort est en cours. Le remplacer par un nouveau réassort (quantités remises au maximum) ?', yes: 'Démarrer')) return;
    await Db.instance.startReassort();
    if (mounted) _open(const ListScreen());
  }

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    if (r == null || r.files.isEmpty || r.files.first.bytes == null) return;
    final bytes = r.files.first.bytes!;
    if (isRefsExport(bytes)) {
      final n = await Db.instance.applyRefsImport(parseRefsExport(bytes));
      if (mounted) toast(context, 'Export relu : $n référence(s) mise(s) à jour (max, dépôt, famille)');
      return;
    }
    final list = parseTiroirCsv(bytes);
    if (list.isEmpty) return toast(context, 'Aucune référence trouvée dans ce fichier');
    final added = await Db.instance.importRefs(list);
    if (mounted) toast(context, '$added nouvelle(s) référence(s) ajoutée(s) à la suite (${list.length - added} déjà connue(s))');
  }

  Future<void> _exportMax() async {
    final all = await Db.instance.allRefsForExport();
    final bytes = Uint8List.fromList(utf8.encode(exportRefsCsv(all)));
    await Share.shareXFiles([XFile.fromData(bytes, mimeType: 'text/csv')], fileNameOverrides: ['references_tiroirs.csv']);
  }

  Future<void> _hidden() async {
    final list = await Db.instance.hiddenRefs();
    if (!mounted) return;
    if (list.isEmpty) return toast(context, 'Aucune référence masquée');
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Références masquées : toucher pour les remettre', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          for (final r in list)
            ListTile(
              title: Text(r.name),
              subtitle: Text(r.cip),
              trailing: const Icon(Icons.visibility),
              onTap: () async {
                await Db.instance.updateRef(r.cip, {'hidden': 0});
                await Db.instance.move(r.cip, bottom: true);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) toast(context, '« ${r.name} » remise dans la liste (en bas)');
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alice Réassort Tiroirs', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'import' ? _import() : v == 'export' ? _exportMax() : v == 'slow' ? _open(const DouchetteScreen(retablir: false)) : v == 'fast' ? _open(const DouchetteScreen(retablir: true)) : _hidden(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('Importer un fichier tiroir.csv')),
              PopupMenuItem(value: 'export', child: Text('Exporter les références (CSV)')),
              PopupMenuItem(value: 'hidden', child: Text('Références masquées')),
              PopupMenuItem(value: 'slow', child: Text('Ralentir la douchette du robot')),
              PopupMenuItem(value: 'fast', child: Text('Rétablir la douchette du robot')),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Spacer(),
          Center(child: Image.asset('assets/logo.png', height: 130)),
          const SizedBox(height: 28),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(76), textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            onPressed: _start,
            icon: const Icon(Icons.play_arrow, size: 30),
            label: const Text('Démarrer un réassort'),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(76), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            onPressed: _active ? () => _open(const ListScreen()) : null,
            icon: const Icon(Icons.history, size: 26),
            label: const Text('Reprendre le dernier réassort en cours'),
          ),
          if (o != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64), foregroundColor: _todo > 0 ? C.warn : C.muted),
              onPressed: () => _open(OrderScreen(orderId: o.id)),
              icon: const Icon(Icons.inventory_2_outlined),
              label: Text('Dernière commande (${fmtDateTime(o.at)}) : ${_lines - _todo}/$_lines préparées', textAlign: TextAlign.center),
            ),
          ],
          const Spacer(flex: 2),
        ]),
      ),
    );
  }
}
