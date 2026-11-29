import 'package:sqflite/sqflite.dart';

/// Refus : le compte est verrouillé (on ne peut plus en sortir d'argent).
class LockedAccountException implements Exception {
  final String accountName;
  const LockedAccountException(this.accountName);

  String get message =>
      'Le compte « $accountName » est verrouillé. Déverrouille-le (cadenas dans Comptes) '
      'avant d\'y enregistrer une sortie d\'argent.';

  @override
  String toString() => message;
}

/// Refus : la date de l'opération tombe dans une période clôturée.
class ClosedPeriodException implements Exception {
  final DateTime closedUntil;
  final DateTime date;
  const ClosedPeriodException(this.closedUntil, this.date);

  static String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String get message =>
      'La période est clôturée jusqu\'au ${_fmt(closedUntil)} : l\'opération du ${_fmt(date)} est refusée. '
      'Rouvre la période dans Sauvegarde > Clôture de période si c\'est volontaire.';

  @override
  String toString() => message;
}

/// Garde-fous appliqués au point d'entrée unique de toute écriture :
/// verrou manuel des comptes et clôture de période. Jamais de blocage sur
/// le solde : un compte peut passer en négatif (l'app est un outil de suivi).
class LedgerGuard {
  static const closedKey = 'periode_cloturee_jusqua';

  /// Lève [LockedAccountException] si le compte est verrouillé (sauf Liquide).
  static Future<void> assertCanDebit(DatabaseExecutor db, int accountId) async {
    try {
      final rows = await db.query('accounts',
          columns: ['name', 'is_locked', 'role', 'account_type'],
          where: 'id = ?',
          whereArgs: [accountId],
          limit: 1);
      if (rows.isEmpty) return;
      final r = rows.first;
      final name = (r['name'] as String?) ?? '';
      final liquid = r['role'] == 'caisse' ||
          r['account_type'] == 'especes' ||
          name.toLowerCase().contains('liquide');
      if (!liquid && (r['is_locked'] as num?)?.toInt() == 1) {
        throw LockedAccountException(name);
      }
    } on LockedAccountException {
      rethrow;
    } catch (_) {
      // Schéma ancien sans colonne : pas de verrou possible.
    }
  }

  /// Dernier jour clôturé (inclus), ou null.
  static Future<DateTime?> closedUntil(DatabaseExecutor db) async {
    try {
      final rows = await db.query('app_settings',
          columns: ['value'], where: 'key = ?', whereArgs: [closedKey], limit: 1);
      if (rows.isEmpty) return null;
      final v = rows.first['value'] as String?;
      if (v == null || v.isEmpty) return null;
      final d = DateTime.parse(v);
      return DateTime(d.year, d.month, d.day);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setClosedUntil(DatabaseExecutor db, DateTime? date) async {
    if (date == null) {
      await db.delete('app_settings', where: 'key = ?', whereArgs: [closedKey]);
    } else {
      await db.insert(
        'app_settings',
        {'key': closedKey, 'value': DateTime(date.year, date.month, date.day).toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// Lève [ClosedPeriodException] si [date] est dans une période clôturée.
  static Future<void> assertPeriodOpen(DatabaseExecutor db, DateTime date) async {
    final until = await closedUntil(db);
    if (until == null) return;
    final day = DateTime(date.year, date.month, date.day);
    if (!day.isAfter(until)) throw ClosedPeriodException(until, day);
  }

  static DateTime? parseDate(Object? raw) {
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }
}
