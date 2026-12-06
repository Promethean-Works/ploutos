import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/ids.dart';
import '../../../core/money/money.dart';
import '../domain/account_models.dart';

class AccountsRepository {
  AccountsRepository(this._db);
  final AppDatabase _db;

  /// Active accounts with balances, refreshed whenever accounts or
  /// transactions change.
  Stream<List<AccountView>> watchAccounts() {
    final txSum = _db.transactions.amountMinor.sum();
    final query =
        _db.select(_db.accounts).join([
            innerJoin(_db.institutions, _db.institutions.id.equalsExp(_db.accounts.institutionId)),
            leftOuterJoin(
              _db.transactions,
              _db.transactions.accountId.equalsExp(_db.accounts.id) & _db.transactions.status.equals('booked'),
              useColumns: false,
            ),
          ])
          ..addColumns([txSum])
          ..where(_db.accounts.isArchived.equals(false))
          ..groupBy([_db.accounts.id])
          ..orderBy([OrderingTerm.asc(_db.accounts.sortOrder), OrderingTerm.asc(_db.accounts.createdAt)]);

    return query.watch().map(
      (rows) => [
        for (final row in rows)
          _view(row.readTable(_db.accounts), row.readTable(_db.institutions).name, row.read(txSum) ?? 0),
      ],
    );
  }

  Stream<NetWorth> watchNetWorth() => watchAccounts().map(netWorthOf);

  static NetWorth netWorthOf(List<AccountView> accounts) {
    final totals = <String, Money>{};
    for (final a in accounts) {
      final c = a.balance.currency;
      totals[c] = (totals[c] ?? Money.zero(c)) + a.balance;
    }
    return NetWorth(totals);
  }

  static AccountView _view(Account a, String institution, int txSum) => AccountView(
    account: a,
    institutionName: institution,
    balance: Money(a.reportedBalanceMinor ?? a.openingBalanceMinor + txSum, a.currency),
  );

  /// Creates a manually tracked account. For liabilities pass the amount
  /// owed as a positive [startingBalance]; it is stored as negative.
  Future<String> createManualAccount({
    required String name,
    required AccountType type,
    required Money startingBalance,
    Money? creditLimit,
    String? mask,
  }) async {
    final id = newId();
    final opening = type.isLiability ? -startingBalance.minor.abs() : startingBalance.minor;
    final count = await _db.accounts.count().getSingle();
    await _db
        .into(_db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: id,
            institutionId: manualInstitutionId,
            name: name.trim(),
            type: type.dbValue,
            currency: startingBalance.currency,
            openingBalanceMinor: Value(opening),
            creditLimitMinor: Value(creditLimit?.minor.abs()),
            mask: Value(mask?.trim().isEmpty ?? true ? null : mask!.trim()),
            sortOrder: Value(count),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  Future<void> rename(String accountId, String name) => (_db.update(
    _db.accounts,
  )..where((a) => a.id.equals(accountId))).write(AccountsCompanion(name: Value(name.trim())));

  Future<void> archive(String accountId) => (_db.update(
    _db.accounts,
  )..where((a) => a.id.equals(accountId))).write(const AccountsCompanion(isArchived: Value(true)));
}
