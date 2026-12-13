import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// Octets transmis à la douchette : un octet par caractère (latin-1), pour que le caractère 0x87
/// (touche Fin Honeywell) ne soit pas remplacé par deux octets UTF-8.
Uint8List payload(String text) => Uint8List.fromList(latin1.encode(text));

QrImage buildQr(String text) =>
    QrImage(QrCode.fromUint8List(data: payload(text), errorCorrectLevel: QrErrorCorrectLevel.M));

/// Même QR code en SVG (utilisé par le test qui le fait relire par un décodeur).
String qrSvg(String text) {
  final q = buildQr(text);
  final n = q.moduleCount;
  const quiet = 4;
  final b = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n + 2 * quiet} ${n + 2 * quiet}"><path d="');
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      if (q.isDark(r, c)) b.write('M${c + quiet} ${r + quiet}h1v1h-1z');
    }
  }
  b.write('"/></svg>');
  return b.toString();
}

class QrWidget extends StatelessWidget {
  final String text;
  final double size;
  const QrWidget({super.key, required this.text, this.size = 300});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _QrPainter(buildQr(text)));
}

class _QrPainter extends CustomPainter {
  final QrImage q;
  _QrPainter(this.q);

  @override
  void paint(Canvas canvas, Size size) {
    final n = q.moduleCount;
    const quiet = 4;
    final cell = size.width / (n + 2 * quiet);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final paint = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (q.isDark(r, c)) {
          canvas.drawRect(Rect.fromLTWH((c + quiet) * cell, (r + quiet) * cell, cell + 0.5, cell + 0.5), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => false;
}
