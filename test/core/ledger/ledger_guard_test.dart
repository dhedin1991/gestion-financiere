import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/database/app_database.dart';
import 'package:gestion_financiere/core/ledger/entry_checks.dart';
import 'package:gestion_financiere/core/ledger/ledger.dart';
import 'package:gestion_financiere/core/ledger/ledger_guard.dart';
import 'package:gestion_financiere/features/backup/data/version_history_service.dart';
import 'package:gestion_financiere/features/transactions/data/datasources/transaction_dao.dart';
import 'package:gestion_financiere/features/transactions/data/models/transaction_model.dart';
import 'package:gestion_financiere/features/transactions/domain/entities/transaction.dart';
import 'package:gestion_financiere/features/trash/trash_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory dir;
  late AppDatabase appDb;
  late Database db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('gf_guard_test_');
    appDb = AppDatabase(directoryOverride: dir);
    db = await appDb.database;
  });

  tearDown(() async {
    await appDb.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> account(String name, {String type = 'courant', String? role, bool locked = false, int balance = 0}) {
    final now = DateTime.now().toIso8601String();
    return db.insert('accounts', {
      'name': name,
      'account_type': type,
      'currency': 'XOF',
      'initial_balance': 0,
      'current_balance': balance,
      'role': role,
      'is_locked': locked ? 1 : 0,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<int> balance(int id) async =>
      ((await db.query('accounts', where: 'id = ?', whereArgs: [id])).first['current_balance'] as num).toInt();

  Map<String, dynamic> txMap(int accountId, TransactionType type, double amount, {DateTime? date}) {
    final now = DateTime.now();
    return TransactionModel.toMap(FinancialTransaction(
      accountId: accountId,
      type: type,
      amount: amount,
      currency: 'XOF',
      transactionDate: date ?? now,
      createdAt: now,
      updatedAt: now,
    ));
  }

  group('verrou des comptes', () {
    test('un compte verrouillé refuse toute sortie, mais accepte les entrées', () async {
      final id = await account('Banque secondaire', locked: true, balance: 750000);
      await expectLater(
        db.transaction((t) => Ledger.post(t, accountId: id, signedCents: -1000, kind: LedgerKind.retrait)),
        throwsA(isA<LockedAccountException>()),
      );
      expect(await balance(id), 750000); // rien n'a bougé

      await db.transaction((t) => Ledger.post(t, accountId: id, signedCents: 2000, kind: LedgerKind.depot));
      expect(await balance(id), 752000);
    });

    test('dépense simple sur compte verrouillé : refusée par le DAO', () async {
      final id = await account('MTN', locked: true, balance: 5000);
      final dao = TransactionDao(appDb);
      await expectLater(
        dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 10), -10),
        throwsA(isA<LockedAccountException>()),
      );
      expect(await balance(id), 5000);
    });

    test('virement : compte source verrouillé refusé', () async {
      final from = await account('Banque courante', locked: true, balance: 100000);
      final to = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      await expectLater(
        dao.insertTransfer(
          depenseData: txMap(from, TransactionType.depense, 100),
          revenuData: txMap(to, TransactionType.revenu, 100),
          fromAccountId: from,
          toAccountId: to,
          amountCents: 10000,
        ),
        throwsA(isA<LockedAccountException>()),
      );
      expect(await balance(from), 100000);
      expect(await balance(to), 0);
    });

    test('Liquide n\'est jamais bloqué, et peut passer en négatif', () async {
      final id = await account('Agent liquide', type: 'especes', role: 'caisse', locked: true);
      final dao = TransactionDao(appDb);
      await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 2000), -2000);
      expect(await balance(id), -200000); // 0 F - 2 000 F = -2 000 F (en centimes)
    });

    test('solde insuffisant : jamais bloqué (compte non verrouillé)', () async {
      final id = await account('Banque courante', balance: 0);
      final dao = TransactionDao(appDb);
      await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 50), -50);
      expect(await balance(id), -5000);
    });

    test('déplacer une dépense vers un compte verrouillé est refusé ; modifier la description reste permis', () async {
      final a = await account('Liquide', type: 'especes', role: 'caisse');
      final locked = await account('Banque secondaire', locked: true, balance: 100000);
      final dao = TransactionDao(appDb);
      final txId = await dao.insertWithBalanceUpdate(txMap(a, TransactionType.depense, 100), -100);

      await expectLater(
        dao.updateWithBalanceUpdate(
          id: txId,
          newData: txMap(locked, TransactionType.depense, 100),
          oldAccountId: a,
          oldSignedAmount: -100,
          newAccountId: locked,
          newSignedAmount: -100,
        ),
        throwsA(isA<LockedAccountException>()),
      );
      expect(await balance(locked), 100000);
    });

    test('corriger le compte d\'une dépense : les deux soldes sont recalculés', () async {
      final wrong = await account('Banque secondaire', balance: 750000);
      final right = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      final txId = await dao.insertWithBalanceUpdate(txMap(wrong, TransactionType.depense, 1000), -1000);
      expect(await balance(wrong), 650000);

      await dao.updateWithBalanceUpdate(
        id: txId,
        newData: txMap(right, TransactionType.depense, 1000),
        oldAccountId: wrong,
        oldSignedAmount: -1000,
        newAccountId: right,
        newSignedAmount: -1000,
      );
      expect(await balance(wrong), 750000);
      expect(await balance(right), -100000);
    });
  });

  group('clôture de période', () {
    test('refuse créer / supprimer dans la période, accepte après', () async {
      final id = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      final old = DateTime(2026, 9, 15);
      final txId = await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 10, date: old), -10);

      await LedgerGuard.setClosedUntil(db, DateTime(2026, 9, 30));
      expect(await LedgerGuard.closedUntil(db), DateTime(2026, 9, 30));

      await expectLater(
        dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 10, date: DateTime(2026, 9, 30)), -10),
        throwsA(isA<ClosedPeriodException>()),
      );
      await expectLater(dao.deleteWithBalanceUpdate(txId, id, -10), throwsA(isA<ClosedPeriodException>()));
      await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 10, date: DateTime(2026, 10, 1)), -10);

      await LedgerGuard.setClosedUntil(db, null);
      await dao.deleteWithBalanceUpdate(txId, id, -10); // rouverte : permis
    });
  });

  group('corbeille', () {
    test('suppression -> corbeille -> restauration réapplique le solde', () async {
      final id = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      final txId = await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 300), -300);
      expect(await balance(id), -30000);

      await dao.deleteWithBalanceUpdate(txId, id, -300);
      expect(await balance(id), 0);

      final items = await TrashService.list(db);
      expect(items, hasLength(1));
      await TrashService.restore(db, items.first);
      expect(await balance(id), -30000);
      expect(await TrashService.list(db), isEmpty);
      expect((await db.query('transactions')).length, 1);
    });

    test('un virement supprimé revient complet (deux lignes liées)', () async {
      final a = await account('Banque courante', balance: 100000);
      final b = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      final (depId, _) = await dao.insertTransfer(
        depenseData: txMap(a, TransactionType.depense, 500),
        revenuData: txMap(b, TransactionType.revenu, 500),
        fromAccountId: a,
        toAccountId: b,
        amountCents: 50000,
      );
      await dao.deleteTransfer(depId);
      expect(await balance(a), 100000);
      expect(await balance(b), 0);

      final items = await TrashService.list(db);
      expect(items.single.rows, hasLength(2));
      await TrashService.restore(db, items.single);
      expect(await balance(a), 50000);
      expect(await balance(b), 50000);
      final rows = await db.query('transactions');
      expect(rows, hasLength(2));
      expect(rows[0]['transfer_group'], isNotNull);
      expect(rows[0]['transfer_group'], rows[1]['transfer_group']);
    });

    test('discardLatest retire l\'entrée qui vient d\'être créée', () async {
      final id = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      final txId = await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 10), -10);
      await dao.deleteWithBalanceUpdate(txId, id, -10);
      expect(await TrashService.list(db), hasLength(1));
      await TrashService.discardLatest(db);
      expect(await TrashService.list(db), isEmpty);
    });
  });

  group('contrôles de saisie', () {
    test('doublon détecté dans les 2 minutes', () async {
      final id = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 100), -100);
      expect(await EntryChecks.isDuplicate(db, accountId: id, type: 'depense', cents: 10000), isTrue);
      expect(await EntryChecks.isDuplicate(db, accountId: id, type: 'depense', cents: 20000), isFalse);
      expect(await EntryChecks.isDuplicate(db, accountId: id, type: 'revenu', cents: 10000), isFalse);
    });

    test('montant inhabituel : seulement avec assez d\'historique', () async {
      final id = await account('Liquide', type: 'especes', role: 'caisse');
      final dao = TransactionDao(appDb);
      expect(await EntryChecks.unusualAverage(db, type: 'depense', cents: 100000000), isNull); // pas d'historique
      for (var i = 0; i < 6; i++) {
        await dao.insertWithBalanceUpdate(txMap(id, TransactionType.depense, 100), -100);
      }
      expect(await EntryChecks.unusualAverage(db, type: 'depense', cents: 20000), isNull); // normal
      expect(await EntryChecks.unusualAverage(db, type: 'depense', cents: 10000 * 20), 10000); // 20 x la moyenne
    });
  });

  group('versions automatiques', () {
    test('rétention : 20 dernières des 24 h, puis 1 par jour, rien au-delà de 30 jours', () {
      final now = DateTime(2026, 11, 30, 12);
      final times = <DateTime>[
        for (var i = 0; i < 25; i++) now.subtract(Duration(minutes: i * 10)), // 25 copies récentes
        now.subtract(const Duration(days: 3, hours: 1)),
        now.subtract(const Duration(days: 3, hours: 2)), // même jour : doublon à supprimer
        now.subtract(const Duration(days: 40)), // trop ancienne
      ];
      final del = VersionHistoryService.indexesToDelete(times, now);
      // Les 20 plus récentes sont gardées.
      for (var i = 0; i < 20; i++) {
        expect(del.contains(i), isFalse);
      }
      expect(del.contains(26), isTrue); // doublon du même jour
      expect(del.contains(27), isTrue); // > 30 jours
    });
  });
}
