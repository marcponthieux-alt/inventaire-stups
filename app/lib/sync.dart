import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'config.dart';
import 'db.dart';
import 'models.dart';

/// Réglages persistants du téléphone.
class Prefs {
  static late SharedPreferences _p;
  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    if ((_p.getString('device') ?? '').isEmpty) {
      await _p.setString('device', 'tel-${const Uuid().v4().substring(0, 6)}');
    }
  }

  static String get serverUrl => _p.getString('server') ?? '';
  static String get token => _p.getString('token') ?? '';
  static Future<void> setToken(String v) => _p.setString('token', v.trim().toUpperCase());

  /// En-têtes de toutes les requêtes vers le PC (code d'appairage).
  static Map<String, String> headers([Map<String, String> extra = const {}]) => {
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        ...extra,
      };
  static Future<void> setServerUrl(String v) => _p.setString('server', normalizeUrl(v));
  static String get collaborator => _p.getString('collab') ?? '';
  static Future<void> setCollaborator(String v) => _p.setString('collab', v);
  static String get device => _p.getString('device') ?? 'tel';
  static int get rotationDays => _p.getInt('rotDays') ?? 30;
  static Future<void> setRotationDays(int v) => _p.setInt('rotDays', v);
  static bool get rotationLgo => _p.getBool('rotLgo') ?? false;
  static Future<void> setRotationLgo(bool v) => _p.setBool('rotLgo', v);
  /// Transmission des inventaires du téléphone vers le PC (douchette) : désactivée par défaut.
  static bool get pcTransfer => _p.getBool('pcTransfer') ?? false;
  static Future<void> setPcTransfer(bool v) => _p.setBool('pcTransfer', v);
  static String get lastSync => _p.getString('lastSync') ?? '';
  static Future<void> setLastSync(String v) => _p.setString('lastSync', v);

  static String normalizeUrl(String v) {
    var s = v.trim();
    if (s.isEmpty) return s;
    if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    final afterScheme = s.substring(s.indexOf('//') + 2);
    if (!afterScheme.contains(':')) s = '$s:8765';
    return s;
  }
}

class SyncResult {
  final bool ok;
  final String message;
  SyncResult(this.ok, this.message);
}

/// Envoie les inventaires en attente au PC et récupère l'état commun.
const unauthorizedMessage = 'Code d\'appairage absent ou périmé : rescannez le QR code du PC (Réglages).';

class SyncService {
  static bool _running = false;

  static Future<SyncResult> run() async {
    if (kOptique) return SyncResult(false, 'Version optique : transfert par codes (aucun réseau)');
    final base = Prefs.serverUrl;
    if (base.isEmpty) return SyncResult(false, 'Adresse du PC non configurée (Réglages)');
    if (_running) return SyncResult(false, 'Synchronisation déjà en cours');
    _running = true;
    try {
      final dbi = LocalDb.instance;
      for (final ph in await dbi.unsyncedPhotos()) {
        final f = File(ph['path'] as String);
        if (!await f.exists()) {
          await dbi.markPhotoSynced(ph['id'] as String);
          continue;
        }
        final q = Uri(queryParameters: {
          'id': ph['id'] as String,
          if (ph['session_id'] != null) 'session': ph['session_id'] as String,
          'taken_at': (ph['taken_at'] ?? '') as String,
          'collab': (ph['collaborator'] ?? '') as String,
        }).query;
        final r = await http
            .post(Uri.parse('$base/api/photos?$q'), headers: Prefs.headers({'Content-Type': 'image/jpeg'}), body: await f.readAsBytes())
            .timeout(const Duration(seconds: 30));
        if (r.statusCode == 401) return SyncResult(false, unauthorizedMessage);
        if (r.statusCode == 200) await dbi.markPhotoSynced(ph['id'] as String);
      }
      final counts = await dbi.unsyncedCounts();
      final refs = await dbi.dirtyRefs();
      final consumed = await dbi.usedUnreportedProposals();
      final sessions = await dbi.unsyncedSessions();
      final body = jsonEncode({
        'device': Prefs.device,
        'device_time': nowIso(),
        'counts': counts.map((c) => c.toMap()).toList(),
        'references': refs.map((r) => r.toMap()).toList(),
        'collaborators': await dbi.collaborators(),
        'consumed': consumed,
        'sessions': sessions.map((x) => {...x, 'device': Prefs.device}).toList(),
      });
      final resp = await http
          .post(Uri.parse('$base/api/sync'), headers: Prefs.headers({'Content-Type': 'application/json'}), body: body)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 401) return SyncResult(false, unauthorizedMessage);
      if (resp.statusCode != 200) return SyncResult(false, 'Erreur du PC (${resp.statusCode})');
      final state = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      await dbi.applyServerState(state, counts.map((c) => c.id).toList(), consumed);
      await dbi.markSessionsSynced(sessions.map((x) => x['id'] as String).toList());
      await Prefs.setLastSync(DateTime.now().toIso8601String());
      return SyncResult(true, counts.isEmpty ? 'À jour avec le PC' : '${counts.length} comptage(s) envoyé(s) au PC');
    } on TimeoutException {
      return SyncResult(false, 'PC injoignable : êtes-vous sur le Wi-Fi de la pharmacie ?');
    } catch (e) {
      return SyncResult(false, 'PC injoignable : êtes-vous sur le Wi-Fi de la pharmacie ?');
    } finally {
      _running = false;
    }
  }

  /// Vérifie l'adresse et le code : null si tout va bien, sinon le message d'erreur.
  static Future<String?> test(String url, String token) async {
    try {
      final r = await http
          .get(Uri.parse('${Prefs.normalizeUrl(url)}/api/info'),
              headers: {if (token.trim().isNotEmpty) 'Authorization': 'Bearer ${token.trim()}'})
          .timeout(const Duration(seconds: 5));
      if (r.statusCode != 200 || !r.body.contains('inventaire-stups')) {
        return 'Le PC répond mais ce n\'est pas le serveur AliceInventaireStup.';
      }
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (m['auth'] != true) return 'Code d\'appairage incorrect.';
      return null;
    } catch (_) {
      return 'PC injoignable. Vérifiez l\'adresse, que le téléphone est sur le même réseau que le PC (pas le Wi-Fi « invités ») et que le serveur est lancé.';
    }
  }

}

/// Récupère auprès du PC les stocks lus dans le PDF du LGO le plus récent.
/// type = RECEPTIONNES ou INVENTAIRE (PDF généré il y a moins de 30 min).
class StocksService {
  static Future<(StockSnapshot?, String)> fetch(String type) async {
    final base = Prefs.serverUrl;
    if (base.isEmpty) return (null, 'Adresse du PC non configurée (Réglages)');
    try {
      final r = await http
          .get(Uri.parse('$base/api/stocks?type=$type'), headers: Prefs.headers())
          .timeout(const Duration(seconds: 25));
      if (r.statusCode == 401) return (null, unauthorizedMessage);
      if (r.statusCode != 200) return (null, 'Erreur du PC (${r.statusCode})');
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (m['found'] != true) return (null, (m['reason'] ?? 'Aucun stock disponible') as String);
      final rows = (m['rows'] as List).map((e) => StockRow.fromMap(Map<String, dynamic>.from(e))).toList();
      return (
        StockSnapshot(
          type: type,
          source: type == 'RECEPTIONNES' ? 'PDF « Stupéfiants réceptionnés »' : 'PDF « Inventaire »',
          generatedAt: m['generated_at'] as String,
          fetchedAt: DateTime.now(),
          ageAtFetch: (m['age_minutes'] as num).toInt(),
          rows: rows,
        ),
        ''
      );
    } on TimeoutException {
      return (null, 'PC injoignable : êtes-vous sur le Wi-Fi de l\'officine ?');
    } catch (_) {
      return (null, 'PC injoignable : êtes-vous sur le Wi-Fi de l\'officine ?');
    }
  }
}
