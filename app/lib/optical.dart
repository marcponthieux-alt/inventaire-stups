// Transfert optique (sans réseau) — même format que server/optical.py.
//
// message JSON -> zlib -> grand nombre écrit en chiffres -> trames :
//   7 | version(1) | type(1) | transfert(5) | n°(2) | total(2) | données | contrôle(5)
// type 1 = inventaires (téléphone -> PC, DataMatrix lus à la douchette)
// type 2 = stocks (PC -> téléphone, QR codes lus par la caméra)

import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:math';

const opticalMagic = '7';
const opticalVersion = '1';
const kindInventaires = '1';
const kindStocks = '2';
const _headerLen = 12;

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

String _crc5(String s) => (crc32(ascii.encode(s)) % 100000).toString().padLeft(5, '0');

/// Encode un message en trames de chiffres (tailles équilibrées, au plus [chunk] chiffres de données).
List<String> opticalEncode(Object obj, String kind, {int chunk = 1000, int? transferId}) {
  final raw = ZLibCodec(level: 9).encode(utf8.encode(jsonEncode(obj)));
  var n = BigInt.one; // octet 0x01 en tête pour conserver les zéros initiaux
  for (final b in raw) {
    n = (n << 8) | BigInt.from(b);
  }
  final digits = n.toString();
  final count = max(1, (digits.length + chunk - 1) ~/ chunk);
  if (count > 99) throw StateError('Message trop long pour un transfert optique');
  final size = (digits.length + count - 1) ~/ count;
  final tid = (transferId ?? Random().nextInt(100000)).toString().padLeft(5, '0');
  final frames = <String>[];
  var i = 0;
  for (var start = 0; start < digits.length; start += size) {
    i++;
    final part = digits.substring(start, min(start + size, digits.length));
    final head = '$opticalMagic$opticalVersion$kind$tid${i.toString().padLeft(2, '0')}${count.toString().padLeft(2, '0')}';
    frames.add(head + part + _crc5(head + part));
  }
  return frames;
}

class OpticalFrame {
  final String kind;
  final int transfer;
  final int index;
  final int total;
  final String data;
  OpticalFrame(this.kind, this.transfer, this.index, this.total, this.data);
}

/// Vérifie une trame ; lève [FormatException] avec un message lisible.
OpticalFrame parseOpticalFrame(String text) {
  final t = text.replaceAll(RegExp(r'\D'), '');
  if (t.length < _headerLen + 5 || t[0] != opticalMagic) {
    throw const FormatException('Code non reconnu');
  }
  if (t[1] != opticalVersion) throw const FormatException('Version de code incompatible : mettez à jour l\'application');
  final body = t.substring(0, t.length - 5);
  if (_crc5(body) != t.substring(t.length - 5)) throw const FormatException('Lecture incomplète : visez à nouveau');
  return OpticalFrame(t[2], int.parse(t.substring(3, 8)), int.parse(t.substring(8, 10)), int.parse(t.substring(10, 12)),
      body.substring(_headerLen));
}

Object? opticalDecode(List<String> parts) {
  var hex = BigInt.parse(parts.join()).toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  final bytes = <int>[for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
  if (bytes.isEmpty || bytes.first != 1) throw const FormatException('Données corrompues');
  return jsonDecode(utf8.decode(ZLibCodec().decode(bytes.sublist(1))));
}

/// Rassemble les trames d'un transfert, dans n'importe quel ordre.
class OpticalAssembler {
  final String expectedKind;
  int? transfer;
  int total = 0;
  final Map<int, String> parts = {};
  OpticalAssembler(this.expectedKind);

  /// Retourne le message décodé quand toutes les trames sont arrivées, sinon null.
  Object? add(String text) {
    final f = parseOpticalFrame(text);
    if (f.kind != expectedKind) throw const FormatException('Ce code n\'est pas du bon type pour cet écran');
    if (transfer != f.transfer) {
      transfer = f.transfer;
      total = f.total;
      parts.clear();
    }
    parts[f.index] = f.data;
    if (parts.length == total) return opticalDecode([for (var i = 1; i <= total; i++) parts[i]!]);
    return null;
  }
}
