// Lecture des codes des boîtes : DataMatrix GS1 (tranche) et EAN-13 (CIP13).

class BoxCode {
  final String cip;
  final String lot;
  final String exp; // MM/AAAA
  final String serial;

  const BoxCode({required this.cip, this.lot = '', this.exp = '', this.serial = ''});
}

/// Vérifie la clé de contrôle d'un code EAN-13 / CIP13.
bool isValidEan13(String code) {
  if (!RegExp(r'^\d{13}$').hasMatch(code)) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = code.codeUnitAt(i) - 48;
    sum += i.isEven ? d : d * 3;
  }
  return (10 - sum % 10) % 10 == code.codeUnitAt(12) - 48;
}

/// Interprète le contenu brut d'un code scanné. Retourne null si ce n'est pas un code médicament.
BoxCode? parseBoxCode(String raw) {
  var s = raw.trim();
  for (final prefix in [']d2', ']C1', ']Q3', ']e0']) {
    if (s.startsWith(prefix)) s = s.substring(prefix.length);
  }
  while (s.startsWith('\u001d')) {
    s = s.substring(1);
  }

  // Code-barres linéaire EAN-13 (CIP13)
  if (RegExp(r'^\d{13}$').hasMatch(s)) {
    return isValidEan13(s) ? BoxCode(cip: s) : null;
  }

  // DataMatrix GS1 : (01) GTIN, (17) péremption, (10) lot, (21) n° de série...
  if (!s.startsWith('01')) return null;
  String gtin = '', lot = '', exp = '', serial = '';
  var i = 0;
  const gs = '\u001d';
  String readVar() {
    final end = s.indexOf(gs, i);
    final v = end < 0 ? s.substring(i) : s.substring(i, end);
    i = end < 0 ? s.length : end + 1;
    return v;
  }

  String readFixed(int n) {
    final end = (i + n).clamp(0, s.length);
    final v = s.substring(i, end);
    i = end;
    if (i < s.length && s[i] == gs) i++;
    return v;
  }

  var guard = 0;
  while (i < s.length - 1 && guard++ < 20) {
    final ai = s.substring(i, i + 2);
    i += 2;
    switch (ai) {
      case '01':
        gtin = readFixed(14);
      case '17':
        {
          final v = readFixed(6);
          if (v.length == 6) exp = '${v.substring(2, 4)}/20${v.substring(0, 2)}';
        }
      case '11':
      case '15':
        readFixed(6);
      case '10':
        lot = readVar();
      case '21':
        serial = readVar();
      default:
        // AI à 3 ou 4 chiffres (ex. 710-714 codes nationaux) : on ignore jusqu'au séparateur
        if (ai.startsWith('7') || ai.startsWith('24') || ai.startsWith('9')) {
          readVar();
        } else {
          i = s.length;
        }
    }
  }
  if (gtin.length != 14) return null;
  final cip = gtin.startsWith('0') ? gtin.substring(1) : gtin;
  return BoxCode(cip: cip, lot: lot, exp: exp, serial: serial);
}

/// Motif EAN-13 (95 modules) : '1' = barre noire.
String ean13Pattern(String code) {
  const l = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
  const g = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
  const r = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];
  const parity = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];
  final d = code.split('').map(int.parse).toList();
  final b = StringBuffer('101');
  for (var i = 1; i <= 6; i++) {
    b.write(parity[d[0]][i - 1] == 'L' ? l[d[i]] : g[d[i]]);
  }
  b.write('01010');
  for (var i = 7; i <= 12; i++) {
    b.write(r[d[i]]);
  }
  b.write('101');
  return b.toString();
}
