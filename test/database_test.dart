import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/money/money.dart';
import 'package:ploutos/features/accounts/data/accounts_repository.dart';
import 'package:ploutos/features/accounts/domain/account_models.dart';
import 'package:ploutos/features/transactions/data/transactions_repository.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late AppDatabase db;
  late AccountsRepository accounts;
  late TransactionsRepository txs;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    accounts = AccountsRepository(db);
    txs = TransactionsRepository(db);
  });
  tearDown(() => db.close());

  test('database file is encrypted at rest and needs the right key', () {
    final dir = Directory.systemTemp.createTempSync('ploutos_enc');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/enc.sqlite';

    final raw = sqlite3.open(path);
    expect(AppDatabase.hasCipherSupport(raw), isTrue);
    AppDatabase.applyEncryptionKey(raw, "right'key");
    raw
      ..execute('CREATE TABLE t (v TEXT)')
      ..execute("INSERT INTO t VALUES ('secret balance')")
      ..close();

    final header = File(path).readAsBytesSync().sublist(0, 16);
    expect(String.fromCharCodes(header), isNot(startsWith('SQLite format 3')));

    final wrong = sqlite3.open(path);
    addTearDown(wrong.close);
    expect(() => AppDatabase.applyEncryptionKey(wrong, 'wrong'), throwsA(isA<SqliteException>()));

    final right = sqlite3.open(path);
    addTearDown(right.close);
    AppDatabase.applyEncryptionKey(right, "right'key");
    expect(right.select('SELECT v FROM t').single['v'], 'secret balance');
  });

  test('seeds the manual institution and categories', () async {
    final inst = await db.select(db.institutions).get();
    expect(inst.single.id, manualInstitutionId);
    final cats = await db.select(db.categories).get();
    expect(cats.where((c) => c.kind == 'income'), isNotEmpty);
    expect(cats.where((c) => c.kind == 'expense').length, greaterThan(5));
  });

  test('manual balance = opening + booked transactions; credit card is negative', () async {
    final checking = await accounts.createManualAccount(
      name: 'Checking',
      type: AccountType.checking,
      startingBalance: const Money(100000, 'EUR'),
    );
    await accounts.createManualAccount(
      name: 'Card',
      type: AccountType.creditCard,
      startingBalance: const Money(42000, 'EUR'),
      creditLimit: const Money(200000, 'EUR'),
    );

    await txs.addManual(
      accountId: checking,
      bookedOn: DateTime(2026, 12, 1),
      amount: const Money(-480, 'EUR'),
      payee: 'Coffee',
    );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'pending',
            accountId: checking,
            bookedOn: DateTime(2026, 12, 2),
            amountMinor: -99999,
            currency: 'EUR',
            payee: 'Pending',
            status: const Value('pending'),
            createdAt: DateTime.now(),
          ),
        );

    final views = await accounts.watchAccounts().first;
    final byName = {for (final v in views) v.account.name: v};
    expect(byName['Checking']!.balance, const Money(99520, 'EUR'));
    expect(byName['Card']!.balance, const Money(-42000, 'EUR'));
    expect(byName['Card']!.utilization, closeTo(0.21, 1e-9));
    expect(AccountsRepository.netWorthOf(views).inCurrency('EUR'), const Money(57520, 'EUR'));
  });

  test('re-syncing the same external transaction is rejected', () async {
    final a = await accounts.createManualAccount(
      name: 'A',
      type: AccountType.checking,
      startingBalance: const Money.zero('EUR'),
    );
    TransactionsCompanion row(String id) => TransactionsCompanion.insert(
      id: id,
      accountId: a,
      externalId: const Value('ext-1'),
      bookedOn: DateTime(2026),
      amountMinor: -1,
      currency: 'EUR',
      payee: 'X',
      createdAt: DateTime.now(),
    );
    await db.into(db.transactions).insert(row('1'));
    expect(() => db.into(db.transactions).insert(row('2')), throwsA(isA<SqliteException>()));
  });

  test('rules categorize manual transactions', () async {
    final a = await accounts.createManualAccount(
      name: 'A',
      type: AccountType.checking,
      startingBalance: const Money.zero('EUR'),
    );
    await db
        .into(db.categoryRules)
        .insert(
          CategoryRulesCompanion.insert(
            id: 'r1',
            field: 'payee',
            operator: 'contains',
            pattern: 'starbucks',
            categoryId: 'grp_wants_0',
          ),
        );
    final id = await txs.addManual(
      accountId: a,
      bookedOn: DateTime(2026, 12, 1),
      amount: const Money(-480, 'EUR'),
      payee: 'STARBUCKS Lisboa',
    );
    final tx = await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
    expect(tx.categoryId, 'grp_wants_0');
    expect(tx.categorySource, 'rule');
  });

  test('cash flow: income vs spending per category, refunds net, transfers excluded', () async {
    final a = await accounts.createManualAccount(
      name: 'A',
      type: AccountType.checking,
      startingBalance: const Money.zero('EUR'),
    );
    Future<void> add(int minor, String payee, String? cat) => txs.addManual(
      accountId: a,
      bookedOn: DateTime(2026, 11, 15),
      amount: Money(minor, 'EUR'),
      payee: payee,
      categoryId: cat,
    );
    await add(420000, 'Employer', 'grp_income_0');
    await add(-145000, 'Landlord', 'grp_needs_0');
    await add(-10000, 'Shop', 'grp_wants_2');
    await add(2500, 'Shop refund', 'grp_wants_2');
    await add(-3000, 'Mystery', null);
    await add(-50000, 'To savings', null);
    await (db.update(
      db.transactions,
    )..where((t) => t.payee.equals('To savings'))).write(const TransactionsCompanion(transferPairId: Value('other')));
    await add(-777, 'December', 'grp_wants_2'); // outside the period
    await (db.update(
      db.transactions,
    )..where((t) => t.payee.equals('December'))).write(TransactionsCompanion(bookedOn: Value(DateTime(2026, 12, 1))));

    final s = await txs.watchCashFlow(currency: 'EUR', from: DateTime(2026, 11), to: DateTime(2026, 12)).first;
    expect(s.earned, const Money(420000, 'EUR'));
    expect(s.spent, const Money(145000 + 7500 + 3000, 'EUR'));
    expect(s.net, const Money(420000 - 155500, 'EUR'));
    expect(s.spending.first.name, 'Rent & housing');
    expect(s.spending.map((l) => l.name), contains('Uncategorized'));
    expect(s.spending.firstWhere((l) => l.name == 'Shopping').total, const Money(7500, 'EUR'));
    expect(s.spending.fold<double>(0, (a, l) => a + l.share), closeTo(1, 1e-9));
  });
}
