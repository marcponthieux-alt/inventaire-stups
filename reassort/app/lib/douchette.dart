// Codes de réglage de la douchette Datalogic Magellan 1500i, relevés dans le « Product Reference Guide »
// (clavier numérique de l'annexe C, Enter/Exit Programming Mode, USB Keyboard Intercharacter Delay).
// Contenus lus par un décodeur : chiffre + Entrée (Code 128), '00000' + Entrée (Code 128),
// '0287' + Entrée (DataMatrix).

/// Motifs Code 128 (valeurs 0 à 105, 1 = barre, 0 = espace).
const List<String> _patterns = [
  '11011001100',
  '11001101100',
  '11001100110',
  '10010011000',
  '10010001100',
  '10001001100',
  '10011001000',
  '10011000100',
  '10001100100',
  '11001001000',
  '11001000100',
  '11000100100',
  '10110011100',
  '10011011100',
  '10011001110',
  '10111001100',
  '10011101100',
  '10011100110',
  '11001110010',
  '11001011100',
  '11001001110',
  '11011100100',
  '11001110100',
  '11101101110',
  '11101001100',
  '11100101100',
  '11100100110',
  '11101100100',
  '11100110100',
  '11100110010',
  '11011011000',
  '11011000110',
  '11000110110',
  '10100011000',
  '10001011000',
  '10001000110',
  '10110001000',
  '10001101000',
  '10001100010',
  '11010001000',
  '11000101000',
  '11000100010',
  '10110111000',
  '10110001110',
  '10001101110',
  '10111011000',
  '10111000110',
  '10001110110',
  '11101110110',
  '11010001110',
  '11000101110',
  '11011101000',
  '11011100010',
  '11011101110',
  '11101011000',
  '11101000110',
  '11100010110',
  '11101101000',
  '11101100010',
  '11100011010',
  '11101111010',
  '11001000010',
  '11110001010',
  '10100110000',
  '10100001100',
  '10010110000',
  '10010000110',
  '10000101100',
  '10000100110',
  '10110010000',
  '10110000100',
  '10011010000',
  '10011000010',
  '10000110100',
  '10000110010',
  '11000010010',
  '11001010000',
  '11110111010',
  '11000010100',
  '10001111010',
  '10100111100',
  '10010111100',
  '10010011110',
  '10111100100',
  '10011110100',
  '10011110010',
  '11110100100',
  '11110010100',
  '11110010010',
  '11011011110',
  '11011110110',
  '11110110110',
  '10101111000',
  '10100011110',
  '10001011110',
  '10111101000',
  '10111100010',
  '11110101000',
  '11110100010',
  '10111011110',
  '10111101110',
  '11101011110',
  '11110101110',
  '11010000100',
  '11010010000',
  '11010011100',
];
const String _stop = '1100011101011';

/// Code 128 jeu A uniquement (caractères 0 à 95 : chiffres, lettres majuscules et touches de contrôle comme Entrée).
/// Retourne les modules (true = barre).
List<bool> code128A(String text) {
  // jeu B (départ 104) s'il n'y a pas de caractère de contrôle : même code que les guides Honeywell ; sinon jeu A (103)
  final values = <int>[text.codeUnits.any((u) => u < 32) ? 103 : 104];
  for (final u in text.codeUnits) {
    if (u == kFnc3) { values.add(96); continue; } // FNC3 : code de menu Honeywell
    if (u > 95) throw ArgumentError('caractère hors jeu A : $u');
    values.add(u < 32 ? u + 64 : u - 32);
  }
  var sum = values[0];
  for (var i = 1; i < values.length; i++) {
    sum += values[i] * i;
  }
  values.add(sum % 103);
  final b = StringBuffer();
  for (final v in values) {
    b.write(_patterns[v]);
  }
  b.write(_stop);
  return [for (final ch in b.toString().split('')) ch == '1'];
}

/// Le même code en SVG (test de relecture par un décodeur). 2 unités par module, 10 modules de marge.
String code128Svg(String text) {
  final m = code128A(text);
  const q = 10, u = 2;
  final w = (m.length + 2 * q) * u;
  final s = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $w 80"><path d="');
  var i = 0;
  while (i < m.length) {
    if (!m[i]) { i++; continue; }
    var j = i;
    while (j < m.length && m[j]) { j++; }
    s.write('M${(q + i) * u} 0h${(j - i) * u}v80h-${(j - i) * u}z');
    i = j;
  }
  s.write('"/></svg>');
  return s.toString();
}

/// Une étape de réglage : un code à scanner.
class Reglage {
  final String titre;
  final String texte; // contenu du code
  final bool dataMatrix;
  const Reglage(this.titre, this.texte, {this.dataMatrix = false});
}

/// Séquence à scanner pour fixer le délai entre caractères (deux chiffres, de 00 à 99, par pas de 10 ms ; usine : 01).
List<Reglage> sequenceDelai(String deux) {
  assert(RegExp(r'^\d\d$').hasMatch(deux));
  return [
    const Reglage('Entrer dans le mode réglage', '00000\r'),
    const Reglage('Régler le délai entre caractères', '0287\r', dataMatrix: true),
    Reglage('Premier chiffre : ${deux[0]}', '${deux[0]}\r'),
    Reglage('Deuxième chiffre : ${deux[1]}', '${deux[1]}\r'),
    const Reglage('Sortir du mode réglage (enregistre)', '00000\r'),
  ];
}

/// Caractère réservé qui représente FNC3 dans le texte d'un code (codes de menu Honeywell).
const int kFnc3 = 0xF3;
final String _f3 = String.fromCharCode(kFnc3);

/// Douchette Honeywell 3320g (LGPI). Pauses en pas de 5 ms (0 à 1000 = 5 s).
///  - pause après Entrée (laisse à LGPI le temps d'afficher la bulle d'information après le CIP) ;
///  - pause après chaque touche de commande (Entrée, Échap), pour laisser la bulle se fermer avant la quantité.
List<Reglage> sequenceHoneywell(int msEntree, int msCommande) => [
      Reglage('Pause déclenchée par la touche Entrée', '${_f3}DLY_XX0D.'),
      Reglage('Pause après Entrée : ${msEntree / 1000} s', '${_f3}DLYCRX${msEntree ~/ 5}.'),
      Reglage('Pause après Entrée et Échap : ${msCommande / 1000} s', '${_f3}DLYFNC${msCommande ~/ 5}.'),
    ];

/// Réglage habituel (inventaire stupéfiants dans LGPI) : 0,3 s après Entrée, pas de pause après Échap.
List<Reglage> retablirHoneywell() => [
      Reglage('Pause déclenchée par la touche Entrée', '${_f3}DLY_XX0D.'),
      Reglage('Pause après Entrée : 0.3 s', '${_f3}DLYCRX60.'),
      Reglage('Pas de pause après Échap', '${_f3}DLYFNC0.'),
    ];
