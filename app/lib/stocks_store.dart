import 'models.dart';

/// Stocks théoriques chargés depuis le PC (PDF du LGO) : réutilisables pour plusieurs inventaires
/// à la suite, tant que le PDF a au plus 30 minutes.
class StocksStore {
  static const int maxMinutes = 30;
  static StockSnapshot? current;

  static void put(StockSnapshot s) {
    if (s.hasStocks && s.list == null) current = s;
  }

  static bool get valid => current != null && current!.ageMinutes <= maxMinutes;
  static bool get expired => current != null && !valid;
  static int get remaining => current == null ? 0 : maxMinutes - current!.ageMinutes;
}
