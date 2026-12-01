import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/database/app_database.dart';
import 'package:gestion_financiere/core/ledger/ledger.dart';
import 'package:gestion_financiere/features/savings/data/datasources/savings_dao.dart';
import 'package:gestion_financiere/features/trash/trash_hooks.dart';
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
    dir = Directory.systemTemp.createTempSync('gf_bundle_test_');
    appDb = AppDatabase(directoryOverride: dir);
    db = await appDb.database;
  });

  tearDown(() async {
    await appDb.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<int> account(String name, {String type = 'courant', String? role, int balance = 0}) {
    final now = DateTime.now().toIso8601String();
    return db.insert('accounts', {
      'name': name,
      'account_type': type,
      'currency': 'XOF',
      'initial_balance': 0,
      'current_balance': balance,
      'role': role,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<int> balance(int id) async =>
      ((await db.query('accounts', where: 'id = ?', whereArgs: [id])).first['current_balance'] as num).toInt();

  test('dette supprimée -> corbeille -> restaurée : lignes, liens et soldes rétablis', () async {
    final acc = await account('Liquide', type: 'especes', role: 'caisse');
    final now = DateTime.now().toIso8601String();
    final debtId = await db.insert('debts', {
      'type': 'dette',
      'person_name': 'Djimy',
      'total_amount': 100.0,
      'currency': 'XOF',
      'account_id': acc,
      'created_at': now,
      'updated_at': now,
    });
    // Argent reçu (dette contractée) puis un remboursement.
    await db.transaction((t) => Ledger.post(t,
        accountId: acc, signedCents: 10000, kind: LedgerKind.detteRecue, refId: debtId, currency: 'XOF'));
    final payId = await db.insert('debt_payments', {
      'debt_id': debtId,
      'amount': 3000.0,
      'payment_date': now,
      'created_at': now,
    });
    await db.transaction((t) => Ledger.post(t,
        accountId: acc, signedCents: -3000, kind: LedgerKind.rembDette, refId: payId, currency: 'XOF'));
    expect(await balance(acc), 7000);

    // Suppression de la dette (comme DebtDao.deleteDebtWithBalanceReversal).
    await TrashHooks.debt(appDb, debtId, () async {
      await db.transaction((t) async {
        await Ledger.unpost(t, kinds: [LedgerKind.rembDette], refId: payId);
        await Ledger.unpost(t, kinds: [LedgerKind.detteRecue], refId: debtId);
        await t.delete('debts', where: 'id = ?', whereArgs: [debtId]);
      });
    });
    expect(await balance(acc), 0);
    expect(await db.query('debts'), isEmpty);
    expect(await db.query('debt_payments'), isEmpty); // cascade

    final items = await TrashService.list(db);
    expect(items, hasLength(1));
    expect(items.single.kind, 'bundle');
    expect(items.single.label, contains('Djimy'));

    await TrashService.restore(db, items.single);
    expect(await balance(acc), 7000); // soldes rétablis
    final debts = await db.query('debts');
    expect(debts.single['id'], debtId); // même identifiant : liens intacts
    expect((await db.query('debt_payments')).single['id'], payId);
    expect(await db.query('transactions'), hasLength(2));
    expect(await TrashService.list(db), isEmpty);
  });

  test('épargne supprimée : l\'argent revient sur le compte, restaurable', () async {
    final acc = await account('Banque', balance: 100000);
    final now = DateTime.now().toIso8601String();
    final savId = await db.insert('savings', {
      'name': 'Voyage',
      'account_id': acc,
      'current_balance': 20000.0,
      'currency': 'XOF',
      'category': 'libre',
      'created_at': now,
      'updated_at': now,
    });
    final mvId = await db.insert('savings_transactions', {
      'savings_id': savId,
      'type': 'versement',
      'amount': 20000.0,
      'date': now,
      'created_at': now,
    });
    await db.transaction((t) => Ledger.post(t,
        accountId: acc, signedCents: -20000, kind: LedgerKind.epargneObjectif, refId: mvId));
    expect(await balance(acc), 80000);

    await TrashHooks.savings(appDb, savId, () => SavingsDao(appDb).delete(savId));
    expect(await balance(acc), 100000); // l'argent est revenu : plus de « compte en moins » mystérieux
    expect(await db.query('savings'), isEmpty);

    final items = await TrashService.list(db);
    expect(items, hasLength(1));
    await TrashService.restore(db, items.single);
    expect(await balance(acc), 80000);
    expect((await db.query('savings')).single['id'], savId);
    expect(await db.query('savings_transactions'), hasLength(1));
  });

  test('compte supprimé : ses opérations reviennent avec lui', () async {
    final acc = await account('MTN MoMo', balance: 50000);
    final other = await account('Liquide', type: 'especes', role: 'caisse');
    await db.transaction((t) => Ledger.post(t, accountId: acc, signedCents: -1000, kind: LedgerKind.retrait));
    expect(await balance(acc), 49000);

    await TrashHooks.account(appDb, acc, () async {
      await db.delete('accounts', where: 'id = ?', whereArgs: [acc]);
    });
    expect(await db.query('accounts', where: 'id = ?', whereArgs: [acc]), isEmpty);
    expect(await db.query('transactions'), isEmpty); // cascade

    await TrashService.restore(db, (await TrashService.list(db)).single);
    expect(await balance(acc), 49000);
    expect(await db.query('transactions'), hasLength(1));
    expect(await balance(other), 0); // l'autre compte n'a pas bougé
  });

  test('ligne simple (patrimoine) restaurée', () async {
    final now = DateTime.now().toIso8601String();
    final cols = await db.rawQuery('PRAGMA table_info(patrimoine_items)');
    expect(cols, isNotEmpty);
    final id = await db.insert('patrimoine_items', {
      'name': 'Terrain',
      'category': 'immobilier',
      'estimated_value': 5000000.0,
      'currency': 'XOF',
      'created_at': now,
      'updated_at': now,
    });
    await TrashHooks.row(appDb, 'patrimoine_items', id, 'Patrimoine : Terrain',
        () => db.delete('patrimoine_items', where: 'id = ?', whereArgs: [id]));
    expect(await db.query('patrimoine_items'), isEmpty);
    await TrashService.restore(db, (await TrashService.list(db)).single);
    expect((await db.query('patrimoine_items')).single['id'], id);
  });

  test('si la suppression échoue, rien n\'est mis dans la corbeille', () async {
    await expectLater(
      TrashHooks.row(appDb, 'budgets', 1, 'Budget', () async => throw StateError('boom')),
      throwsStateError,
    );
    expect(await TrashService.list(db), isEmpty);
  });
}
