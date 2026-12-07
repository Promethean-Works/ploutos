import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';

class TransactionView {
  const TransactionView({required this.tx, required this.accountName, this.category});

  final Transaction tx;
  final String accountName;
  final Category? category;

  Money get amount => Money(tx.amountMinor, tx.currency);
  bool get isUncategorized => tx.categoryId == null && tx.transferPairId == null;
  bool get isTransfer => tx.transferPairId != null;
}

/// One line of the earned-vs-spent statement.
class CategoryTotal {
  const CategoryTotal({
    required this.categoryId,
    required this.name,
    this.iconKey,
    required this.total,
    required this.share,
  });

  /// Null for the "Uncategorized" bucket.
  final String? categoryId;
  final String name;
  final String? iconKey;

  /// Always positive.
  final Money total;

  /// Share of the side's total, 0..1.
  final double share;
}

/// Earned − spent for a period in one currency, internal transfers excluded.
class CashFlowStatement {
  const CashFlowStatement({required this.earned, required this.spent, required this.income, required this.spending});

  final Money earned;
  final Money spent;
  final List<CategoryTotal> income;
  final List<CategoryTotal> spending;

  Money get net => earned - spent;
}
