import 'dart:convert';
import 'dart:typed_data';

/// Une référence extraite d'un fichier tiroir.csv (CIP, désignation, dépôt).
class ImportedRef {
  final String cip;
  final String name;
  final String depot; // 'ROBOT' ou 'PHARMA'
  final String? zone; // colonne « Zone » du fichier (import multi-zone), sinon null
  const ImportedRef(this.cip, this.name, this.depot, [this.zone]);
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
  final zones = <String, String>{};
  final order = <String>[];
  var zoneCol = -1; // colonne « Zone » repérée dans l'en-tête (import multi-zone)
  final digits = RegExp(r'^\d{8,14}$');
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final sep = line.contains(';') ? ';' : ',';
    final c = line.split(sep);
    if (c.length < 4) continue;
    final cip = c[0].trim();
    if (!digits.hasMatch(cip)) {
      // en-tête ou ligne vide : on y cherche la colonne « Zone »
      for (var i = 0; i < c.length; i++) {
        final h = c[i].toLowerCase().replaceAll('\uFEFF', '').trim();
        if (h == 'zone' || h.startsWith('zone ')) zoneCol = i;
      }
      continue;
    }
    final name = c[1].trim().replaceAll(RegExp(r'\s+'), ' ');
    final dep = c[3].trim().toUpperCase();
    if (!names.containsKey(cip)) {
      names[cip] = name;
      robot[cip] = false;
      order.add(cip);
    }
    if (dep == 'ROBOT') robot[cip] = true;
    if (zoneCol >= 0 && c.length > zoneCol) {
      final z = c[zoneCol].trim().toUpperCase();
      if (z.isNotEmpty && !zones.containsKey(cip)) zones[cip] = z;
    }
  }
  return [for (final k in order) ImportedRef(k, names[k]!, robot[k]! ? 'ROBOT' : 'PHARMA', zones[k])];
}

/// Une ligne de l'export des références.
class RefExport {
  final String cip, name, depot;
  final int? max;
  final String zone;
  const RefExport(this.cip, this.name, this.max, this.depot, this.zone);
}

/// Export : CIP ; désignation ; max ; dépôt (ROBOT ou PHARMA) ; zone géographique.
String exportRefsCsv(List<RefExport> list) {
  final b = StringBuffer('\uFEFFCIP;Désignation;Max;Dépôt;Zone\r\n');
  for (final r in list) {
    b.write('${r.cip};${r.name.replaceAll(';', ' ')};${r.max ?? ''};${r.depot};${r.zone}\r\n');
  }
  return b.toString();
}

class RefImport {
  final int? max;
  final String? depot;
  final String? zone;
  const RefImport(this.max, this.depot, this.zone);
}

bool isRefsExport(Uint8List bytes) {
  final t = decodeCsv(bytes).replaceAll('\uFEFF', '');
  final first = t.split(RegExp(r'\r?\n')).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').toLowerCase();
  return first.contains(';max');
}

/// Relit un export des références : CIP -> (max, dépôt, zone).
Map<String, RefImport> parseRefsExport(Uint8List bytes) {
  final out = <String, RefImport>{};
  for (final line in decodeCsv(bytes).replaceAll('\uFEFF', '').split(RegExp(r'\r?\n'))) {
    final c = line.split(';');
    if (c.length < 3) continue;
    final cip = c[0].trim();
    if (!RegExp(r'^\d{8,14}$').hasMatch(cip)) continue;
    final m = int.tryParse(c[2].trim());
    final dep = c.length > 3 ? c[3].trim().toUpperCase() : '';
    var zone = c.length > 4 ? c[4].trim().toUpperCase() : '';
    if (zone == 'OUI' || zone == 'NON') zone = ''; // ancien export (famille générique) : ignoré
    out[cip] = RefImport(m != null && m > 0 ? m : null, (dep == 'ROBOT' || dep == 'PHARMA') ? dep : null, zone.isEmpty ? null : zone);
  }
  return out;
}
