import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../ui.dart';
import '../zone_schema.dart';
import 'move_screen.dart';
import 'order_screen.dart';

class ListScreen extends StatefulWidget {
  const ListScreen({super.key});

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  List<Ref> _refs = [];
  Map<String, bool> _ordered = {}; // CIP déjà commandés dans ce réassort -> ligne préparée ?
  bool _loading = true;
  List<Zone> _zones = [];
  int _rows = 2, _cols = 6;
  String? _lit; // zone affichée en haut de la liste
  final _scroll = ScrollController();
  final _listKey = GlobalKey();
  final Map<String, GlobalKey> _heads = {}; // en-tête de chaque zone

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await Db.instance.visibleRefs();
    final o = await Db.instance.orderStatuses();
    final z = await Db.instance.zones();
    final sz = await Db.instance.planSize();
    if (mounted) {
      setState(() { _refs = l; _ordered = o; _zones = z; _rows = sz.rows; _cols = sz.cols; _loading = false; });
      WidgetsBinding.instance.addPostFrameCallback((_) => _track());
    }
  }

  /// La case allumée est celle de la dernière zone dont l'en-tête a atteint le haut de la liste.
  void _track() {
    final top = (_listKey.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero).dy;
    if (top == null) return;
    String? lit;
    for (final z in _zones) {
      final b = _heads[z.name]?.currentContext?.findRenderObject() as RenderBox?;
      if (b == null || !b.attached) continue;
      if (b.localToGlobal(Offset.zero).dy <= top + 12) lit = z.name;
    }
    lit ??= _firstZone();
    if (lit != _lit && mounted) setState(() => _lit = lit);
  }

  String? _firstZone() {
    for (final z in _zones) {
      if (_refs.any((r) => r.zone == z.name)) return z.name;
    }
    return null;
  }

  void _jump(String zone) {
    final c = _heads[zone]?.currentContext;
    if (c == null || !_refs.any((r) => r.zone == zone)) return toast(context, 'Aucune référence dans la zone $zone');
    Scrollable.ensureVisible(c, alignment: 0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  /// Première utilisation d'une référence : le maximum doit être renseigné.
  Future<Ref?> _ensureMax(Ref r) async {
    if (r.maxQty != null) return r;
    final v = await askNumber(context, r.name, hint: 'Première utilisation : indiquez la quantité maximale à ranger dans le tiroir (valeur par défaut des réassorts).');
    if (v == null) return null;
    await Db.instance.updateRef(r.cip, {'max_qty': v});
    return Ref(cip: r.cip, name: r.name, depot: r.depot, maxQty: v, pos: r.pos, hidden: r.hidden, qty: r.qty, validated: r.validated, zone: r.zone, famille: r.famille);
  }

  Future<void> _step(Ref r, int d) async {
    final x = await _ensureMax(r);
    if (x == null) return;
    final q = (x.shownQty + d).clamp(0, 9999);
    await Db.instance.updateRef(x.cip, {'qty': q});
    _load();
  }

  Future<void> _toggle(Ref r) async {
    if (r.validated) {
      await Db.instance.updateRef(r.cip, {'validated': 0});
      return _load();
    }
    final x = await _ensureMax(r);
    if (x == null) return;
    if (x.shownQty <= 0) return toast(context, 'Quantité à 0 : rien à réassortir');
    await Db.instance.updateRef(x.cip, {'qty': x.shownQty, 'validated': 1});
    _load();
  }

  Future<void> _settings(Ref r) async {
    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SettingsSheet(ref: r, zones: _zones, onChanged: _load),
    );
    if (res == 'move' && mounted) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => MoveScreen(ref: r)));
    }
    _load();
  }

  Future<void> _commander() async {
    final valid = _refs.where((r) => r.validated).toList();
    if (valid.isEmpty) return toast(context, 'Aucune ligne validée');
    final rob = valid.where((r) => r.robot).length;
    final ok = await confirm(
      context,
      'Commander',
      '$rob ligne(s) ROBOT (codes à scanner)\n${valid.length - rob} ligne(s) PHARMA\n${_refs.length - valid.length} ligne(s) non validée(s) : elles restent dans le réassort en cours.',
      yes: 'Commander',
    );
    if (!ok) return;
    final id = await Db.instance.commander();
    if (id == null || !mounted) return;
    await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final nv = _refs.where((r) => r.validated).length;
    return Scaffold(
      appBar: AppBar(title: Text('Réassort · $nv / ${_refs.length} validées', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (_zones.isNotEmpty)
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: ZoneSchema(zones: _zones, rows: _rows, cols: _cols, lit: _lit, onTap: _jump),
                ),
              Expanded(
                child: ListView(
                  key: _listKey,
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 90),
                  children: _items(),
                ),
              ),
            ]),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: nv == 0 ? null : _commander,
        backgroundColor: nv == 0 ? Colors.grey.shade300 : C.pri,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.shopping_cart_checkout),
        label: Text('Commander ($nv)', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
    );
  }

  /// Lignes de la liste, avec un en-tête à chaque début de zone (si un plan existe).
  List<Widget> _items() {
    if (_zones.isEmpty) return [for (final r in _refs) _row(r)];
    final names = {for (final z in _zones) z.name};
    final out = <Widget>[];
    String? cur;
    for (final r in _refs) {
      final z = names.contains(r.zone) ? r.zone : '';
      if (z != cur) {
        cur = z;
        out.add(Padding(
          key: z.isEmpty ? null : _heads.putIfAbsent(z, () => GlobalKey()),
          padding: const EdgeInsets.fromLTRB(2, 6, 0, 6),
          child: Text(z.isEmpty ? 'Sans zone' : 'Zone $z', style: const TextStyle(fontWeight: FontWeight.w900, color: C.pri, fontSize: 14)),
        ));
      }
      out.add(_row(r));
    }
    return out;
  }

  Widget _row(Ref r) {
    final v = r.validated;
    final q = r.shownQty;
    final done = !v && _ordered.containsKey(r.cip); // déjà commandée dans ce réassort : grisé pâle
    final prepared = done && _ordered[r.cip] == true; // et préparée : grisé pâle + désignation barrée
    return Opacity(
      opacity: v ? 0.62 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 8),
        decoration: BoxDecoration(
          color: done ? const Color(0xFFE9ECEF) : (r.robot ? C.robotBg : C.pharmaBg),
          borderRadius: BorderRadius.circular(12),
          border: v ? Border.all(color: C.ok, width: 2) : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(r.name,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: done ? const Color(0xFF9AA5B1) : null,
                      decoration: prepared ? TextDecoration.lineThrough : null,
                    )),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Paramètres',
              onPressed: () => _settings(r),
              icon: const Icon(Icons.settings, size: 22),
            ),
          ]),
          Row(children: [
            if (r.famille) const GBadge(),
            Expanded(child: Text('${r.cip} · ${r.robot ? 'ROBOT' : 'PHARMA'}${done ? (prepared ? ' · commandée et préparée' : ' · commandée') : ''}', style: const TextStyle(fontSize: 11, color: C.muted))),
            IconButton.filledTonal(onPressed: v ? null : () => _step(r, -1), icon: const Icon(Icons.remove)),
            SizedBox(
              width: 54,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(r.maxQty == null && r.qty == null ? '?' : '$q', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                if (r.maxQty != null) Text('max ${r.maxQty}', style: const TextStyle(fontSize: 10, color: C.muted)),
              ]),
            ),
            IconButton.filledTonal(onPressed: v ? null : () => _step(r, 1), icon: const Icon(Icons.add)),
            const SizedBox(width: 6),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: v ? C.ok : Colors.white, foregroundColor: v ? Colors.white : C.ok, side: const BorderSide(color: C.ok, width: 2)),
              tooltip: v ? 'Annuler la validation' : 'Valider la ligne',
              onPressed: () => _toggle(r),
              icon: const Icon(Icons.check),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _SettingsSheet extends StatefulWidget {
  final Ref ref;
  final List<Zone> zones;
  final VoidCallback onChanged;
  const _SettingsSheet({required this.ref, required this.zones, required this.onChanged});

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late String _depot;
  late String _zone;
  late bool _fam;
  late final TextEditingController _max;

  @override
  void initState() {
    super.initState();
    _depot = widget.ref.depot;
    _fam = widget.ref.famille;
    _zone = widget.zones.any((z) => z.name == widget.ref.zone) ? widget.ref.zone : '';
    _max = TextEditingController(text: widget.ref.maxQty?.toString() ?? '');
  }

  Future<void> _save() async {
    final m = int.tryParse(_max.text.trim());
    final old = widget.ref;
    final vals = <String, Object?>{'depot': _depot};
    if (_fam != old.famille) { vals['famille'] = _fam ? 1 : 0; vals['famille_set'] = 1; }
    if (m != null && m > 0) {
      vals['max_qty'] = m;
      if (old.qty == null || old.qty == old.maxQty) vals['qty'] = null; // le défaut suit le nouveau max
    }
    await Db.instance.updateRef(old.cip, vals);
    if (_zone != old.zone) await Db.instance.setZoneTop(old.cip, _zone); // arrive en haut de la nouvelle zone
    widget.onChanged();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _hide() async {
    if (!await confirm(context, 'Supprimer de la liste ?', '« ${widget.ref.name} » ne s\'affichera plus (récupérable dans le menu de l\'accueil : Références masquées).', yes: 'Supprimer')) return;
    await Db.instance.updateRef(widget.ref.cip, {'hidden': 1, 'qty': null, 'validated': 0});
    widget.onChanged();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.ref.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(widget.ref.cip, style: const TextStyle(color: C.muted, fontSize: 12)),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ROBOT', label: Text('ROBOT')),
              ButtonSegment(value: 'PHARMA', label: Text('PHARMA')),
            ],
            selected: {_depot},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _depot = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _max,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Quantité maximale', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          if (widget.zones.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              value: _zone,
              decoration: const InputDecoration(labelText: 'Zone', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem(value: '', child: Text('Sans zone')),
                for (final z in widget.zones) DropdownMenuItem(value: z.name, child: Text(z.name)),
              ],
              onChanged: (v) => setState(() => _zone = v ?? ''),
            ),
            const SizedBox(height: 12),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _fam,
            title: const Text('Famille générique', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Code LGPI : Échap, Entrée, Échap au lieu d\'un seul Échap. Affiche un « G » sur la ligne.'),
            onChanged: (v) => setState(() => _fam = v),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, 'move'),
            icon: const Icon(Icons.swap_vert),
            label: const Text('Déplacer dans la liste…'),
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: _save, child: const Text('Enregistrer')),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: C.warn),
            onPressed: _hide,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Supprimer la référence de la liste'),
          ),
        ]),
      ),
    );
  }
}
