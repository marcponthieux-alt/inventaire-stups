import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../ui.dart';

/// Saisie des stocks théoriques : dénomination en grand, code-barres à scanner
/// avec la douchette du PC, saisie en bas, glisser pour passer à la suivante.
class TheoScreen extends StatefulWidget {
  final List<SessionItem> items;
  const TheoScreen({super.key, required this.items});

  @override
  State<TheoScreen> createState() => _TheoScreenState();
}

class _TheoScreenState extends State<TheoScreen> {
  final _pc = PageController();
  late final List<TextEditingController> _ctrls;
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    _ctrls = widget.items.map((i) => TextEditingController(text: i.theo?.toString() ?? '')).toList();
  }

  void _go(int i) {
    FocusScope.of(context).unfocus();
    _pc.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  void _finish() {
    for (var i = 0; i < widget.items.length; i++) {
      widget.items[i].theo = int.tryParse(_ctrls[i].text.trim());
    }
    final missing = widget.items.where((i) => i.theo == null).length;
    if (missing > 0) {
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('$missing stock(s) théorique(s) non saisi(s)'),
          content: const Text('Ces références seront inventoriées sans comparaison.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Compléter')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lancer quand même')),
          ],
        ),
      ).then((go) {
        if (go == true && mounted) Navigator.pop(context, true);
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final last = _idx == n - 1;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text('Stock théorique · ${_idx + 1} / $n', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView.builder(
              controller: _pc,
              itemCount: n,
              onPageChanged: (i) => setState(() => _idx = i),
              itemBuilder: (_, i) {
                final it = widget.items[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(children: [
                    Expanded(
                      flex: 3,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width - 32),
                            child: Text(it.name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.1)),
                          ),
                        ),
                      ),
                    ),
                    Ean13View(it.cip),
                    const SizedBox(height: 6),
                    const Text('Luminosité au maximum · scannez avec la douchette du PC',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: C.muted)),
                    const Spacer(flex: 1),
                    TextField(
                      controller: _ctrls[i],
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: i == n - 1 ? TextInputAction.done : TextInputAction.next,
                      onSubmitted: (_) => i == n - 1 ? _finish() : _go(i + 1),
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                      decoration: const InputDecoration(
                        labelText: 'Stock théorique lu sur le logiciel',
                        suffixText: 'unités',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ]),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              SizedBox(
                width: 110,
                child: OutlinedButton(onPressed: _idx == 0 ? null : () => _go(_idx - 1), child: const Text('‹ Préc.')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: last ? FilledButton.styleFrom(backgroundColor: C.ok) : null,
                  onPressed: last ? _finish : () => _go(_idx + 1),
                  child: Text(last ? 'Lancer l\'inventaire' : 'Suivante ›'),
                ),
              ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Ou glissez l\'écran vers la gauche', style: TextStyle(fontSize: 12, color: C.muted)),
          ),
        ]),
      ),
    );
  }
}
