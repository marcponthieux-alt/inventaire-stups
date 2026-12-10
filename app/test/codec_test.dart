import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:inventaire_stups/lgpi.dart';
import 'package:inventaire_stups/models.dart';
import 'package:inventaire_stups/optical.dart';

void main() {
  test('décode les trames produites par le PC (Python)', () {
    final fx = jsonDecode(File('test/fixtures/python_frames.json').readAsStringSync()) as Map<String, dynamic>;
    final asm = OpticalAssembler(kindStocks);
    Object? msg;
    final frames = (fx['frames'] as List).cast<String>().reversed.toList(); // ordre quelconque
    for (final f in [...frames, frames.first]) {
      msg = asm.add(f) ?? msg;
    }
    expect(msg, equals(fx['obj']));
  });

  test('aller-retour Dart et trame corrompue refusée', () {
    final obj = {
      'v': 1,
      's': [
        {'i': 'abc', 'y': 'LIBRE', 'c': 'Léa Mo.', 'l': [['30233337', 70, 71, 3, 0, 'boîte abîmée']]}
      ]
    };
    final frames = opticalEncode(obj, kindInventaires, chunk: 50, transferId: 777);
    expect(frames.length, greaterThan(1));
    expect(frames.every((f) => RegExp(r'^\d+$').hasMatch(f)), isTrue);
    final asm = OpticalAssembler(kindInventaires);
    Object? msg;
    for (final f in frames) {
      msg = asm.add(f) ?? msg;
    }
    expect(msg, equals(obj));
    final bad = frames.first.replaceRange(20, 21, frames.first[20] == '1' ? '2' : '1');
    expect(() => parseOpticalFrame(bad), throwsFormatException);
    // trames pour la vérification par Python (étape suivante de la CI)
    Directory('build').createSync(recursive: true);
    File('build/dart_frames.json').writeAsStringSync(jsonEncode({'obj': obj, 'frames': frames}));
  });

  test('codes LGPI : conformes seulement, CIP ⏎ quantité ⏎⏎⏎', () {
    CountRecord r(String cip, int total, String res) => CountRecord(
        id: cip, sessionId: 's', sessionType: 'LIBRE', countedAt: '2026-12-10T09:00:00', collaborator: 'x', cip: cip,
        name: 'P$cip', unitsPerBox: 14, theo: total, boxes: 0, units: total, total: total, result: res);
    final rows = [
      for (var i = 0; i < 23; i++) r('34009${(30000000 + i).toString().padLeft(8, '0')}', 10 + i * 7, Result.conforme),
      r('3400934951374', 156, Result.ecart),
      r('3400934990007', 146, Result.sansTheo),
    ];
    final chunks = lgpiChunks(rows);
    expect(chunks.map((c) => c.length).toList(), equals([10, 10, 3]));
    expect(chunks.expand((c) => c).every((c) => c.result == Result.conforme), isTrue);
    final t = lgpiText(chunks.first);
    expect(t.startsWith('3400930000000\r10\r\r\r3400930000001\r17\r\r\r'), isTrue);
    // symboles pour la vérification par Python (lecture réelle du DataMatrix produit)
    Directory('build').createSync(recursive: true);
    File('build/lgpi_codes.json').writeAsStringSync(jsonEncode([
      for (final c in chunks)
        {'text': lgpiText(c), 'svg': bw.Barcode.dataMatrix().toSvg(lgpiText(c), width: 300, height: 300, drawText: false)}
    ]));
  });
}
