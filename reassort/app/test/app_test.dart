import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter_test/flutter_test.dart';
import 'package:reassort_tiroirs/codes.dart';
import 'package:reassort_tiroirs/csv_import.dart';

void main() {
  test('tiroirs 1-2-3 : 63 lignes -> 50 références, 20 ROBOT, 30 PHARMA', () {
    final list = parseTiroirCsv(File('assets/tiroirs_1_2_3.csv').readAsBytesSync());
    expect(list.length, 50);
    expect(list.where((r) => r.depot == 'ROBOT').length, 20);
    expect(list.where((r) => r.depot == 'PHARMA').length, 30);
    expect(list.first.cip, '3400934423079');
    expect(list.first.depot, 'ROBOT');
    expect(list.first.famille, false); // null
    expect(list.firstWhere((r) => r.cip == '3400935766052').famille, true);
    expect(list.where((r) => r.famille).length, 12);
    expect(parseMaxCsv(Uint8List.fromList(utf8.encode(exportMaxCsv({'3400934423079': 8})))), {'3400934423079': 8});
    // doublon PHARMACIE + RESERVE -> PHARMA, une seule ligne
    expect(list.where((r) => r.cip == '3400934312908').length, 1);
    expect(list.firstWhere((r) => r.cip == '3400934312908').depot, 'PHARMA');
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
    expect(orderText([('3400934423079', 5, false), ('3400930090718', 12, true)]), '3400934423079\r\u00875\r3400930090718\r\u0087\u008712\r');
    final c = chunksOf(List.generate(23, (i) => i));
    expect(c.map((x) => x.length).toList(), [10, 10, 3]);
    final all = [for (var i = 0; i < 10; i++) ('340000000000$i', i + 1, i.isOdd)];
    final text = orderText(all);
    final svg = bw.Barcode.qrCode().toSvg(text, width: 300, height: 300);
    Directory('build').createSync(recursive: true);
    File('build/qr_codes.json').writeAsStringSync(jsonEncode([{'text': text, 'svg': svg}]));
  });
}
