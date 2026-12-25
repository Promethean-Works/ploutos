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
    banking/             bank sync: provider-neutral models, BankSyncStore, BankingService
                         (routes sync/remove per provider); enable_banking/ (RS256 JWT signer,
                         client, mapper, connector); plaid/ (client, mapper, connector, Link
                         launcher); provider chooser, bank list and connections screens
    transactions/        ledger, manual entry, category picker, cash-flow statement
    import/              CSV import: parser, column guesser, converter, import service and screen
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
| `institutions` | a bank connection (Enable Banking session, Plaid Item) or the built-in `manual` one; country, logo, consent expiry, last sync and last error, sync cursor |
| `accounts` | checking, savings, credit card, cash, investment, loan; opening balance, bank-reported balance, credit limit; `external_id` (stable provider identity, e.g. Enable Banking `identification_hash`) and `provider_ref` (per-session `uid`) |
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
| `/import` | CSV import into a manual account |
| `/connections` | bank connections |
| `/connect`, `/connect/enable-banking` | choose Plaid or Enable Banking, European bank list |
| `/settings`, `/settings/keys` | settings, BYOK keys (full screen) |

## Bank sync

Each provider adapter maps its payloads to `BankAccount` / `BankTransaction` (signed minor-unit
amounts, booked or pending) and hands them to `BankSyncStore`, which is idempotent:

- accounts are matched by `(institution, external_id)`; user edits (name, order) are kept;
- booked transactions are upserted by `(account, external_id)`, keeping the user's category and notes;
  booked rows without a bank reference get a deterministic `syn:` hash id;
- pending transactions are replaced on every sync (banks re-issue them when they book);
- new transactions are categorised by the rule engine first, then by the provider's own category
  (`category_source = 'bank'`, only if that category still exists);
- `applyIncremental` handles Plaid's change sets (added / modified / removed, stable ids for pending
  and posted transactions).

`BankingService.syncDue` runs on app start and resume: Enable Banking at most every 6 hours (PSD2
refresh quotas), Plaid at most hourly.

Plaid flow: `PlaidConnector.connect` creates a Link token with the user's keys (adding the Android
package name on Android), opens Link through `PlaidLinkLauncher` (`plaid_flutter`; faked in tests),
exchanges the public token, stores the access token in the vault and syncs with the stored
`/transactions/sync` cursor, restarting the page loop if Plaid reports a mutation. Reconnect uses Link
update mode. See [plaid.md](plaid.md).

Enable Banking flow: `startConnect` signs a JWT with the user's key, calls `POST /auth` and stores
the pending `state` in the vault (it survives the app being killed while the user is in the bank
app). The bank redirects to `site/callback/` (Cloudflare Pages), which opens
`ploutos://callback/enable-banking?code&state`. `app_links` delivers the link (Flutter's own deep
linking is disabled), and `completeConnect` checks `state`, creates the session, stores accounts and
runs the first sync.
See [enable-banking.md](enable-banking.md) for the user setup.

## CSV import

`CsvParser` decodes the file (UTF-8, BOM stripped, Latin-1 fallback for Windows exports), detects the
delimiter (`,` `;` tab `|`) and parses RFC 4180 quoting. `CsvMappingGuesser` proposes a mapping from
header names (English, Portuguese, Spanish, German, French) and column contents: date column and format
(the format that parses the most rows; DD/MM wins a tie with MM/DD), one signed amount column or a
debit/credit pair, payee and description. The user can change every choice and sees a live preview.

`CsvConverter` turns rows into `BankTransaction`s with exact `Money` (credit − debit, optional sign
flip for card statements where spending is positive), reports unreadable rows by line and skips zero
amounts. Each transaction gets a content-hash id `csv:<sha1(date|amount|payee|description)>#n`
(n counts identical rows in the file), so importing the same or an overlapping file again adds only
new rows. `CsvImportService` imports only into manual accounts in the file's currency, inserts only
ids not already in the account (user edits on earlier imports are untouched) and runs new rows
through the rule engine via `BankSyncStore.applyIncremental`. Files never leave the device.
