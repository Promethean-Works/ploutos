import '../../../core/money/money.dart';
import '../../accounts/domain/account_models.dart';

typedef Json = Map<String, dynamic>;

/// Provider-neutral account, as every bank adapter reports it.
class BankAccount {
  const BankAccount({
    required this.externalId,
    required this.providerRef,
    required this.name,
    required this.type,
    required this.currency,
    this.mask,
    this.balance,
    this.creditLimit,
  });

  /// Stable identity across consents (Enable Banking `identification_hash`).
  final String externalId;

  /// Handle for API calls in the current session (Enable Banking `uid`).
  final String providerRef;
  final String name;
  final AccountType type;
  final String currency;
  final String? mask;
  final Money? balance;
  final Money? creditLimit;
}

enum BankTransactionStatus { booked, pending }

/// Provider-neutral transaction; [amount] is negative for outflows.
class BankTransaction {
  const BankTransaction({
    required this.externalId,
    required this.bookedOn,
    required this.amount,
    required this.payee,
    required this.description,
    required this.status,
    this.categoryHint,
  });

  /// Ploutos category id suggested by the provider's own categorisation;
  /// used only when no user rule matches.
  final String? categoryHint;

  /// Stable per account for booked transactions; null when the bank gives
  /// no reference (typical for pending ones).
  final String? externalId;
  final DateTime bookedOn;
  final Money amount;
  final String payee;
  final String description;
  final BankTransactionStatus status;
}

/// A bank the user can connect to.
class Bank {
  const Bank({required this.name, required this.country, this.logoUrl, required this.maxConsentDays, this.bic});

  final String name;
  final String country;
  final String? logoUrl;
  final int maxConsentDays;
  final String? bic;
}

/// Outcome of syncing one connection.
class SyncResult {
  const SyncResult({required this.accounts, required this.inserted, required this.updated});
  final int accounts;
  final int inserted;
  final int updated;
}

/// A provider error with a message fit for the user.
class BankSyncException implements Exception {
  const BankSyncException(this.message, {this.code, this.needsReconnect = false});
  final String message;
  final String? code;

  /// The consent ended or was revoked: the user must authorise again.
  final bool needsReconnect;

  @override
  String toString() => 'BankSyncException($code): $message';
}
