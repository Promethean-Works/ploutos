import 'package:drift/drift.dart';

// Conventions: ids are UUIDv7 text; money is integer minor units (`...Minor`)
// with an ISO 4217 `currency`; negative transaction amounts are outflows.

/// A source of accounts: a bank connection (Enable Banking session, Plaid
/// Item) or the built-in "manual" institution.
class Institutions extends Table {
  TextColumn get id => text()();

  /// 'manual' | 'enable_banking' | 'plaid'
  TextColumn get provider => text()();
  TextColumn get name => text()();

  /// Enable Banking session id or Plaid item id. Access tokens live in the
  /// key vault, never in this database.
  TextColumn get externalRef => text().nullable()();

  /// End of the PSD2 consent window, when the bank must be re-authorised.
  DateTimeColumn get consentExpiresAt => dateTime().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();

  /// Plaid /transactions/sync cursor.
  TextColumn get syncCursor => text().nullable()();

  /// ISO country of the bank (Enable Banking identifies a bank by name + country).
  TextColumn get country => text().nullable()();
  TextColumn get logoUrl => text().nullable()();

  /// Last sync error shown to the user; null when the last sync succeeded.
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get institutionId => text().references(Institutions, #id, onDelete: KeyAction.cascade)();

  /// Stable provider identity of the account (Enable Banking
  /// `identification_hash`, Plaid `account_id`); survives re-consent.
  TextColumn get externalId => text().nullable()();

  /// Per-session handle used to call the provider (Enable Banking `uid`).
  TextColumn get providerRef => text().nullable()();
  TextColumn get name => text()();

  /// 'checking' | 'savings' | 'credit_card' | 'cash' | 'investment' | 'loan'
  TextColumn get type => text()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// Balance before the first recorded transaction (manual accounts).
  IntColumn get openingBalanceMinor => integer().withDefault(const Constant(0))();

  /// Balance as last reported by the bank; when set it wins over the
  /// computed balance.
  IntColumn get reportedBalanceMinor => integer().nullable()();
  IntColumn get creditLimitMinor => integer().nullable()();

  /// Last four digits of the card or account number, for display only.
  TextColumn get mask => text().nullable()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {institutionId, externalId},
  ];
}

class CategoryGroups extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().references(CategoryGroups, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// 'expense' | 'income'
  TextColumn get kind => text()();

  /// Key into `categoryIcons` (lib/core/widgets/category_icon.dart).
  TextColumn get iconKey => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Money assigned to an expense category for one month (envelope budgeting).
class BudgetAllocations extends Table {
  TextColumn get categoryId => text().references(Categories, #id, onDelete: KeyAction.cascade)();

  /// 'YYYY-MM'
  TextColumn get month => text().withLength(min: 7, max: 7)();
  IntColumn get assignedMinor => integer()();

  @override
  Set<Column> get primaryKey => {categoryId, month};
}

class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// Provider transaction id; unique per account so re-syncs never duplicate.
  TextColumn get externalId => text().nullable()();
  DateTimeColumn get bookedOn => dateTime()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  TextColumn get payee => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get categoryId => text().nullable().references(Categories, #id, onDelete: KeyAction.setNull)();

  /// 'booked' | 'pending'
  TextColumn get status => text().withDefault(const Constant('booked'))();

  /// 'none' | 'user' | 'rule' | 'bank' | 'ai'
  TextColumn get categorySource => text().withDefault(const Constant('none'))();

  /// Id of the matching transaction on the other side of a transfer between
  /// the user's own accounts. Transfers are excluded from income/spending.
  TextColumn get transferPairId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {accountId, externalId},
  ];
}

/// Deterministic categorisation rules, applied before any AI suggestion.
class CategoryRules extends Table {
  TextColumn get id => text()();
  IntColumn get priority => integer().withDefault(const Constant(100))();

  /// 'payee' | 'description'
  TextColumn get field => text()();

  /// 'contains' | 'equals' | 'starts_with'
  TextColumn get operator => text()();
  TextColumn get pattern => text()();

  /// Optional amount bounds (absolute value, minor units).
  IntColumn get minAmountMinor => integer().nullable()();
  IntColumn get maxAmountMinor => integer().nullable()();
  TextColumn get categoryId => text().references(Categories, #id, onDelete: KeyAction.cascade)();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}
