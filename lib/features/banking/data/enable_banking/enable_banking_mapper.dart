import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../../core/money/money.dart';
import '../../../accounts/domain/account_models.dart';
import '../../domain/bank_models.dart';
import 'enable_banking_client.dart';

/// Pure mapping from Enable Banking JSON to provider-neutral models.
abstract final class EnableBankingMapper {
  static Bank bank(Json j) => Bank(
    name: j['name'] as String,
    country: j['country'] as String,
    logoUrl: j['logo'] as String?,
    bic: j['bic'] as String?,
    maxConsentDays: ((j['maximum_consent_validity'] as num?)?.toInt() ?? 90 * 86400) ~/ 86400,
  );

  static AccountType accountType(String? cashAccountType) => switch (cashAccountType) {
    'SVGS' => AccountType.savings,
    'CARD' => AccountType.creditCard,
    'LOAN' => AccountType.loan,
    'CASH' => AccountType.cash,
    _ => AccountType.checking,
  };

  /// Maps a session account plus its balances. Returns null for accounts the
  /// session cannot read (no `uid`).
  static BankAccount? account(Json j, List<Json> balances) {
    final uid = j['uid'] as String?;
    if (uid == null) return null;
    final currency = (j['currency'] as String?) ?? 'XXX';
    final ids = j['account_id'] as Json?;
    final iban = ids?['iban'] as String?;
    final other = (ids?['other'] as Json?)?['identification'] as String?;
    final number = iban ?? other;
    final type = accountType(j['cash_account_type'] as String?);
    final limit = (j['credit_limit'] as Json?);
    return BankAccount(
      externalId: (j['identification_hash'] as String?) ?? uid,
      providerRef: uid,
      name: _firstNonEmpty([j['details'], j['product'], j['name']]) ?? type.label,
      type: type,
      currency: currency,
      mask: number != null && number.length >= 4 ? number.substring(number.length - 4) : null,
      balance: balance(balances, currency),
      creditLimit: limit == null ? null : _amount(limit, currency),
    );
  }

  /// Preferred balance types, most to least "current booked".
  static const balancePreference = ['CLBD', 'ITBD', 'XPCD', 'ITAV', 'CLAV', 'OPBD', 'OTHR'];

  static Money? balance(List<Json> balances, String currency) {
    Json? pick;
    var best = balancePreference.length + 1;
    for (final b in balances) {
      final rank = balancePreference.indexOf(b['balance_type'] as String? ?? '');
      final r = rank < 0 ? balancePreference.length : rank;
      if (r < best) {
        best = r;
        pick = b;
      }
    }
    final amount = pick?['balance_amount'] as Json?;
    return amount == null ? null : _amount(amount, currency);
  }

  /// Maps a transaction; null for statuses that never affect the balance
  /// (cancelled, rejected, scheduled).
  static BankTransaction? transaction(Json j, String accountCurrency) {
    final status = switch (j['status'] as String?) {
      'BOOK' => BankTransactionStatus.booked,
      'PDNG' || 'HOLD' => BankTransactionStatus.pending,
      null => BankTransactionStatus.booked,
      _ => null,
    };
    if (status == null) return null;

    final amountJson = j['transaction_amount'] as Json;
    final currency = (amountJson['currency'] as String?) ?? accountCurrency;
    final abs = Money.fromDecimal(amountJson['amount'].toString(), currency).abs();
    final isDebit = j['credit_debit_indicator'] == 'DBIT';
    final amount = isDebit ? -abs : abs;

    final dateText = _firstNonEmpty([j['booking_date'], j['value_date'], j['transaction_date']]);
    final bookedOn = dateText == null ? DateTime.now() : DateTime.parse(dateText);

    final remittance = (j['remittance_information'] as List?)?.whereType<String>().join(' ').trim() ?? '';
    final party = (isDebit ? j['creditor'] : j['debtor']) as Json?;
    final counterparty = party?['name'];
    final payee =
        _firstNonEmpty([counterparty, remittance, (j['bank_transaction_code'] as Json?)?['description'], j['note']]) ??
        (isDebit ? 'Payment' : 'Deposit');

    return BankTransaction(
      externalId:
          _firstNonEmpty([j['entry_reference'], j['transaction_id']]) ??
          (status == BankTransactionStatus.booked ? syntheticId(j) : null),
      bookedOn: DateTime(bookedOn.year, bookedOn.month, bookedOn.day),
      amount: amount,
      payee: _tidy(payee),
      description: remittance == payee ? '' : remittance,
      status: status,
    );
  }

  /// Deterministic id for booked transactions without a bank reference, so a
  /// re-sync of the same data does not duplicate it.
  static String syntheticId(Json j) {
    final key = [
      j['booking_date'],
      j['value_date'],
      (j['transaction_amount'] as Json?)?['amount'],
      (j['transaction_amount'] as Json?)?['currency'],
      j['credit_debit_indicator'],
      (j['creditor'] as Json?)?['name'],
      (j['debtor'] as Json?)?['name'],
      (j['remittance_information'] as List?)?.join('|'),
    ].join('§');
    return 'syn:${sha1.convert(utf8.encode(key))}';
  }

  static Money _amount(Json a, String fallbackCurrency) =>
      Money.fromDecimal(a['amount'].toString(), (a['currency'] as String?) ?? fallbackCurrency);

  static String? _firstNonEmpty(List<Object?> values) {
    for (final v in values) {
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  static String _tidy(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 120 ? '${t.substring(0, 117)}...' : t;
  }
}
