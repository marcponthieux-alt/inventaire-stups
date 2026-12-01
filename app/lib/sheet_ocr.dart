import 'dart:ui';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'codes.dart';

class SheetLine {
  final String cip;
  int? stock;
  SheetLine(this.cip, this.stock);
}

class _Tok {
  final String text;
  final Rect box;
  _Tok(this.text, this.box);
}

/// Lit la photo de la feuille A4 (hors ligne) et en extrait les couples CIP / stock.
/// Le CIP (13 chiffres, commence par 3400, clé valide) sert d'ancrage ;
/// le stock est le nombre situé juste à sa droite sur la même ligne.
Future<List<SheetLine>> readSheet(String imagePath) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final rt = await recognizer.processImage(InputImage.fromFilePath(imagePath));
    final toks = <_Tok>[];
    for (final b in rt.blocks) {
      for (final l in b.lines) {
        for (final e in l.elements) {
          toks.add(_Tok(e.text, e.boundingBox));
        }
      }
    }
    return parseTokens(toks.map((t) => (t.text, t.box)).toList());
  } finally {
    await recognizer.close();
  }
}

String _digits(String s) => s
    .replaceAll(RegExp(r'[oOQD]'), '0')
    .replaceAll(RegExp(r'[Il|!]'), '1')
    .replaceAll(RegExp(r'[^0-9]'), '');

bool _mostlyDigits(String s) {
  final d = s.replaceAll(RegExp(r'[^0-9]'), '').length;
  return s.isNotEmpty && d / s.length >= 0.7;
}

List<SheetLine> parseTokens(List<(String, Rect)> raw) {
  final toks = raw.map((r) => _Tok(r.$1.trim(), r.$2)).where((t) => t.text.isNotEmpty).toList();
  final out = <SheetLine>[];
  final seen = <String>{};
  for (final t in toks) {
    if (!_mostlyDigits(t.text)) continue;
    final d = _digits(t.text);
    if (d.length < 13 || d.length > 18 || !d.startsWith('3400')) continue;
    final cip = d.substring(0, 13);
    if (!isValidEan13(cip) || seen.contains(cip)) continue;
    seen.add(cip);
    int? stock;
    if (d.length > 13 && d.length <= 17) {
      stock = int.tryParse(d.substring(13)); // CIP et stock collés par l'OCR
    }
    if (stock == null) {
      final cy = t.box.center.dy;
      final tol = t.box.height * 0.9;
      final row = toks
          .where((o) => !identical(o, t) && (o.box.center.dy - cy).abs() <= tol && o.box.left >= t.box.right - 4)
          .toList()
        ..sort((a, b) => a.box.left.compareTo(b.box.left));
      // Feuille « Inventaire » : la quantité en unités est l'entier juste avant le premier prix (nombre décimal).
      final firstDec = row.indexWhere((o) => RegExp(r'^\d+,\d+$').hasMatch(o.text.trim()));
      if (firstDec > 0) {
        for (var k = firstDec - 1; k >= 0; k--) {
          if (RegExp(r'^\d{1,5}$').hasMatch(row[k].text.trim())) {
            stock = int.tryParse(row[k].text.trim());
            break;
          }
        }
      } else {
        // Feuille « Stupéfiants réceptionnés » : le stock est le premier nombre à droite du CIP.
        for (final o in row) {
          final od = _digits(o.text);
          if (_mostlyDigits(o.text) && od.isNotEmpty && od.length <= 5) {
            stock = int.tryParse(od);
            break;
          }
        }
      }
    }
    out.add(SheetLine(cip, stock));
  }
  return out;
}
