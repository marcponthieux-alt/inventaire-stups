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

/// Une ligne de l'export des références.
class RefExport {
  final String cip, name, depot;
  final int? max;
  final bool famille;
  const RefExport(this.cip, this.name, this.max, this.depot, this.famille);
}

/// Export : CIP ; désignation ; max ; dépôt (ROBOT ou PHARMA) ; famille générique (oui ou non).
String exportRefsCsv(List<RefExport> list) {
  final b = StringBuffer('\uFEFFCIP;Désignation;Max;Dépôt;Famille générique\r\n');
  for (final r in list) {
    b.write('${r.cip};${r.name.replaceAll(';', ' ')};${r.max ?? ''};${r.depot};${r.famille ? 'oui' : 'non'}\r\n');
  }
  return b.toString();
}

class RefImport {
  final int? max;
  final String? depot;
  final bool? famille;
  const RefImport(this.max, this.depot, this.famille);
}

bool isRefsExport(Uint8List bytes) {
  final t = decodeCsv(bytes).replaceAll('\uFEFF', '');
  final first = t.split(RegExp(r'\r?\n')).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').toLowerCase();
  return first.contains(';max');
}

/// Relit un export des références : CIP -> (max, dépôt, famille).
Map<String, RefImport> parseRefsExport(Uint8List bytes) {
  final out = <String, RefImport>{};
  for (final line in decodeCsv(bytes).replaceAll('\uFEFF', '').split(RegExp(r'\r?\n'))) {
    final c = line.split(';');
    if (c.length < 3) continue;
    final cip = c[0].trim();
    if (!RegExp(r'^\d{8,14}$').hasMatch(cip)) continue;
    final m = int.tryParse(c[2].trim());
    final dep = c.length > 3 ? c[3].trim().toUpperCase() : '';
    final fam = c.length > 4 ? c[4].trim().toLowerCase() : '';
    out[cip] = RefImport(m != null && m > 0 ? m : null, (dep == 'ROBOT' || dep == 'PHARMA') ? dep : null, fam == 'oui' ? true : fam == 'non' ? false : null);
  }
  return out;
}
