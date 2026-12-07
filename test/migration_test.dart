import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/money/money.dart';
import 'package:ploutos/features/accounts/data/accounts_repository.dart';
import 'package:ploutos/features/accounts/domain/account_models.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('v1 database upgrades to v2 and keeps its data', () async {
    final dir = Directory.systemTemp.createTempSync('ploutos_mig');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    // Build a current database, then strip it back to the v1 shape.
    var db = AppDatabase(NativeDatabase(file));
    await AccountsRepository(db)
        .createManualAccount(name: 'Old', type: AccountType.checking, startingBalance: const Money(1234, 'EUR'));
    await db.close();
    final raw = sqlite3.open(file.path);
    for (final (table, column) in [
      ('institutions', 'country'),
      ('institutions', 'logo_url'),
      ('institutions', 'last_error'),
      ('accounts', 'provider_ref'),
    ]) {
      raw.execute('ALTER TABLE $table DROP COLUMN $column');
    }
    raw
      ..execute('PRAGMA user_version = 1')
      ..close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final accounts = await AccountsRepository(db).watchAccounts().first;
    expect(accounts.single.account.name, 'Old');
    expect(accounts.single.balance, const Money(1234, 'EUR'));
    expect(accounts.single.account.providerRef, isNull);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, 2);
  });
}
