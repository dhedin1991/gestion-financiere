import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/ledger/ledger.dart';
import '../../../../core/ledger/refresh_all.dart';
import '../../../../core/navigation/app_back_button.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_error_message.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/panel.dart';
import '../../../backup/data/version_history_service.dart';
import '../../../dashboard/presentation/providers/position_providers.dart';
import '../../../integrity/presentation/pages/integrity_page.dart';
import '../../domain/balance_explainer.dart';
import '../../domain/entities/account.dart';
import '../providers/account_providers.dart';

final balanceExplanationProvider =
    FutureProvider.autoDispose.family<BalanceExplanation?, int>((ref, accountId) async {
  final db = await ref.watch(appDatabaseProvider).database;
  return loadBalanceExplanation(db, accountId);
});

/// « Pourquoi ce solde ? » : explique, en clair, d'où vient le solde d'un
/// compte (surtout quand il est en moins) : totaux par type, moment où il est
/// passé sous zéro, dettes/créances/crédits en attente, dernières opérations.
class AccountExplainPage extends ConsumerWidget {
  final int accountId;
  const AccountExplainPage({super.key, required this.accountId});

  Future<void> _regularize(BuildContext context, WidgetRef ref, Account account) async {
    final amount = TextEditingController();
    final reason = TextEditingController(text: 'Solde de départ oublié');
    var add = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Régulariser le solde'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sert à corriger un oubli (solde de départ, argent reçu non saisi…). '
                'L’écriture est étiquetée « Régularisation » dans l’historique et ne compte pas dans tes revenus ni tes dépenses.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Ajouter')),
                  ButtonSegment(value: false, label: Text('Retirer')),
                ],
                selected: {add},
                onSelectionChanged: (v) => setS(() => add = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Montant (${account.currency})'),
              ),
              const SizedBox(height: 8),
              TextField(controller: reason, decoration: const InputDecoration(labelText: 'Motif')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Régulariser')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final value = double.tryParse(amount.text.replaceAll(' ', '').replaceAll(',', '.'));
    if (value == null || value <= 0) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Montant invalide')));
      }
      return;
    }
    try {
      final appDb = ref.read(appDatabaseProvider);
      final db = await appDb.database;
      final cents = Money.toCents(value) * (add ? 1 : -1);
      final text = reason.text.trim().isEmpty ? '' : ' : ${reason.text.trim()}';
      await db.transaction((txn) => Ledger.post(
            txn,
            accountId: accountId,
            signedCents: cents,
            kind: LedgerKind.correction,
            currency: account.currency,
            description: 'Régularisation$text',
          ));
      VersionHistoryService.scheduleSnapshot(appDb);
      refreshEverythingWith(ref.invalidate);
      ref.invalidate(balanceExplanationProvider(accountId));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Solde régularisé')));
      }
    } catch (e) {
      if (context.mounted) AppErrorMessage.showSnackBar(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(allAccountsIncludingArchivedProvider).valueOrNull ?? const <Account>[];
    final matches = accounts.where((a) => a.id == accountId).toList();
    final account = matches.isEmpty ? null : matches.first;
    final async = ref.watch(balanceExplanationProvider(accountId));
    final position = ref.watch(financialPositionProvider).valueOrNull;
    final cc = context.appColors;
    final currency = account?.currency ?? 'XOF';
    final fmt = AppFormat.currency(symbol: currency, decimalDigits: 0);
    String money(int cents) => fmt.format(Money.fromCents(cents));
    final dateFmt = DateFormat('dd/MM/yyyy');

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: Text(account == null ? 'Pourquoi ce solde ?' : 'Pourquoi ce solde · ${account.name}'),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(AppErrorMessage.friendly(e))),
        data: (e) {
          if (e == null || account == null) return const Center(child: Text('Compte introuvable'));
          final recent = e.entries.reversed.take(30).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Panel(
                title: 'Solde actuel',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      money(e.currentCents),
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: e.isNegative ? cc.negative : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(explanationSentence(e, money)),
                    if (e.wentNegativeAt != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cc.negative.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: cc.negative),
                        ),
                        child: Text(
                          'Le compte est passé sous zéro le ${dateFmt.format(e.wentNegativeAt!.date)} '
                          'avec « ${e.wentNegativeAt!.label}'
                          '${(e.wentNegativeAt!.description ?? '').trim().isEmpty ? '' : ' : ${e.wentNegativeAt!.description!.trim()}'} » '
                          '(${money(e.wentNegativeAt!.signedCents)}).',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                title: 'Détail par type d’opération',
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Solde de départ'),
                      trailing: Text(money(e.openingCents)),
                    ),
                    for (final b in e.breakdown)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(b.label),
                        subtitle: Text('${b.count} opération${b.count > 1 ? 's' : ''}'),
                        trailing: Text(
                          '${b.signedCents > 0 ? '+' : ''}${money(b.signedCents)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: b.signedCents >= 0 ? cc.positive : cc.negative,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (position != null && position.currency == currency &&
                  (position.receivables > 0 || position.debtsOwed > 0 || position.creditsOwed > 0)) ...[
                const SizedBox(height: 12),
                Panel(
                  title: 'À savoir : dettes, créances et crédits en attente',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (position.receivables > 0)
                        _line('Créances à recevoir', '+${fmt.format(position.receivables)}', cc.positive,
                            'Argent prêté qui n’est pas encore revenu'),
                      if (position.debtsOwed > 0)
                        _line('Dettes à payer', '−${fmt.format(position.debtsOwed)}', cc.negative,
                            'Argent que tu dois encore rembourser'),
                      if (position.creditsOwed > 0)
                        _line('Crédits restant à rembourser', '−${fmt.format(position.creditsOwed)}', cc.negative,
                            'Échéances de crédit à venir'),
                      const SizedBox(height: 6),
                      Text(
                        'Solde prévisionnel de ce compte si tout était réglé : '
                        '${fmt.format(Money.fromCents(e.currentCents) + position.receivables - position.debtsOwed - position.creditsOwed)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Text(
                        '(valeurs globales, tous comptes confondus)',
                        style: TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
              if (e.unexplainedCents != 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cc.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cc.warning),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Écart non expliqué : ${money(e.unexplainedCents)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Le solde affiché ne correspond pas exactement au solde de départ + les opérations '
                        '(souvent des données très anciennes). Le Contrôle d’intégrité peut l’aligner sans toucher à ton solde.',
                        style: TextStyle(fontSize: 12),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const IntegrityPage())),
                        child: const Text('Ouvrir le Contrôle d’intégrité'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.tune),
                label: const Text('Régulariser ce solde (oubli, solde de départ…)'),
                onPressed: () => _regularize(context, ref, account),
              ),
              const SizedBox(height: 12),
              Panel(
                title: 'Dernières opérations (solde après chaque opération)',
                child: recent.isEmpty
                    ? const Text('Aucune opération.')
                    : Column(
                        children: [
                          for (final r in recent)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                (r.description ?? '').trim().isEmpty ? r.label : '${r.label} · ${r.description!.trim()}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text('${dateFmt.format(r.date)} · solde ${money(r.runningCents)}'),
                              trailing: Text(
                                '${r.signedCents > 0 ? '+' : ''}${money(r.signedCents)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: r.signedCents >= 0 ? cc.positive : cc.negative,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _line(String label, String value, Color color, String hint) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(hint, style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
            Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );
}
