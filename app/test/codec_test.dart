import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
}
