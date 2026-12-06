import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';

enum AccountType {
  checking('Checking'),
  savings('Savings'),
  creditCard('Credit card'),
  cash('Cash'),
  investment('Investment'),
  loan('Loan');

  const AccountType(this.label);
  final String label;

  /// Value stored in `accounts.type`.
  String get dbValue => switch (this) {
        AccountType.creditCard => 'credit_card',
        _ => name,
      };

  static AccountType fromDb(String v) =>
      values.firstWhere((t) => t.dbValue == v, orElse: () => AccountType.checking);

  /// Liabilities carry negative balances (money owed).
  bool get isLiability => this == AccountType.creditCard || this == AccountType.loan;
}

/// An account with its current balance resolved.
class AccountView {
  const AccountView({required this.account, required this.balance, required this.institutionName});

  final Account account;
  final Money balance;
  final String institutionName;

  AccountType get type => AccountType.fromDb(account.type);

  Money? get creditLimit =>
      account.creditLimitMinor == null ? null : Money(account.creditLimitMinor!, account.currency);

  /// Share of the credit limit in use, 0..1, for credit cards with a limit.
  double? get utilization {
    final limit = account.creditLimitMinor;
    if (limit == null || limit <= 0) return null;
    final owed = balance.minor < 0 ? -balance.minor : 0;
    return (owed / limit).clamp(0, 1).toDouble();
  }
}

/// Net worth split by currency (no FX conversion is applied).
class NetWorth {
  const NetWorth(this.byCurrency);
  final Map<String, Money> byCurrency;

  Money inCurrency(String currency) => byCurrency[currency] ?? Money.zero(currency);
}
