import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../../core/ledger/ledger.dart';
import 'trash_service.dart';

/// Points d'entrée de la corbeille pour chaque rubrique : chacun décrit ce
/// qu'une suppression emporte avec elle (lignes liées, écritures du grand
/// livre) afin que tout soit restaurable depuis la corbeille.
class TrashHooks {
  TrashHooks._();

  static const _debtKinds = [
    LedgerKind.detteRecue,
    LedgerKind.creanceAccordee,
    LedgerKind.achatCredit,
    LedgerKind.achatCreditDette,
  ];
  static const _payKinds = [LedgerKind.rembDette, LedgerKind.encaissementCreance];

  static String _in(int n) => List.filled(n, '?').join(',');

  static Future<List<Map<String, Object?>>> _ledger(
      DatabaseExecutor db, List<String> kinds, List<int> refIds) async {
    if (refIds.isEmpty) return const [];
    return TrashService.rows(db, 'transactions',
        'kind IN (${_in(kinds.length)}) AND ref_id IN (${_in(refIds.length)})', [...kinds, ...refIds]);
  }

  static List<int> _ids(List<Map<String, Object?>> rows) => [for (final r in rows) (r['id'] as num).toInt()];

  static Future<T> debt<T>(AppDatabase appDb, int debtId, Future<T> Function() action) async {
    final db = await appDb.database;
    final first = await TrashService.rows(db, 'debts', 'id = ?', [debtId]);
    final label = first.isEmpty ? 'Dette / créance n°$debtId' : 'Dette / créance · ${first.first['person_name']}';
    return TrashService.around(db, label: label, collect: (d) async {
      final debt = first;
      final pays = await TrashService.rows(d, 'debt_payments', 'debt_id = ?', [debtId]);
      return {
        'debts': debt,
        'debt_payments': pays,
        'transactions': [
          ...await _ledger(d, _debtKinds, [debtId]),
          ...await _ledger(d, _payKinds, _ids(pays)),
        ],
      };
    }, action: action);
  }

  static Future<T> debtPayment<T>(AppDatabase appDb, int paymentId, int debtId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Paiement de dette n°$paymentId', collect: (d) async {
      return {
        'debts': await TrashService.rows(d, 'debts', 'id = ?', [debtId]),
        'debt_payments': await TrashService.rows(d, 'debt_payments', 'id = ?', [paymentId]),
        'transactions': await _ledger(d, _payKinds, [paymentId]),
      };
    }, action: action);
  }

  static Future<T> credit<T>(AppDatabase appDb, int creditId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Crédit n°$creditId', collect: (d) async {
      final inst = await TrashService.rows(d, 'credit_installments', 'credit_id = ?', [creditId]);
      return {
        'credits': await TrashService.rows(d, 'credits', 'id = ?', [creditId]),
        'credit_installments': inst,
        'transactions': [
          ...await _ledger(d, [LedgerKind.creditRecu], [creditId]),
          ...await _ledger(d, [LedgerKind.rembCredit], _ids(inst)),
        ],
      };
    }, action: action);
  }

  static const _savKinds = [LedgerKind.epargne, LedgerKind.epargneObjectif];

  static Future<T> savings<T>(AppDatabase appDb, int savingsId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Épargne n°$savingsId', collect: (d) async {
      final mv = await TrashService.rows(d, 'savings_transactions', 'savings_id = ?', [savingsId]);
      return {
        'savings': await TrashService.rows(d, 'savings', 'id = ?', [savingsId]),
        'savings_transactions': mv,
        'transactions': await _ledger(d, _savKinds, _ids(mv)),
      };
    }, action: action);
  }

  static Future<T> savingsMovement<T>(AppDatabase appDb, int movementId, int savingsId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Mouvement d’épargne n°$movementId', collect: (d) async {
      return {
        'savings': await TrashService.rows(d, 'savings', 'id = ?', [savingsId]),
        'savings_transactions': await TrashService.rows(d, 'savings_transactions', 'id = ?', [movementId]),
        'transactions': await _ledger(d, _savKinds, [movementId]),
      };
    }, action: action);
  }

  static Future<T> invoice<T>(AppDatabase appDb, int invoiceId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Facture n°$invoiceId', collect: (d) async {
      return {
        'invoices': await TrashService.rows(d, 'invoices', 'id = ?', [invoiceId]),
        'invoice_items': await TrashService.rows(d, 'invoice_items', 'invoice_id = ?', [invoiceId]),
        'transactions': await _ledger(d, [LedgerKind.facture], [invoiceId]),
      };
    }, action: action);
  }

  /// Compte supprimé : la suppression emporte ses opérations (cascade),
  /// ses épargnes et ses paiements automatiques ; les dettes/crédits liés
  /// perdent seulement leur lien (rétabli à la restauration).
  static Future<T> account<T>(AppDatabase appDb, int accountId, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: 'Compte n°$accountId', collect: (d) async {
      final sav = await TrashService.rows(d, 'savings', 'account_id = ?', [accountId]);
      final mv = <Map<String, Object?>>[];
      for (final s in sav) {
        mv.addAll(await TrashService.rows(d, 'savings_transactions', 'savings_id = ?', [s['id']]));
      }
      return {
        'accounts': await TrashService.rows(d, 'accounts', 'id = ?', [accountId]),
        'savings': sav,
        'savings_transactions': mv,
        'recurring_transactions': await TrashService.rows(d, 'recurring_transactions', 'account_id = ?', [accountId]),
        'debts': await TrashService.rows(d, 'debts', 'account_id = ?', [accountId]),
        'credits': await TrashService.rows(d, 'credits', 'account_id = ?', [accountId]),
        'transactions': await TrashService.rows(d, 'transactions', 'account_id = ?', [accountId]),
      };
    }, action: action);
  }

  /// Ligne simple (patrimoine, paiement automatique, budget…).
  static Future<T> row<T>(AppDatabase appDb, String table, int id, String label, Future<T> Function() action) async {
    final db = await appDb.database;
    return TrashService.around(db, label: label, collect: (d) async {
      return {table: await TrashService.rows(d, table, 'id = ?', [id])};
    }, action: action);
  }
}
