import 'package:sqflite/sqflite.dart';

import '../../../core/ledger/ledger.dart';

/// Une écriture d'un compte, avec le solde après elle.
class ExplainEntry {
  final int id;
  final DateTime date;
  final String? kind;
  final String label;
  final String? description;
  final int signedCents;
  final int runningCents;
  const ExplainEntry({
    required this.id,
    required this.date,
    required this.kind,
    required this.label,
    required this.description,
    required this.signedCents,
    required this.runningCents,
  });
}

/// Total par type d'opération (ex. « Dépenses : −35 000 F, 12 opérations »).
class BreakdownLine {
  final String label;
  final int signedCents;
  final int count;
  const BreakdownLine(this.label, this.signedCents, this.count);
}

/// Réponse à « pourquoi ce solde ? ».
class BalanceExplanation {
  final int openingCents;
  final int currentCents;
  final List<ExplainEntry> entries; // chronologique
  final List<BreakdownLine> breakdown; // du plus gros au plus petit
  final int totalInCents;
  final int totalOutCents; // positif

  /// Écriture qui a fait passer le compte sous zéro (la dernière fois).
  final ExplainEntry? wentNegativeAt;

  /// Écart entre le solde affiché et « solde de départ + écritures ».
  final int unexplainedCents;

  const BalanceExplanation({
    required this.openingCents,
    required this.currentCents,
    required this.entries,
    required this.breakdown,
    required this.totalInCents,
    required this.totalOutCents,
    required this.wentNegativeAt,
    required this.unexplainedCents,
  });

  bool get isNegative => currentCents < 0;
}

String labelFor(String? kind, int signedCents) {
  if (kind == null || kind.isEmpty) return signedCents >= 0 ? 'Revenus' : 'Dépenses';
  switch (kind) {
    case LedgerKind.transfert:
      return signedCents >= 0 ? 'Transferts reçus' : 'Transferts envoyés';
    case LedgerKind.depot:
      return 'Dépôts / argent ajouté';
    case LedgerKind.retrait:
      return signedCents >= 0 ? 'Retraits reçus' : 'Retraits';
    case LedgerKind.epargne:
    case LedgerKind.epargneObjectif:
      return signedCents >= 0 ? 'Retraits d’épargne' : 'Versements d’épargne';
    default:
      return LedgerKind.labels[kind] ?? kind;
  }
}

/// Calcul pur (testable) : explique le solde à partir des écritures
/// [raw] (déjà triées par date puis id) : (id, date, kind, description, signé).
BalanceExplanation explainBalance({
  required int openingCents,
  required int currentCents,
  required List<({int id, DateTime date, String? kind, String? description, int signedCents})> raw,
}) {
  var running = openingCents;
  final entries = <ExplainEntry>[];
  final groups = <String, List<int>>{};
  var inC = 0, outC = 0;
  ExplainEntry? lastCross;
  for (final r in raw) {
    final before = running;
    running += r.signedCents;
    final label = labelFor(r.kind, r.signedCents);
    final e = ExplainEntry(
      id: r.id,
      date: r.date,
      kind: r.kind,
      label: label,
      description: r.description,
      signedCents: r.signedCents,
      runningCents: running,
    );
    entries.add(e);
    (groups[label] ??= []).add(r.signedCents);
    if (r.signedCents >= 0) {
      inC += r.signedCents;
    } else {
      outC += -r.signedCents;
    }
    if (before >= 0 && running < 0) lastCross = e;
  }
  final breakdown = [
    for (final g in groups.entries) BreakdownLine(g.key, g.value.fold(0, (a, b) => a + b), g.value.length),
  ]..sort((a, b) => b.signedCents.abs().compareTo(a.signedCents.abs()));
  return BalanceExplanation(
    openingCents: openingCents,
    currentCents: currentCents,
    entries: entries,
    breakdown: breakdown,
    totalInCents: inC,
    totalOutCents: outC,
    wentNegativeAt: currentCents < 0 ? lastCross : null,
    unexplainedCents: currentCents - running,
  );
}

/// Charge les écritures d'un compte et construit l'explication.
Future<BalanceExplanation?> loadBalanceExplanation(DatabaseExecutor db, int accountId) async {
  final acc = await db.query('accounts', where: 'id = ?', whereArgs: [accountId], limit: 1);
  if (acc.isEmpty) return null;
  final rows = await db.query(
    'transactions',
    columns: ['id', 'type', 'amount', 'kind', 'description', 'transaction_date'],
    where: 'account_id = ?',
    whereArgs: [accountId],
    orderBy: 'transaction_date ASC, id ASC',
  );
  final raw = [
    for (final r in rows)
      (
        id: (r['id'] as num).toInt(),
        date: DateTime.tryParse((r['transaction_date'] as String?) ?? '') ?? DateTime.now(),
        kind: r['kind'] as String?,
        description: r['description'] as String?,
        signedCents: ((r['type'] == 'revenu') ? 1 : -1) * (r['amount'] as num).toInt(),
      ),
  ];
  return explainBalance(
    openingCents: (acc.first['initial_balance'] as num?)?.toInt() ?? 0,
    currentCents: (acc.first['current_balance'] as num?)?.toInt() ?? 0,
    raw: raw,
  );
}

/// Phrase d'explication courte, lisible par tous.
String explanationSentence(BalanceExplanation e, String Function(int cents) money) {
  if (e.entries.isEmpty && e.openingCents == 0) {
    return 'Aucune opération enregistrée sur ce compte.';
  }
  final parts = <String>[];
  parts.add('Solde de départ : ${money(e.openingCents)}');
  parts.add('entrées : ${money(e.totalInCents)}');
  parts.add('sorties : ${money(e.totalOutCents)}');
  final base = parts.join(' · ');
  if (e.isNegative) {
    return '$base. Les sorties dépassent ce qui est entré : le compte est en moins de ${money(-e.currentCents)}.';
  }
  return base;
}
