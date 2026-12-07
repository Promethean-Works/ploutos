import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/ids.dart';
import '../../../core/money/money.dart';
import '../../rules/domain/rule_engine.dart';
import '../domain/transaction_models.dart';

class TransactionsRepository {
  TransactionsRepository(this._db);
  final AppDatabase _db;

  Stream<List<TransactionView>> watchTransactions({String? accountId, String? search, int limit = 500}) {
    final q = _db.select(_db.transactions).join([
      innerJoin(_db.accounts, _db.accounts.id.equalsExp(_db.transactions.accountId)),
      leftOuterJoin(_db.categories, _db.categories.id.equalsExp(_db.transactions.categoryId)),
    ]);
    if (accountId != null) q.where(_db.transactions.accountId.equals(accountId));
    final s = search?.trim();
    if (s != null && s.isNotEmpty) {
      q.where(_db.transactions.payee.like('%$s%') | _db.transactions.description.like('%$s%'));
    }
    q
      ..orderBy([OrderingTerm.desc(_db.transactions.bookedOn), OrderingTerm.desc(_db.transactions.createdAt)])
      ..limit(limit);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          TransactionView(
            tx: r.readTable(_db.transactions),
            accountName: r.readTable(_db.accounts).name,
            category: r.readTableOrNull(_db.categories),
          ),
      ],
    );
  }

  /// Records a manual transaction in the account's currency. When no
  /// [categoryId] is given, the rule engine is tried.
  Future<String> addManual({
    required String accountId,
    required DateTime bookedOn,
    required Money amount,
    required String payee,
    String description = '',
    String? categoryId,
    String? notes,
  }) async {
    final account = await (_db.select(_db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    if (account.currency != amount.currency) {
      throw ArgumentError('Amount is in ${amount.currency}, account is in ${account.currency}');
    }
    var source = categoryId == null ? 'none' : 'user';
    if (categoryId == null) {
      final rules = await _db.select(_db.categoryRules).get();
      categoryId = RuleEngine.categorize(rules, payee: payee, description: description, amountMinor: amount.minor);
      if (categoryId != null) source = 'rule';
    }
    final id = newId();
    await _db
        .into(_db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            accountId: accountId,
            bookedOn: DateTime(bookedOn.year, bookedOn.month, bookedOn.day),
            amountMinor: amount.minor,
            currency: amount.currency,
            payee: payee.trim(),
            description: Value(description.trim()),
            categoryId: Value(categoryId),
            categorySource: Value(source),
            notes: Value(notes),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  Future<void> setCategory(String txId, String? categoryId) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(txId))).write(
        TransactionsCompanion(
          categoryId: Value(categoryId),
          categorySource: Value(categoryId == null ? 'none' : 'user'),
        ),
      );

  Future<void> delete(String txId) => (_db.delete(_db.transactions)..where((t) => t.id.equals(txId))).go();

  /// Earned vs spent per category for [currency] in [from, to).
  ///
  /// Amounts in an income category count as earnings and amounts in an
  /// expense category as spending, so refunds reduce their category's
  /// spending. Uncategorized amounts go by sign. Transfers between the user's
  /// own accounts and pending transactions are excluded.
  Stream<CashFlowStatement> watchCashFlow({required String currency, required DateTime from, required DateTime to}) {
    final q =
        _db.select(_db.transactions).join([
          leftOuterJoin(_db.categories, _db.categories.id.equalsExp(_db.transactions.categoryId)),
        ])..where(
          _db.transactions.currency.equals(currency) &
              _db.transactions.status.equals('booked') &
              _db.transactions.transferPairId.isNull() &
              _db.transactions.bookedOn.isBiggerOrEqualValue(from) &
              _db.transactions.bookedOn.isSmallerThanValue(to),
        );
    return q.watch().map(
      (rows) => buildStatement(currency, [
        for (final r in rows) (r.readTable(_db.transactions), r.readTableOrNull(_db.categories)),
      ]),
    );
  }

  static CashFlowStatement buildStatement(String currency, List<(Transaction, Category?)> rows) {
    final income = <String?, int>{};
    final spending = <String?, int>{};
    final cats = <String, Category>{};
    for (final (tx, cat) in rows) {
      if (cat != null) cats[cat.id] = cat;
      final isIncome = cat != null ? cat.kind == 'income' : tx.amountMinor > 0;
      if (isIncome) {
        income[cat?.id] = (income[cat?.id] ?? 0) + tx.amountMinor;
      } else {
        spending[cat?.id] = (spending[cat?.id] ?? 0) - tx.amountMinor;
      }
    }

    List<CategoryTotal> lines(Map<String?, int> m, String uncategorizedName) {
      final total = m.values.where((v) => v > 0).fold(0, (a, b) => a + b);
      final list = [
        for (final e in m.entries)
          if (e.value != 0)
            CategoryTotal(
              categoryId: e.key,
              name: e.key == null ? uncategorizedName : cats[e.key]!.name,
              iconKey: e.key == null ? null : cats[e.key]!.iconKey,
              total: Money(e.value, currency),
              share: total > 0 && e.value > 0 ? e.value / total : 0,
            ),
      ]..sort((a, b) => b.total.minor.compareTo(a.total.minor));
      return list;
    }

    final earned = income.values.fold(0, (a, b) => a + b);
    final spent = spending.values.fold(0, (a, b) => a + b);
    return CashFlowStatement(
      earned: Money(earned, currency),
      spent: Money(spent, currency),
      income: lines(income, 'Other income'),
      spending: lines(spending, 'Uncategorized'),
    );
  }
}
