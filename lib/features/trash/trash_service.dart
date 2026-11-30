import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/ledger/ledger_guard.dart';

/// Une opération supprimée, restaurable pendant 30 jours.
class TrashItem {
  final int id;
  final String label;
  final DateTime deletedAt;
  final List<Map<String, dynamic>> rows;
  const TrashItem(this.id, this.label, this.deletedAt, this.rows);
}

/// Corbeille des opérations : à chaque suppression d'une écriture (simple ou
/// virement), une copie de ses lignes est gardée ici. La restauration
/// réécrit les lignes ET réapplique leur effet sur les soldes, dans une
/// seule transaction SQL.
class TrashService {
  static const retention = Duration(days: 30);

  /// À appeler dans la transaction qui supprime les [rows] (lignes brutes
  /// de la table `transactions`). Ne lève jamais d'exception.
  static Future<void> stash(DatabaseExecutor txn, List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    try {
      final first = rows.first;
      final cents = (first['amount'] as num?)?.toInt() ?? 0;
      final desc = (first['description'] as String?)?.trim() ?? '';
      final label = '${first['type'] == 'revenu' ? '+' : '−'}${(cents / 100).round()} '
          '${first['currency'] ?? ''}${desc.isEmpty ? '' : ' · $desc'}'
          '${rows.length > 1 ? ' (virement)' : ''}';
      await txn.insert('trash', {
        'kind': 'transaction',
        'label': label,
        'payload': jsonEncode(rows.map((r) => Map<String, Object?>.from(r)).toList()),
        'deleted_at': DateTime.now().toIso8601String(),
      });
      final limit = DateTime.now().subtract(retention).toIso8601String();
      await txn.delete('trash', where: 'deleted_at < ?', whereArgs: [limit]);
    } catch (_) {
      // La corbeille est un filet de sécurité : elle ne doit jamais bloquer une suppression.
    }
  }

  /// Retire la dernière entrée (utilisé quand l'utilisateur annule lui-même
  /// sa suppression juste après : évite un doublon dans la corbeille).
  static Future<void> discardLatest(DatabaseExecutor db) async {
    try {
      final rows = await db.query('trash', orderBy: 'id DESC', limit: 1);
      if (rows.isEmpty) return;
      final at = DateTime.tryParse(rows.first['deleted_at'] as String? ?? '');
      if (at != null && DateTime.now().difference(at) < const Duration(minutes: 2)) {
        await db.delete('trash', where: 'id = ?', whereArgs: [rows.first['id']]);
      }
    } catch (_) {}
  }

  static Future<List<TrashItem>> list(DatabaseExecutor db) async {
    final limit = DateTime.now().subtract(retention).toIso8601String();
    try {
      await db.delete('trash', where: 'deleted_at < ?', whereArgs: [limit]);
    } catch (_) {}
    final rows = await db.query('trash', orderBy: 'id DESC');
    return [
      for (final r in rows)
        TrashItem(
          (r['id'] as num).toInt(),
          r['label'] as String? ?? '',
          DateTime.tryParse(r['deleted_at'] as String? ?? '') ?? DateTime.now(),
          [
            for (final x in (jsonDecode(r['payload'] as String) as List))
              Map<String, dynamic>.from(x as Map),
          ],
        ),
    ];
  }

  /// Réécrit les lignes supprimées et réapplique leur effet sur les soldes.
  static Future<void> restore(Database db, TrashItem item) async {
    await db.transaction((txn) async {
      int? group;
      for (final row in item.rows) {
        final data = Map<String, dynamic>.from(row)..remove('id');
        final hadGroup = row['transfer_group'] != null;
        final cents = (data['amount'] as num).toInt();
        final signed = data['type'] == 'revenu' ? cents : -cents;
        final date = LedgerGuard.parseDate(data['transaction_date']);
        if (date != null) await LedgerGuard.assertPeriodOpen(txn, date);
        if (signed < 0) await LedgerGuard.assertCanDebit(txn, (data['account_id'] as num).toInt());
        data['transfer_group'] = null;
        final id = await txn.insert('transactions', data);
        if (hadGroup) {
          group ??= id;
          await txn.update('transactions', {'transfer_group': group}, where: 'id = ?', whereArgs: [id]);
        }
        await txn.rawUpdate(
          'UPDATE accounts SET current_balance = current_balance + ?, updated_at = ? WHERE id = ?',
          [signed, DateTime.now().toIso8601String(), data['account_id']],
        );
      }
      await txn.delete('trash', where: 'id = ?', whereArgs: [item.id]);
    });
  }

  static Future<void> empty(DatabaseExecutor db) => db.delete('trash');
}
