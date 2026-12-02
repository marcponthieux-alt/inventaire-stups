import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../codes.dart';
import '../ui.dart';

/// Résultat d'un scan : un code de boîte, un texte brut (QR), ou une demande de saisie manuelle.
class ScanOutcome {
  final BoxCode? box;
  final String? raw;
  final bool manual;
  const ScanOutcome({this.box, this.raw, this.manual = false});
}

class ScanScreen extends StatefulWidget {
  final bool qrMode;
  final String title;
  const ScanScreen({super.key, this.qrMode = false, this.title = 'Scanner la boîte'});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  MobileScannerController? _ctrl;
  bool _done = false;
  String? _hint;

  // ML Kit ne lit pas les codes blancs sur fond noir : on alterne image normale / image inversée.
  bool _inverted = false;
  bool _auto = true;
  bool _switching = false;
  Timer? _alt;
  int _gen = 0;

  MobileScannerController _make() => MobileScannerController(
        formats: widget.qrMode
            ? const [BarcodeFormat.qrCode]
            : const [BarcodeFormat.dataMatrix, BarcodeFormat.ean13],
        invertImage: _inverted,
      );

  @override
  void initState() {
    super.initState();
    _ctrl = _make();
    if (!widget.qrMode) {
      _alt = Timer.periodic(const Duration(milliseconds: 2800), (_) {
        if (_auto && !_done && !_switching) _setInverted(!_inverted);
      });
    }
  }

  Future<void> _setInverted(bool v) async {
    if (_switching || _done || v == _inverted) return;
    _switching = true;
    final old = _ctrl;
    setState(() => _ctrl = null);
    try {
      await old?.dispose();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _inverted = v;
      _gen++;
      _ctrl = _make();
    });
    _switching = false;
  }

  @override
  void dispose() {
    _alt?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      if (widget.qrMode) {
        _done = true;
        Navigator.pop(context, ScanOutcome(raw: raw));
        return;
      }
      final code = parseBoxCode(raw);
      if (code != null) {
        _done = true;
        Navigator.pop(context, ScanOutcome(box: code));
        return;
      }
      setState(() => _hint = 'Code non reconnu comme une boîte de médicament');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Lampe',
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _ctrl?.toggleTorch(),
          ),
        ],
      ),
      body: Stack(children: [
        if (_ctrl != null)
          MobileScanner(key: ValueKey(_gen), controller: _ctrl, onDetect: _onDetect)
        else
          const ColoredBox(color: Colors.black, child: SizedBox.expand()),
        Center(
          child: Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 3),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
              child: Text(
                _hint ??
                    (widget.qrMode
                        ? 'Visez le QR code affiché sur le PC (onglet Réglages)'
                        : 'Visez le DataMatrix sur la tranche de la boîte'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            if (!widget.qrMode) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                ChoiceChip(
                  label: const Text('Auto'),
                  selected: _auto,
                  onSelected: (_) => setState(() => _auto = true),
                ),
                ChoiceChip(
                  label: const Text('Fond blanc'),
                  selected: !_auto && !_inverted,
                  onSelected: (_) {
                    setState(() => _auto = false);
                    _setInverted(false);
                  },
                ),
                ChoiceChip(
                  label: const Text('Fond noir'),
                  selected: !_auto && _inverted,
                  onSelected: (_) {
                    setState(() => _auto = false);
                    _setInverted(true);
                  },
                ),
              ]),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: C.ink),
                onPressed: () {
                  _done = true;
                  Navigator.pop(context, const ScanOutcome(manual: true));
                },
                icon: const Icon(Icons.search),
                label: const Text('Chercher par nom / saisir le CIP'),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}
