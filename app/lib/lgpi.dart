import 'models.dart';

/// Nombre de références par code (essayé en réel : 10 références dans un seul DataMatrix).
const int kRefsPerCode = 10;

/// Contenu saisi dans LGPI par la douchette : « CIP ⏎ quantité en unités ⏎⏎⏎ » pour chaque référence.
/// Le réglage de la douchette (pause après Entrée) est indispensable : voir README.
String lgpiText(Iterable<CountRecord> rows) => [for (final r in rows) '${r.cip}\r${r.total}\r\r\r'].join();

/// Références conformes uniquement, découpées en codes de [per] références. Les écarts et les
/// références sans théorique sont saisis à la main dans LGPI.
List<List<CountRecord>> lgpiChunks(List<CountRecord> counts, {int per = kRefsPerCode}) {
  final ok = [for (final c in counts) if (c.result == Result.conforme && c.cip.length == 13) c];
  return [for (var i = 0; i < ok.length; i += per) ok.sublist(i, i + per > ok.length ? ok.length : i + per)];
}
