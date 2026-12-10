import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import '../db.dart';
import '../models.dart';
import '../stocks_store.dart';
import 'collaborator_dialog.dart';
import '../sync.dart';
import '../ui.dart';
import 'optical_screens.dart';
import 'pickers.dart';
import 'session_screen.dart';
import 'sheet_screen.dart';

/// Photo du bon de livraison du grossiste, archivée (avec ou sans inventaire) puis envoyée au PC.
Future<bool> takeDeliveryPhoto(BuildContext context, {String? sessionId}) async {
  final st = await Permission.camera.request();
  if (!st.isGranted) {
    if (context.mounted) toast(context, 'Autorisez l\'appareil photo dans les réglages du téléphone.');
    return false;
  }
  final img = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1800);
  if (img == null) return false;
  final dir = Directory(p.join(await getDatabasesPath(), 'bons_livraison'));
  await dir.create(recursive: true);
  final id = 'BL-${DateTime.now().millisecondsSinceEpoch}-${const Uuid().v4().substring(0, 4)}';
  final dest = p.join(dir.path, '$id.jpg');
  await File(img.path).copy(dest);
  await LocalDb.instance.savePhoto(id, sessionId, Prefs.collaborator, dest);
  if (context.mounted) toast(context, 'Bon de livraison archivé');
  return true;
}

/// Un ou plusieurs bons de livraison (1 à 2 par commande en général) : après chaque photo,
/// le téléphone propose d'en prendre une autre. Retourne le nombre de photos prises.
Future<int> takeDeliveryPhotos(BuildContext context, {String? sessionId}) async {
  var n = 0;
  while (context.mounted) {
    if (!await takeDeliveryPhoto(context, sessionId: sessionId)) break;
    n++;
    if (!context.mounted) break;
    final more = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, size: 40, color: C.ok),
        title: Text(n == 1 ? 'Bon n°1 enregistré' : 'Bon n°$n enregistré'),
        content: const Text('Y a-t-il un autre bon de livraison pour cette commande ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non, terminé')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Photographier un autre bon'),
          ),
        ],
      ),
    );
    if (more != true) break;
  }
  return n;
}

String encodeSnapshot(StockSnapshot? s) => s == null
    ? ''
    : jsonEncode({
        'label': s.label,
        'stocks': s.stocks,
      });

/// Lance une séance d'inventaire (avec invitation à photographier le bon de livraison pour la réception).
Future<void> launchSession(
  BuildContext context, {
  required String type,
  required List<SessionItem> items,
  StockSnapshot? snapshot,
  String? proposalId,
  bool replace = true,
}) async {
  // l'opérateur est identifié à chaque nouvel inventaire
  if (!await askCollaborator(context) || !context.mounted) return;
  final id = const Uuid().v4();
  final startedAt = nowIso();
  await LocalDb.instance.saveSession(id, type, Prefs.collaborator, items,
      proposalId: proposalId, startedAt: startedAt, stocks: encodeSnapshot(snapshot));
  if (!context.mounted) return;
  if (type == SessionType.reception) {
    final take = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.receipt_long, size: 40, color: C.pri),
        title: const Text('Bon de livraison'),
        content: const Text('Photographiez le ou les bons de livraison du grossiste (en général 1 à 2 par commande). '
            'Ils seront archivés avec cet inventaire et joints au message WhatsApp de fin d\'inventaire.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Prendre les photos'),
          ),
        ],
      ),
    );
    if (take == true && context.mounted) await takeDeliveryPhotos(context, sessionId: id);
  }
  if (!context.mounted) return;
  final route = MaterialPageRoute(
    builder: (_) => SessionScreen(
      sessionId: id,
      type: type,
      items: items,
      proposalId: proposalId,
      startedAt: startedAt,
      stocks: snapshot?.stocks,
      stocksLabel: snapshot?.label,
    ),
  );
  if (replace) {
    await Navigator.pushReplacement(context, route);
  } else {
    await Navigator.push(context, route);
  }
}

/// Carte « stocks avant inventaire » : récupération auprès du PC (PDF du LGO) ou, discrètement, photo de la feuille.
class StocksCard extends StatelessWidget {
  final StockSnapshot? snapshot;
  final bool loading;
  final String? error;
  final String fetchLabel;
  final int maxMinutes;
  final VoidCallback onFetch;
  final VoidCallback onPhoto;

  const StocksCard({
    super.key,
    required this.snapshot,
    required this.loading,
    required this.error,
    required this.fetchLabel,
    required this.maxMinutes,
    required this.onFetch,
    required this.onPhoto,
  });

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return CardBox(
      color: s != null ? C.okBg : Colors.white,
      border: s != null ? C.ok : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(s != null ? Icons.check_circle : Icons.inventory_2_outlined, color: s != null ? C.ok : C.pri),
          const SizedBox(width: 8),
          const Expanded(child: Text('Stocks avant inventaire', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 6),
        if (s != null)
          Text(
              s.hasStocks
                  ? '${s.source}\nGénéré il y a ${s.ageMinutes} min · ${s.rows.length} produit(s)'
                  : '${s.source}\nStocks théoriques à saisir sur le téléphone',
              style: const TextStyle(fontWeight: FontWeight.w700, color: C.ok))
        else
          Text(
              kOptique
                  ? 'Enregistrez le PDF depuis le LGO dans le dossier du PC (valable $maxMinutes min). '
                      'Sur le PC : onglet « Échange optique », puis lisez le QR code avec ce téléphone.'
                  : 'Générez le PDF depuis le LGO dans le dossier AliceInventaireStup du PC '
                      '(valable $maxMinutes min), puis récupérez-le ici.',
              style: const TextStyle(color: C.muted, fontSize: 13)),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(error!, style: const TextStyle(color: C.warn, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: loading ? null : onFetch,
          icon: loading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(kOptique ? Icons.qr_code_scanner : Icons.download),
          label: Text(kOptique
              ? (s == null ? 'Lire les stocks affichés sur le PC' : 'Relire les stocks du PC')
              : (s == null ? fetchLabel : 'Actualiser depuis le PC')),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: loading ? null : onPhoto,
            child: const Text('ou photographier la feuille imprimée', style: TextStyle(fontSize: 12)),
          ),
        ),
      ]),
    );
  }
}

/// Mixin commun : état et actions de la carte « stocks ».
mixin StocksFetcher<T extends StatefulWidget> on State<T> {
  StockSnapshot? snapshot;
  bool loadingStocks = false;
  String? stocksError;

  /// Appelé quand de nouveaux stocks (ou une liste du PC) sont chargés.
  void onSnapshot(StockSnapshot s) {}

  /// Reprend les stocks chargés depuis l'accueil (valables 30 min, plusieurs inventaires à la suite).
  /// Retourne vrai si des stocks valides ont été repris.
  bool initFromStore() {
    if (snapshot == null && StocksStore.valid) snapshot = StocksStore.current;
    return snapshot != null;
  }

  Future<void> fetchStocks(String type, {Set<String>? accept}) async {
    if (kOptique) {
      // version optique : lecture des QR codes affichés par le PC
      final snap = await Navigator.push<StockSnapshot>(
          context, MaterialPageRoute(builder: (_) => OpticalReceiveScreen(accept: accept ?? {type})));
      if (!mounted || snap == null) return;
      setState(() {
        if (snap.hasStocks && snap.ageMinutes > 30) {
          stocksError = 'Le PDF lu sur le PC date de ${snap.ageMinutes} min (maximum 30 min) : regénérez-le depuis le LGO.';
        } else {
          snapshot = snap;
          stocksError = null;
        }
      });
      if (snapshot == snap) {
        StocksStore.put(snap);
        onSnapshot(snap);
      }
      return;
    }
    setState(() {
      loadingStocks = true;
      stocksError = null;
    });
    final (snap, err) = await StocksService.fetch(type);
    if (!mounted) return;
    setState(() {
      loadingStocks = false;
      if (snap != null) snapshot = snap;
      stocksError = snap == null ? err : null;
    });
    if (snap != null) {
      StocksStore.put(snap);
      onSnapshot(snap);
    }
  }

  Future<void> photoStocks() async {
    final snap = await Navigator.push<StockSnapshot>(context, MaterialPageRoute(builder: (_) => const SheetScreen()));
    if (snap != null && mounted) {
      setState(() {
        snapshot = snap;
        stocksError = null;
      });
    }
  }
}

// ---------------------------------------------------------------- Approche 1 : réception

class ReceptionStartScreen extends StatefulWidget {
  const ReceptionStartScreen({super.key});
  @override
  State<ReceptionStartScreen> createState() => _ReceptionStartScreenState();
}

class _ReceptionStartScreenState extends State<ReceptionStartScreen> with StocksFetcher {
  @override
  void initState() {
    super.initState();
    if (!initFromStore() && !kOptique) fetchStocks('RECEPTIONNES');
  }

  Future<void> _start() async {
    final s = snapshot;
    final items = <SessionItem>[];
    if (s != null && s.isReceptionList) {
      for (final r in s.rows) {
        var ref = await LocalDb.instance.refByCip(r.cip);
        if (ref == null && mounted) ref = await createRefDialog(context, cip: r.cip);
        if (ref == null) continue;
        items.add(SessionItem(cip: r.cip, name: ref.name, unitsPerBox: ref.unitsPerBox, theo: r.stock));
      }
    }
    if (!mounted) return;
    await launchSession(context, type: SessionType.reception, items: items, snapshot: s);
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return Scaffold(
      appBar: AppBar(title: const Text('Inventaire à réception')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              StocksCard(
                snapshot: s,
                loading: loadingStocks,
                error: stocksError,
                fetchLabel: 'Récupérer la liste des réceptionnés',
                maxMinutes: 30,
                onFetch: () => fetchStocks('RECEPTIONNES', accept: {'RECEPTIONNES', 'INVENTAIRE'}),
                onPhoto: photoStocks,
              ),
              if (!kOptique)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: loadingStocks ? null : () => fetchStocks('INVENTAIRE'),
                    child: const Text('ou utiliser le PDF « Inventaire » (stocks sans liste)'),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  '« Stupéfiants réceptionnés » : liste des produits + stocks.\n'
                  '« Inventaire » : stocks seulement ; inventoriez à partir de la caisse et du bon de livraison.',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
              ),
              if (s != null && !s.isReceptionList)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Pas de liste : scannez chaque boîte de la caisse. Le stock théorique est repris du PDF « Inventaire ».',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              if (s != null && s.isReceptionList) ...[
                const SizedBox(height: 12),
                Text('Produits réceptionnés à inventorier (${s.rows.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final r in s.rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: CardBox(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(children: [
                        Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        Text('${r.stock} u', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilledButton(
              onPressed: s == null ? null : _start,
              child: Text(s == null
                  ? 'Récupérez d\'abord les stocks'
                  : s.isReceptionList
                      ? 'Démarrer l\'inventaire (${s.rows.length})'
                      : 'Démarrer l\'inventaire (sans liste)'),
            ),
          ),
          TextButton(
            onPressed: () => launchSession(context, type: SessionType.reception, items: const []),
            child: const Text('Inventorier sans liste', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(height: 6),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Approche 2 : inventaire libre

class LibreStartScreen extends StatefulWidget {
  const LibreStartScreen({super.key});
  @override
  State<LibreStartScreen> createState() => _LibreStartScreenState();
}

class _LibreStartScreenState extends State<LibreStartScreen> with StocksFetcher {
  @override
  void initState() {
    super.initState();
    if (!initFromStore() && !kOptique) fetchStocks('INVENTAIRE');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inventaire libre')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              StocksCard(
                snapshot: snapshot,
                loading: loadingStocks,
                error: stocksError,
                fetchLabel: 'Récupérer les stocks du LGO',
                maxMinutes: 30,
                onFetch: () => fetchStocks('INVENTAIRE'),
                onPhoto: photoStocks,
              ),
              const SizedBox(height: 14),
              const Text(
                'Pas de liste imposée : scannez les boîtes que vous souhaitez inventorier. '
                'Le stock théorique de chaque produit scanné est repris des stocks du LGO récupérés ci-dessus.',
                style: TextStyle(color: C.muted),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: FilledButton(
              onPressed: () => launchSession(context, type: SessionType.libre, items: const [], snapshot: snapshot),
              child: Text(snapshot == null ? 'Démarrer sans stocks du LGO' : 'Démarrer l\'inventaire libre'),
            ),
          ),
        ]),
      ),
    );
  }
}
