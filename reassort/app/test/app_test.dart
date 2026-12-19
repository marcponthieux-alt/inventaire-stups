import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter_test/flutter_test.dart';
import 'package:reassort_tiroirs/codes.dart';
import 'package:reassort_tiroirs/csv_import.dart';
import 'package:reassort_tiroirs/douchette.dart';
import 'package:reassort_tiroirs/qr_view.dart';

void main() {
  test('tiroirs 1-2-3 : 63 lignes -> 50 références, 20 ROBOT, 30 PHARMA', () {
    final list = parseTiroirCsv(File('assets/tiroirs_1_2_3.csv').readAsBytesSync());
    expect(list.length, 50);
    expect(list.where((r) => r.depot == 'ROBOT').length, 20);
    expect(list.where((r) => r.depot == 'PHARMA').length, 30);
    expect(list.first.cip, '3400934423079');
    expect(list.first.depot, 'ROBOT');
    expect(list.every((r) => r.zone == null), true); // fichier sans colonne Zone
    expect(list.firstWhere((r) => r.cip == '3400935766052').famille, true);
    expect(list.where((r) => r.famille == true).length, 12);
    final exp = Uint8List.fromList(utf8.encode(exportRefsCsv([const RefExport('3400934423079', 'ADRIGYL', 8, 'ROBOT', 'C1H', true)])));
    expect(isRefsExport(exp), true);
    final back = parseRefsExport(exp)['3400934423079']!;
    expect([back.max, back.depot, back.zone, back.famille], [8, 'ROBOT', 'C1H', true]);
    expect(utf8.decode(exp).contains('3400934423079;ADRIGYL;8;ROBOT;C1H;oui'), true);
    // doublon PHARMACIE + RESERVE -> PHARMA, une seule ligne
    expect(list.where((r) => r.cip == '3400934312908').length, 1);
    expect(list.firstWhere((r) => r.cip == '3400934312908').depot, 'PHARMA');
  });

  test('import multi-zone : colonne Zone repérée dans l\'en-tête', () {
    final csv = 'Code produit;Désignation;Stock total;Dépôt;Zone;\n'
        '3400000000001;PRODUIT A;1;ROBOT;c1h;\n3400000000002;PRODUIT B;1;PHARMACIE;C2B;\n3400000000003;PRODUIT C;1;ROBOT;;\n';
    final l = parseTiroirCsv(Uint8List.fromList(utf8.encode(csv)));
    expect(l.map((r) => r.zone).toList(), ['C1H', 'C2B', null]);
  });

  test('doublon avec un dépôt ROBOT -> ROBOT', () {
    final csv = 'Code produit;Désignation;Stock total;Dépôt;\n'
        '3400000000001;PRODUIT A;1;PHARMACIE;\n3400000000001;PRODUIT A;1;ROBOT;\n3400000000002;PRODUIT B;1;RESERVE;\n';
    final l = parseTiroirCsv(Uint8List.fromList(utf8.encode(csv)));
    expect(l.length, 2);
    expect(l[0].depot, 'ROBOT');
    expect(l[1].depot, 'PHARMA');
  });

  test('texte du code : CIP, Entrée, quantité, Entrée ; 10 références par code', () {
    expect(orderText([('3400934423079', 5, false), ('3400930090718', 12, true)]), '3400934423079\r5\r3400930090718\r12\r');
    final c = chunksOf(List.generate(23, (i) => i));
    expect(c.map((x) => x.length).toList(), [10, 10, 3]);
    final all = [for (var i = 0; i < 10; i++) ('340000000000$i', i + 1, i.isOdd)];
    expect(orderText([('3400934423079', 5, false), ('3400930090718', 12, true)], lgpi: true), '3400934423079\r\x0F5\r3400930090718\r\x0F\r\x0F12\r');
    final text = orderText(all, lgpi: true);
    final svg = qrSvg(text);
    Directory('build').createSync(recursive: true);
    File('build/qr_codes.json').writeAsStringSync(jsonEncode([
      {'text': text, 'svg': svg},
      {'text': text, 'svg': bw.Barcode.dataMatrix().toSvg(text, width: 300, height: 300)},
      for (final r in [...sequenceDelai('03'), ...sequenceDelai('01')])
        {'text': r.texte, 'svg': r.dataMatrix ? bw.Barcode.dataMatrix().toSvg(r.texte, width: 300, height: 300) : code128Svg(r.texte)},
    ]));
  });

  test('codes de réglage douchette : séquence et Code 128', () {
    final s = sequenceDelai('03');
    expect(s.map((e) => e.texte).toList(), ['00000\r', '0287\r', '0\r', '3\r', '00000\r']);
    expect(s[1].dataMatrix, true);
    expect(sequenceDelai('01')[3].texte, '1\r');
    expect(sequenceHoneywell(1000, 500).map((e) => e.texte.substring(1)).toList(), ['DLY_XX0D.', 'DLYCRX200.', 'DLYFNC100.']);
    expect(code128A(sequenceHoneywell(1000, 500)[1].texte).length, 11 * 13 + 13);
    // '0\r' : départ A (103) + '0' (16) + Entrée (77) + clé (103+16+2*77 = 273 -> 273 % 103 = 67)
    final m = code128A('0\r');
    expect(m.length, 11 * 4 + 13);
  });
}
