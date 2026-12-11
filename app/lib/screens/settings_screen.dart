import 'package:flutter/material.dart';

import '../config.dart';
import '../sync.dart';
import 'optical_screens.dart';
import '../ui.dart';
import 'scan_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _url = TextEditingController(text: Prefs.serverUrl);
  final _tok = TextEditingController(text: Prefs.token);
  String? _status;
  bool _testing = false;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = null;
    });
    final err = await SyncService.test(_url.text, _tok.text);
    if (err == null) {
      await Prefs.setServerUrl(_url.text);
      await Prefs.setToken(_tok.text);
      _url.text = Prefs.serverUrl;
      _tok.text = Prefs.token;
      final r = await SyncService.run();
      _status = 'Connecté au PC. ${r.message}';
    } else {
      _status = err;
    }
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _scanQr() async {
    final out = await Navigator.push<ScanOutcome>(
      context,
      MaterialPageRoute(builder: (_) => const ScanScreen(qrMode: true, title: 'QR code du PC')),
    );
    if (out?.raw == null) return;
    // QR d'appairage du PC : « http://192.168.1.20:8765|CODE-DU-PC »
    final parts = out!.raw!.split('|');
    _url.text = parts.first.trim();
    if (parts.length > 1) _tok.text = parts[1].trim();
    await _test();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (kOptique) ...[
          const Text('Version optique', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Aucune connexion réseau. Les stocks du LGO sont lus sur l\'écran du PC (QR codes). '
              'En fin d\'inventaire, le téléphone affiche les codes à scanner dans LGPI.',
              style: TextStyle(color: C.muted)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Transmettre aussi les inventaires au PC', style: TextStyle(fontSize: 14)),
            subtitle: const Text('Historique, export LGO et écarts sur le PC. Désactivé par défaut.', style: TextStyle(fontSize: 12)),
            value: Prefs.pcTransfer,
            onChanged: (v) async {
              await Prefs.setPcTransfer(v);
              setState(() {});
            },
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.sync, size: 18, color: C.muted),
              label: const Text('Mettre à jour les références (PC)', style: TextStyle(color: C.muted, fontSize: 13)),
              onPressed: () async {
                final n = await Navigator.push<Object>(
                    context, MaterialPageRoute(builder: (_) => const OpticalReceiveScreen(accept: {'REFS'})));
                if (n is int && context.mounted) toast(context, '$n référence(s) mises à jour');
              },
            ),
          ),
          const Text('À n\'utiliser qu\'après une modification des références sur le PC.',
              style: TextStyle(color: C.muted, fontSize: 12)),
        ] else ...[
        const Text('Serveur (PC de l\'officine)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text('Sur le PC, onglet Réglages de la page de consultation : scannez le QR code ou recopiez l\'adresse.',
            style: TextStyle(color: C.muted)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _scanQr, icon: const Icon(Icons.qr_code), label: const Text('Scanner le QR code du PC')),
        const SizedBox(height: 12),
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'Adresse du PC', hintText: 'ex. 192.168.1.20:8765'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _tok,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Code d\'appairage', hintText: 'ex. K7QM-2XR9-4TPA'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _testing ? null : _test,
          child: Text(_testing ? 'Test en cours…' : 'Tester et enregistrer'),
        ),
        if (_status != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_status!)),
        ],
        const SizedBox(height: 28),
        Text('Identifiant du téléphone : ${Prefs.device}', style: const TextStyle(color: C.muted, fontSize: 12)),
        Text('Version 1.10.0${kOptique ? ' · optique' : ''}', style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 16),
        const BrandMark(size: 15),
      ]),
    );
  }
}
