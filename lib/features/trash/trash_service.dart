import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/ledger/ledger_guard.dart';

/// Une opération supprimée, restaurable pendant 30 jours.
class TrashItem {
  final int id;
  final String label;
  final DateTime deletedAt;
  final List<Map<String, dynamic>> rows;

  /// 'transaction' (lignes brutes) ou 'bundle' (dette, crédit, épargne,
  /// facture, compte… avec tout ce qui en dépend).
  final String kind;
  final Map<String, dynamic>? bundle;
  const TrashItem(this.id, this.label, this.deletedAt, this.rows, {this.kind = 'transaction', this.bundle});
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
        if (r['kind'] == 'bundle')
          TrashItem(
            (r['id'] as num).toInt(),
            r['label'] as String? ?? '',
            DateTime.tryParse(r['deleted_at'] as String? ?? '') ?? DateTime.now(),
            const [],
            kind: 'bundle',
            bundle: Map<String, dynamic>.from(jsonDecode(r['payload'] as String) as Map),
          )
        else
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
    if (item.kind == 'bundle') return _restoreBundle(db, item);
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

  // ------------------------------------------------------------------
  // Corbeille universelle : dette, crédit, épargne, facture, compte…
  // ------------------------------------------------------------------

  /// Ordre d'insertion à la restauration (parents avant enfants).
  static const _order = [
    'accounts', 'categories', 'savings', 'debts', 'credits', 'invoices',
    'patrimoine_items', 'recurring_transactions', 'budgets',
    'debt_payments', 'credit_installments', 'savings_transactions', 'invoice_items',
    'transactions',
  ];

  static Future<Map<String, Map<int, num>>> _balances(DatabaseExecutor db) async {
    final out = <String, Map<int, num>>{'accounts': {}, 'savings': {}};
    for (final t in out.keys) {
      try {
        final rows = await db.query(t, columns: ['id', 'current_balance']);
        for (final r in rows) {
          out[t]![(r['id'] as num).toInt()] = (r['current_balance'] as num?) ?? 0;
        }
      } catch (_) {}
    }
    return out;
  }

  /// Lignes d'une table (aide pour décrire ce qu'il faut garder).
  static Future<List<Map<String, Object?>>> rows(
      DatabaseExecutor db, String table, String where, List<Object?> args) async {
    try {
      return await db.query(table, where: where, whereArgs: args);
    } catch (_) {
      return const [];
    }
  }

  /// Exécute [action] (une suppression) en gardant, AVANT, tout ce qu'elle va
  /// effacer ou modifier ([collect]) et, APRÈS, l'effet réel sur les soldes.
  /// L'élément apparaît alors dans la corbeille et peut être restauré
  /// entièrement (lignes, liens et soldes). Si [action] échoue, rien n'est
  /// gardé. La corbeille ne peut jamais bloquer une suppression.
  static Future<T> around<T>(
    Database db, {
    required String label,
    required Future<Map<String, List<Map<String, Object?>>>> Function(DatabaseExecutor db) collect,
    required Future<T> Function() action,
  }) async {
    Map<String, List<Map<String, Object?>>> tables = {};
    Map<String, Map<int, num>> before = {};
    try {
      before = await _balances(db);
      tables = await collect(db);
    } catch (_) {}
    final result = await action();
    try {
      if (tables.values.any((l) => l.isNotEmpty)) {
        final after = await _balances(db);
        final deltas = <String, Map<String, num>>{};
        for (final t in before.keys) {
          for (final e in before[t]!.entries) {
            final a = after[t]?[e.key];
            if (a != null && a != e.value) (deltas[t] ??= {})['${e.key}'] = a - e.value;
          }
        }
        await db.insert('trash', {
          'kind': 'bundle',
          'label': label,
          'payload': jsonEncode({'tables': tables, 'deltas': deltas}),
          'deleted_at': DateTime.now().toIso8601String(),
        });
        final limit = DateTime.now().subtract(retention).toIso8601String();
        await db.delete('trash', where: 'deleted_at < ?', whereArgs: [limit]);
      }
    } catch (_) {}
    return result;
  }

  static Future<void> _restoreBundle(Database db, TrashItem item) async {
    final tables = Map<String, dynamic>.from(item.bundle?['tables'] as Map? ?? const {});
    final deltas = Map<String, dynamic>.from(item.bundle?['deltas'] as Map? ?? const {});
    await db.transaction((txn) async {
      final names = [..._order.where(tables.containsKey), ...tables.keys.where((k) => !_order.contains(k))];
      for (final t in names) {
        for (final raw in (tables[t] as List)) {
          final row = Map<String, Object?>.from(raw as Map);
          if (t == 'transactions') {
            final d = LedgerGuard.parseDate(row['transaction_date']);
            if (d != null) await LedgerGuard.assertPeriodOpen(txn, d);
          }
          await txn.insert(t, row, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      // La suppression avait modifié des soldes : on rétablit leur effet.
      final now = DateTime.now().toIso8601String();
      for (final t in ['accounts', 'savings']) {
        final m = Map<String, dynamic>.from(deltas[t] as Map? ?? const {});
        for (final e in m.entries) {
          await txn.rawUpdate(
            'UPDATE $t SET current_balance = current_balance - ?, updated_at = ? WHERE id = ?',
            [e.value, now, int.parse(e.key)],
          );
        }
      }
      await txn.delete('trash', where: 'id = ?', whereArgs: [item.id]);
    });
  }
}
