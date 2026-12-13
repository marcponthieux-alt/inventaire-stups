import 'dart:convert';
import 'dart:typed_data';

/// Une référence extraite d'un fichier tiroir.csv (CIP, désignation, dépôt).
class ImportedRef {
  final String cip;
  final String name;
  final String depot; // 'ROBOT' ou 'PHARMA'
  final bool famille; // colonne « Famille substituable » renseignée (autre que null)
  const ImportedRef(this.cip, this.name, this.depot, [this.famille = false]);
}

String decodeCsv(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } catch (_) {
    // export LGO en Windows-1252 : latin1 convient pour les accents
    return latin1.decode(bytes);
  }
}

/// Extrait CIP, désignation et dépôt, supprime les doublons (ordre d'apparition conservé).
/// Un CIP présent dans plusieurs dépôts : ROBOT si l'un d'eux est ROBOT, sinon PHARMA.
/// Un CIP unique avec un dépôt autre que ROBOT : PHARMA.
List<ImportedRef> parseTiroirCsv(Uint8List bytes) {
  final text = decodeCsv(bytes).replaceAll('�', '');
  final lines = text.split(RegExp(r'\r?\n'));
  final names = <String, String>{};
  final robot = <String, bool>{};
  final fam = <String, bool>{};
  final order = <String>[];
  final digits = RegExp(r'^\d{8,14}$');
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final sep = line.contains(';') ? ';' : ',';
    final c = line.split(sep);
    if (c.length < 4) continue;
    final cip = c[0].trim();
    if (!digits.hasMatch(cip)) continue; // en-tête ou ligne vide
    final name = c[1].trim().replaceAll(RegExp(r'\s+'), ' ');
    final dep = c[3].trim().toUpperCase();
    if (!names.containsKey(cip)) {
      names[cip] = name;
      robot[cip] = false;
      fam[cip] = false;
      order.add(cip);
    }
    if (dep == 'ROBOT') robot[cip] = true;
    if (c.length > 4) {
      final f = c[4].trim();
      if (f.isNotEmpty && f.toLowerCase() != 'null') fam[cip] = true;
    }
  }
  return [for (final k in order) ImportedRef(k, names[k]!, robot[k]! ? 'ROBOT' : 'PHARMA', fam[k]!)];
}

/// Fichier « CIP;Max » (export des maxima) : retourne CIP -> maximum.
Map<String, int> parseMaxCsv(Uint8List bytes) {
  final out = <String, int>{};
  for (final line in decodeCsv(bytes).split(RegExp(r'\r?\n'))) {
    final c = line.split(';');
    if (c.length < 2) continue;
    final cip = c[0].trim();
    final m = int.tryParse(c[1].trim());
    if (RegExp(r'^\d{8,14}$').hasMatch(cip) && m != null && m > 0) out[cip] = m;
  }
  return out;
}

String exportMaxCsv(Map<String, int> maxima) {
  final b = StringBuffer('CIP;Max\r\n');
  maxima.forEach((cip, m) => b.write('$cip;$m\r\n'));
  return b.toString();
}
