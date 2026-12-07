import '../../../../core/money/money.dart';
import '../../../accounts/domain/account_models.dart';
import '../../domain/bank_models.dart';

/// Pure mapping from Plaid JSON to provider-neutral models.
///
/// Plaid amounts are positive when money leaves the account; credit and loan
/// balances are positive amounts owed. Ploutos uses negative for both.
abstract final class PlaidMapper {
  static AccountType accountType(String? type, String? subtype) => switch (type) {
    'credit' => AccountType.creditCard,
    'loan' => AccountType.loan,
    'investment' || 'brokerage' => AccountType.investment,
    'depository' => switch (subtype) {
      'savings' || 'money market' || 'cd' || 'hsa' => AccountType.savings,
      'cash management' || 'prepaid' || 'paypal' => AccountType.checking,
      _ => AccountType.checking,
    },
    _ => AccountType.checking,
  };

  static BankAccount account(Json j) {
    final type = accountType(j['type'] as String?, j['subtype'] as String?);
    final balances = (j['balances'] as Json?) ?? const {};
    final currency =
        (balances['iso_currency_code'] as String?) ?? (balances['unofficial_currency_code'] as String?) ?? 'USD';
    final current = _money(balances['current'], currency);
    final limit = _money(balances['limit'], currency);
    return BankAccount(
      externalId: j['account_id'] as String,
      providerRef: j['account_id'] as String,
      name: _nonEmpty(j['name']) ?? _nonEmpty(j['official_name']) ?? type.label,
      type: type,
      currency: currency,
      mask: _nonEmpty(j['mask']),
      balance: current == null ? null : (type.isLiability ? -current.abs() : current),
      creditLimit: type == AccountType.creditCard ? limit : null,
    );
  }

  static BankTransaction transaction(Json j, String accountCurrency) {
    final currency =
        (j['iso_currency_code'] as String?) ?? (j['unofficial_currency_code'] as String?) ?? accountCurrency;
    final plaidAmount = _money(j['amount'], currency) ?? Money.zero(currency);
    final date = DateTime.parse((j['date'] as String?) ?? (j['authorized_date'] as String));
    final name = _nonEmpty(j['name']) ?? '';
    final merchant = _nonEmpty(j['merchant_name']);
    return BankTransaction(
      externalId: j['transaction_id'] as String,
      bookedOn: DateTime(date.year, date.month, date.day),
      amount: -plaidAmount,
      payee: merchant ?? (name.isEmpty ? 'Transaction' : name),
      description: merchant != null && name != merchant ? name : '',
      status: j['pending'] == true ? BankTransactionStatus.pending : BankTransactionStatus.booked,
      categoryHint: categoryFor(j['personal_finance_category'] as Json?),
    );
  }

  /// Maps Plaid's personal finance category to a seeded Ploutos category id.
  static String? categoryFor(Json? pfc) {
    final primary = pfc?['primary'] as String?;
    final detailed = pfc?['detailed'] as String? ?? '';
    return switch (primary) {
      'INCOME' => switch (detailed) {
        'INCOME_WAGES' => 'grp_income_0',
        'INCOME_DIVIDENDS' || 'INCOME_INTEREST_EARNED' => 'grp_income_1',
        _ => 'grp_income_2',
      },
      'RENT_AND_UTILITIES' => detailed == 'RENT_AND_UTILITIES_RENT' ? 'grp_needs_0' : 'grp_needs_2',
      'HOME_IMPROVEMENT' => 'grp_needs_0',
      'FOOD_AND_DRINK' => detailed == 'FOOD_AND_DRINK_GROCERIES' ? 'grp_needs_1' : 'grp_wants_0',
      'TRANSPORTATION' => 'grp_needs_3',
      'MEDICAL' => 'grp_needs_4',
      'ENTERTAINMENT' => 'grp_wants_1',
      'GENERAL_MERCHANDISE' => 'grp_wants_2',
      'PERSONAL_CARE' => 'grp_wants_2',
      'TRAVEL' => 'grp_wants_4',
      'LOAN_PAYMENTS' => 'grp_savings_1',
      _ => null, // transfers, bank fees, government etc. stay for the user or rules
    };
  }

  static Money? _money(Object? value, String currency) {
    if (value == null) return null;
    // Plaid sends JSON numbers; format with enough digits and parse exactly.
    final digits = Money.minorUnitDigits(currency);
    return Money.fromDecimal((value as num).toStringAsFixed(digits), currency);
  }

  static String? _nonEmpty(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
}
