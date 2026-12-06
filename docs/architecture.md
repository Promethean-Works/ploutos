# Architecture

Ploutos is a single Flutter app (Material 3, Android and iOS) with no backend. All state is in an
encrypted on-device SQLite database accessed through [Drift](https://drift.simonbinder.eu).

## Layout

```text
lib/
  main.dart              opens the vault and database, ProviderScope, router
  core/
    database/            Drift tables, generated code, AppDatabase (encryption, seed, migrations)
    money/               Money: integer minor units + currency, parsing, formatting
    security/            KeyVault over flutter_secure_storage (keychain / keystore)
    theme/               dark slate and gold Material 3 theme
    widgets/             shared widgets, category icon map
    ids.dart             UUIDv7 ids, month keys
    providers.dart       Riverpod providers wiring repositories and streams
    router.dart          go_router with a five-tab StatefulShellRoute
  features/
    accounts/            accounts, balances, net worth, Home screen
    transactions/        ledger, manual entry, category picker, cash-flow statement
    categories/          category groups and categories
    rules/               deterministic categorisation rule engine
    budget/              envelope budget
    analytics/           earned vs spent per category
    assistant/           Ploutos AI
    settings/            settings and BYOK keys
```

`data/` holds repositories (all database access and business rules), `domain/` plain models and pure
logic, `presentation/` screens that read providers and never touch the database directly.

## Encryption and secrets

- `pubspec.yaml` selects the SQLite3MultipleCiphers build of `package:sqlite3` through
  `hooks: user_defines`.
- On first launch `KeyVault.databaseKey()` generates a 256-bit random key and stores it in the
  keychain. `AppDatabase.applyEncryptionKey` checks `PRAGMA cipher` (so a silent fallback to the system
  SQLite is caught), sets `PRAGMA key` and reads the schema to fail fast on a wrong key.
- Provider credentials and per-connection tokens live only in `KeyVault`.

## Data model

| Table | Purpose |
|---|---|
| `institutions` | a bank connection (Enable Banking session, Plaid Item) or the built-in `manual` one; consent expiry, sync cursor |
| `accounts` | checking, savings, credit card, cash, investment, loan; opening balance, bank-reported balance, credit limit |
| `category_groups`, `categories` | income and expense categories, seeded on create |
| `budget_allocations` | amount assigned per category per month (`YYYY-MM`) |
| `transactions` | signed minor-unit amount, booked/pending, category and its source (user/rule/ai), transfer pairing; unique `(account_id, external_id)` |
| `category_rules` | payee/description match + optional amount range → category, by priority |

Balance of an account = bank-reported balance if present, otherwise opening balance + booked
transactions. Liabilities are negative. The earned-vs-spent statement excludes pending transactions
and transfers between the user's own accounts; amounts in an income category count as earnings, in an
expense category as spending (so refunds reduce spending), uncategorised ones go by sign.

## Routing

| Path | Screen |
|---|---|
| `/home` | net worth and accounts |
| `/transactions` | ledger |
| `/budget` | envelope budget |
| `/analytics` | earned vs spent |
| `/ai` | Ploutos AI |
| `/settings`, `/settings/keys` | settings, BYOK keys (full screen) |
