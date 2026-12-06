import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/accounts/data/accounts_repository.dart';
import '../features/accounts/domain/account_models.dart';
import '../features/categories/data/categories_repository.dart';
import '../features/transactions/data/transactions_repository.dart';
import '../features/transactions/domain/transaction_models.dart';
import 'database/app_database.dart';
import 'security/key_vault.dart';

/// Opened in `main()` (needs the async key from the vault); override in tests.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

final keyVaultProvider = Provider<KeyVault>(
  (ref) => throw UnimplementedError('keyVaultProvider must be overridden'),
);

/// Currency used for the net-worth headline and the analytics statement.
final baseCurrencyProvider = Provider<String>((ref) => 'EUR');

// ---- Repositories ----------------------------------------------------------

final accountsRepositoryProvider = Provider((ref) => AccountsRepository(ref.watch(databaseProvider)));
final transactionsRepositoryProvider = Provider((ref) => TransactionsRepository(ref.watch(databaseProvider)));
final categoriesRepositoryProvider = Provider((ref) => CategoriesRepository(ref.watch(databaseProvider)));

// ---- Streams ---------------------------------------------------------------

final accountsProvider = StreamProvider<List<AccountView>>(
  (ref) => ref.watch(accountsRepositoryProvider).watchAccounts(),
);

final netWorthProvider = Provider<AsyncValue<NetWorth>>(
  (ref) => ref.watch(accountsProvider).whenData(AccountsRepository.netWorthOf),
);

final transactionSearchProvider = NotifierProvider<TransactionSearch, String>(TransactionSearch.new);

class TransactionSearch extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value;
}

final transactionsProvider = StreamProvider<List<TransactionView>>((ref) {
  final search = ref.watch(transactionSearchProvider);
  return ref.watch(transactionsRepositoryProvider).watchTransactions(search: search);
});

final categoriesProvider = StreamProvider<List<CategoryGroupWithCategories>>(
  (ref) => ref.watch(categoriesRepositoryProvider).watchGrouped(),
);

/// Selected analytics month (first day of the month).
final analyticsMonthProvider = NotifierProvider<AnalyticsMonth, DateTime>(AnalyticsMonth.new);

class AnalyticsMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  void shift(int months) => state = DateTime(state.year, state.month + months);
}

final cashFlowProvider = StreamProvider<CashFlowStatement>((ref) {
  final month = ref.watch(analyticsMonthProvider);
  return ref.watch(transactionsRepositoryProvider).watchCashFlow(
        currency: ref.watch(baseCurrencyProvider),
        from: month,
        to: DateTime(month.year, month.month + 1),
      );
});
