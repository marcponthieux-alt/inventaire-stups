import 'dart:convert';
import 'dart:typed_data';

/// Une référence extraite d'un fichier tiroir.csv (CIP, désignation, dépôt).
class ImportedRef {
  final String cip;
  final String name;
  final String depot; // 'ROBOT' ou 'PHARMA'
  const ImportedRef(this.cip, this.name, this.depot);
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
      order.add(cip);
    }
    if (dep == 'ROBOT') robot[cip] = true;
  }
  return [for (final k in order) ImportedRef(k, names[k]!, robot[k]! ? 'ROBOT' : 'PHARMA')];
}
