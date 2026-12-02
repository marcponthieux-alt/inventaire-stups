import 'package:flutter/material.dart';

import '../sync.dart';
import '../ui.dart';
import 'scan_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _url = TextEditingController(text: Prefs.serverUrl);
  String? _status;
  bool _testing = false;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = null;
    });
    final ok = await SyncService.test(_url.text);
    if (ok) {
      await Prefs.setServerUrl(_url.text);
      _url.text = Prefs.serverUrl;
      final r = await SyncService.run();
      _status = 'Connecté au PC. ${r.message}';
    } else {
      _status = 'PC injoignable. Vérifiez l\'adresse, le Wi-Fi et que le serveur est lancé sur le PC.';
    }
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _scanQr() async {
    final out = await Navigator.push<ScanOutcome>(
      context,
      MaterialPageRoute(builder: (_) => const ScanScreen(qrMode: true, title: 'QR code du PC')),
    );
    if (out?.raw == null) return;
    _url.text = out!.raw!;
    await _test();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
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
        OutlinedButton(
          onPressed: _testing ? null : _test,
          child: Text(_testing ? 'Test en cours…' : 'Tester et enregistrer'),
        ),
        if (_status != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_status!)),
        const SizedBox(height: 28),
        Text('Identifiant du téléphone : ${Prefs.device}', style: const TextStyle(color: C.muted, fontSize: 12)),
        const Text('Version 1.3.3', style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 16),
        const BrandMark(size: 15),
      ]),
    );
  }
}
