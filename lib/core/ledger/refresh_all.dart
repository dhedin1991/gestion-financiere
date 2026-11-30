import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/accounts/presentation/providers/account_providers.dart';
import '../../features/credits/presentation/providers/credit_providers.dart';
import '../../features/dashboard/presentation/providers/insights_providers.dart';
import '../../features/dashboard/presentation/providers/position_providers.dart';
import '../../features/dashboard/presentation/providers/summary_providers.dart';
import '../../features/debts/presentation/providers/debt_providers.dart';
import '../../features/invoicing/data/invoice_repository.dart';
import '../../features/patrimoine/presentation/providers/patrimoine_providers.dart';
import '../../features/savings/presentation/providers/savings_providers.dart';
import '../../features/transactions/presentation/providers/transaction_providers.dart';

/// Rafraîchissement COMPLET de tous les écrans financiers.
///
/// Point unique appelé après toute écriture qui peut toucher un solde
/// (opération, suppression, paiement de dette, crédit, épargne, facture,
/// compte, restauration depuis la corbeille…). Avant, chaque rubrique
/// invalidait sa propre liste de providers : certaines oubliaient les comptes
/// ou les graphiques, et l'écran restait périmé jusqu'au redémarrage.
void refreshEverything(Ref ref) => refreshEverythingWith(ref.invalidate);

/// Variante pour un `WidgetRef` (écrans) : `refreshEverythingWith(ref.invalidate)`.
void refreshEverythingWith(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(recentTransactionsProvider);
  invalidate(filteredTransactionsProvider);
  invalidate(monthlyIncomeProvider);
  invalidate(monthlyExpenseProvider);
  invalidate(accountsListProvider);
  invalidate(allAccountsIncludingArchivedProvider);
  invalidate(globalBalanceProvider);
  invalidate(debtsListProvider);
  invalidate(creditsListProvider);
  invalidate(savingsListProvider);
  invalidate(invoicesProvider);
  invalidate(patrimoineListProvider);
  invalidate(patrimoineTotalValueProvider);
  // Graphiques, synthèses et indicateurs : tout se recalcule.
  invalidate(accountHistoriesProvider);
  invalidate(netWorthSeriesProvider);
  invalidate(ringMetricsProvider);
  invalidate(accountTrackingProvider);
  invalidate(expenseByCategoryProvider);
  invalidate(monthlyFlowsProvider);
  invalidate(financialPositionProvider);
  invalidate(savingsSummaryProvider);
  invalidate(creditsSummaryProvider);
  invalidate(debtsSummaryProvider);
}
