import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/ledger/ledger.dart';
import 'package:gestion_financiere/features/accounts/domain/balance_explainer.dart';

typedef _R = ({int id, DateTime date, String? kind, String? description, int signedCents});

_R r(int id, int day, int cents, {String? kind, String? desc}) =>
    (id: id, date: DateTime(2026, 11, day), kind: kind, description: desc, signedCents: cents);

String money(int c) => '${c ~/ 100} F';

void main() {
  test('compte en moins : trouve l\'opération qui l\'a fait passer sous zéro', () {
    final e = explainBalance(
      openingCents: 0,
      currentCents: -300000,
      raw: [
        r(1, 1, 500000, desc: 'Salaire'),
        r(2, 5, -800000, desc: 'Loyer'),
        r(3, 9, -0, kind: null),
      ].where((x) => x.signedCents != 0).toList(),
    );
    expect(e.isNegative, isTrue);
    expect(e.wentNegativeAt?.description, 'Loyer');
    expect(e.totalInCents, 500000);
    expect(e.totalOutCents, 800000);
    expect(e.unexplainedCents, 0);
    expect(explanationSentence(e, money), contains('en moins de 3000 F'));
  });

  test('détail par type : dettes, crédits, transferts séparés et triés', () {
    final e = explainBalance(
      openingCents: 100000,
      currentCents: 100000 - 200000 - 50000 + 30000,
      raw: [
        r(1, 1, -200000, kind: LedgerKind.rembDette),
        r(2, 2, -50000, kind: LedgerKind.rembCredit),
        r(3, 3, 30000, kind: LedgerKind.transfert),
      ],
    );
    expect(e.breakdown.first.label, 'Remboursement de dette'); // le plus gros en premier
    expect(e.breakdown.map((b) => b.label), contains('Transferts reçus'));
    expect(e.breakdown.map((b) => b.label), contains('Remboursement de crédit'));
    expect(e.wentNegativeAt?.label, 'Remboursement de dette');
  });

  test('écart non expliqué détecté', () {
    final e = explainBalance(openingCents: 0, currentCents: 10000, raw: [r(1, 1, 4000)]);
    expect(e.unexplainedCents, 6000);
  });

  test('compte positif : pas de « passé sous zéro »', () {
    final e = explainBalance(openingCents: 0, currentCents: 1000, raw: [r(1, 1, 1000)]);
    expect(e.wentNegativeAt, isNull);
    expect(e.isNegative, isFalse);
  });

  test('si le compte repasse positif puis négatif : on retient la dernière bascule', () {
    final e = explainBalance(
      openingCents: 0,
      currentCents: -500,
      raw: [r(1, 1, -1000, desc: 'a'), r(2, 2, 3000), r(3, 3, -3500, desc: 'c')],
    );
    expect(e.wentNegativeAt?.description, 'c');
  });
}
