import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../trash/trash_hooks.dart';
import '../../../../core/ledger/refresh_all.dart';

import '../../../../core/database/database_providers.dart';
import '../../../accounts/presentation/providers/account_providers.dart';
import '../../data/datasources/debt_dao.dart';
import '../../data/repositories/debt_repository_impl.dart';
import '../../domain/entities/debt.dart';
import '../../domain/repositories/debt_repository.dart';
import '../../../audit_log/presentation/providers/audit_helper.dart';

final debtDaoProvider = Provider<DebtDao>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return DebtDao(db);
});

final debtRepositoryProvider = Provider<DebtRepository>((ref) {
  final dao = ref.watch(debtDaoProvider);
  return DebtRepositoryImpl(dao);
});

/// Liste de toutes les dettes/créances, rafraîchie automatiquement
/// après toute création/modification/suppression via 'ref.invalidate'.
final debtsListProvider = FutureProvider.autoDispose<List<Debt>>((ref) async {
  final repository = ref.watch(debtRepositoryProvider);
  final accounts = await ref.watch(accountsListProvider.future);
  final accountIds = accounts.map((a) => a.id).toSet();
  final all = await repository.getAllDebts();
  // Une dette sans compte lié reste visible partout (rien à filtrer) ;
  // sinon, seulement si le compte appartient à l'entité active.
  return all.where((d) => d.accountId == null || accountIds.contains(d.accountId)).toList();
});

/// Liste des paiements pour une dette précise (paramétré par l'id).
final debtPaymentsProvider =
    FutureProvider.autoDispose.family<List<DebtPayment>, int>((ref, debtId) async {
  final repository = ref.watch(debtRepositoryProvider);
  return repository.getPaymentsForDebt(debtId);
});

/// Contrôleur exposant les actions (créer/modifier/supprimer/payer).
final debtActionsProvider = Provider<DebtActions>((ref) {
  final repository = ref.watch(debtRepositoryProvider);
  return DebtActions(ref, repository);
});

class DebtActions {
  final Ref _ref;
  final DebtRepository _repository;

  DebtActions(this._ref, this._repository);

  Future<void> create(Debt debt) async {
    await _repository.createDebt(debt);
    logAudit(_ref, entityType: 'dette', action: 'create', newValue: '${debt.personName} — ${debt.totalAmount} ${debt.currency}');
    _refresh();
  }

  Future<void> update(Debt debt) async {
    await _repository.updateDebt(debt);
    logAudit(_ref, entityType: 'dette', entityId: debt.id ?? 0, action: 'update', newValue: debt.personName);
    _refresh();
  }

  Future<void> delete(int id) async {
    await TrashHooks.debt(_ref.read(appDatabaseProvider), id, () => _repository.deleteDebt(id));
    logAudit(_ref, entityType: 'dette', entityId: id, action: 'delete');
    _refresh();
  }

  Future<void> addPayment(DebtPayment payment, Debt debt) async {
    await _repository.addPayment(payment, debt);
    logAudit(_ref, entityType: 'dette', entityId: debt.id ?? 0, action: 'create', newValue: 'Paiement ${payment.amount} — ${debt.personName}');
    _ref.invalidate(debtPaymentsProvider(payment.debtId));
    _refresh();
  }

  Future<void> deletePayment(int paymentId, int debtId, {int? accountId}) async {
    await TrashHooks.debtPayment(
        _ref.read(appDatabaseProvider), paymentId, debtId, () => _repository.deletePayment(paymentId, debtId));
    _ref.invalidate(debtPaymentsProvider(debtId));
    _refresh();
  }

  void _refresh() => refreshEverything(_ref);
}
