import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../trash/trash_hooks.dart';
import '../../../../core/ledger/refresh_all.dart';

import '../../../../core/database/database_providers.dart';
import '../../../accounts/presentation/providers/account_providers.dart';
import '../../data/datasources/credit_dao.dart';
import '../../data/repositories/credit_repository_impl.dart';
import '../../domain/entities/credit.dart';
import '../../domain/entities/credit_installment.dart';
import '../../domain/repositories/credit_repository.dart';
import '../../../audit_log/presentation/providers/audit_helper.dart';

final creditDaoProvider = Provider<CreditDao>((ref) {
  final appDatabase = ref.watch(appDatabaseProvider);
  return CreditDao(appDatabase);
});

final creditRepositoryProvider = Provider<CreditRepository>((ref) {
  final dao = ref.watch(creditDaoProvider);
  return CreditRepositoryImpl(dao);
});

/// Liste de tous les crédits, rafraîchie automatiquement après toute
/// création/modification/suppression via 'ref.invalidate'.
final creditsListProvider = FutureProvider.autoDispose<List<Credit>>((ref) async {
  final repository = ref.watch(creditRepositoryProvider);
  final accounts = await ref.watch(accountsListProvider.future);
  final accountIds = accounts.map((a) => a.id).toSet();
  final all = await repository.getAllCredits();
  return all.where((c) => c.accountId == null || accountIds.contains(c.accountId)).toList();
});

/// Échéancier complet d'un crédit précis (paramétré par son id).
final creditInstallmentsProvider =
    FutureProvider.autoDispose.family<List<CreditInstallment>, int>((ref, creditId) async {
  final repository = ref.watch(creditRepositoryProvider);
  return repository.getInstallmentsForCredit(creditId);
});

/// Nombre d'échéances payées pour un crédit précis.
final creditPaidCountProvider =
    FutureProvider.autoDispose.family<int, int>((ref, creditId) async {
  final repository = ref.watch(creditRepositoryProvider);
  return repository.countPaidInstallments(creditId);
});

/// Contrôleur exposant les actions (créer/modifier/supprimer un crédit,
/// marquer une échéance comme payée).
final creditActionsProvider = Provider<CreditActions>((ref) {
  final repository = ref.watch(creditRepositoryProvider);
  return CreditActions(ref, repository);
});

class CreditActions {
  final Ref _ref;
  final CreditRepository _repository;

  CreditActions(this._ref, this._repository);

  Future<void> create(Credit credit) async {
    await _repository.createCredit(credit);
    logAudit(_ref, entityType: 'credit', action: 'create', newValue: credit.name);
    _refresh();
  }

  Future<void> update(Credit credit) async {
    await _repository.updateCredit(credit);
    logAudit(_ref, entityType: 'credit', entityId: credit.id ?? 0, action: 'update', newValue: credit.name);
    _refresh();
  }

  Future<void> delete(int id) async {
    await TrashHooks.credit(_ref.read(appDatabaseProvider), id, () => _repository.deleteCredit(id));
    logAudit(_ref, entityType: 'credit', entityId: id, action: 'delete');
    _refresh();
  }

  Future<void> markInstallmentPaid(CreditInstallment installment) async {
    final updated = installment.copyWith(
      status: InstallmentStatus.payee,
      paymentDate: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await _repository.updateInstallment(updated);
    logAudit(_ref, entityType: 'credit', entityId: installment.creditId, action: 'update', newValue: 'Échéance payée (${installment.amount})');
    _invalidateInstallmentDependents(installment.creditId);
  }

  Future<void> markInstallmentUnpaid(CreditInstallment installment) async {
    final updated = installment.copyWith(
      status: InstallmentStatus.enAttente,
      paymentDate: null,
      updatedAt: DateTime.now(),
    );
    await _repository.updateInstallment(updated);
    logAudit(_ref, entityType: 'credit', entityId: installment.creditId, action: 'update', newValue: 'Paiement d\'échéance annulé (${installment.amount})');
    _invalidateInstallmentDependents(installment.creditId);
  }

  void _invalidateInstallmentDependents(int creditId) {
    _ref.invalidate(creditInstallmentsProvider(creditId));
    _ref.invalidate(creditPaidCountProvider(creditId));
    // Le solde du compte de remboursement a changé.
    _ref.invalidate(accountsListProvider);
    _ref.invalidate(allAccountsIncludingArchivedProvider);
    _ref.invalidate(globalBalanceProvider);
  }

  void _refresh() => refreshEverything(_ref);
}
