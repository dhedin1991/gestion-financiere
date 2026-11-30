import 'package:sqflite/sqflite.dart';

/// Contrôles de saisie NON bloquants : ils servent à demander une
/// confirmation, jamais à refuser (l'app est un outil de suivi).
class EntryChecks {
  /// Vrai si la même écriture (compte, sens, montant) vient d'être
  /// enregistrée à l'instant (par défaut dans les 2 dernières minutes).
  static Future<bool> isDuplicate(
    Database db, {
    required int accountId,
    required String type, // 'revenu' | 'depense'
    required int cents,
    DateTime? now,
    Duration window = const Duration(minutes: 2),
  }) async {
    final since = (now ?? DateTime.now()).subtract(window).toIso8601String();
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM transactions '
      'WHERE account_id = ? AND type = ? AND amount = ? AND created_at >= ? AND transfer_group IS NULL',
      [accountId, type, cents, since],
    );
    return ((r.first['n'] as num?) ?? 0) > 0;
  }

  /// Si [cents] dépasse [factor] fois la moyenne des 180 derniers jours
  /// (même sens, même catégorie si connue), retourne cette moyenne en
  /// centimes ; sinon null. Il faut au moins [minSamples] écritures
  /// pour juger (pas d'alerte sur un historique trop court).
  static Future<int?> unusualAverage(
    Database db, {
    required String type,
    int? categoryId,
    required int cents,
    DateTime? now,
    double factor = 10,
    int minSamples = 5,
  }) async {
    final since = (now ?? DateTime.now()).subtract(const Duration(days: 180)).toIso8601String();
    final r = await db.rawQuery(
      'SELECT AVG(amount) AS a, COUNT(*) AS n FROM transactions '
      'WHERE type = ? AND transfer_group IS NULL AND transaction_date >= ?'
      '${categoryId != null ? ' AND category_id = ?' : ''}',
      [type, since, if (categoryId != null) categoryId],
    );
    final n = (r.first['n'] as num?)?.toInt() ?? 0;
    final avg = (r.first['a'] as num?)?.toDouble();
    if (n < minSamples || avg == null || avg <= 0) return null;
    return cents > avg * factor ? avg.round() : null;
  }
}
