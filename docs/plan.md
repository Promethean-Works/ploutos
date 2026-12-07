# Ploutos implementation plan

Ploutos (Πλοῦτος, the Greek god of wealth) is an open-source, local-first personal finance app for
Android and iOS by Promethean Works. It tracks many bank, card and cash accounts, syncs banks with the
user's own Enable Banking or Plaid keys, budgets with envelopes, and has an AI assistant that runs on
the user's own LLM key. Licence: Apache-2.0.

## Principles

- **Local-first.** The ledger lives in an encrypted SQLite database on the device. There is no
  Ploutos server and no account.
- **Bring your own key.** Enable Banking, Plaid and LLM credentials are entered by the user and kept in
  the iOS Keychain / Android Keystore.
- **Exact money.** Integer minor units plus an ISO 4217 currency everywhere; never `double`.
- **Rules before AI.** Deterministic categorisation rules always run first; the AI only suggests, and
  every change it proposes needs the user's approval.

## Navigation

Bottom tabs: **Home** (net worth, accounts) · **Transactions** · **Budget** · **Analytics** · **Ploutos AI**.
Settings (keys, backup, rules, about) opens from the Home app bar.

## Screens

| # | Screen | Milestone |
|---|---|---|
| 1 | Home: net worth, accounts grouped by type, card utilisation bars | M0 ✅ |
| 2 | Transactions: grouped by day, search, uncategorised highlight, category picker | M0 ✅ |
| 3 | Keys (BYOK): Enable Banking, Plaid, AI provider | M0 ✅ |
| 4 | Analytics: earned vs spent per category and the net result, by month | M0 ✅ |
| 5 | Connect bank: choose Plaid or Enable Banking, bank search, consent, reconnect | M1 ✅ |
| 6 | Bank connections: sync status, last sync, consent expiry, sync / reconnect / remove | M1 ✅ |
| 7 | Rules: IF payee/description/amount THEN category | M1 |
| 8 | Envelope budget: Ready to Assign, assigned / remaining per category, overspent warning | M2 |
| 9 | Analytics extended: 6-month income vs expense, category donut, net-worth trend, safe-to-spend | M2 |
| 10 | Recurring & subscriptions: detected bills, monthly cost, upcoming charges calendar | M3 |
| 11 | Ploutos AI: chat, insight cards, suggested rules and budget changes to approve | M3 |
| 12 | Goals & debt payoff: savings goals, avalanche / snowball planner | M4 |

## Milestones

### M0 – Foundation ✅

- Flutter app (Android + iOS), Riverpod 3, go_router, Material 3 dark slate and gold theme.
- Drift database on SQLite3MultipleCiphers, key generated on first launch and stored in the keychain;
  the app refuses to open if the encrypted build is missing.
- Schema: institutions, accounts, category groups, categories, monthly budget allocations,
  transactions (unique per account + provider id, pending/booked, transfer pairing), categorisation rules.
- Manual accounts and transactions, rule engine, earned-vs-spent statement.
- Tests: money parsing and arithmetic, encryption at rest, balances, de-duplication, rules, statement,
  widget smoke tests.

### M1 – Bank sync (Enable Banking ✅, Plaid ✅, CSV import ✅; rules screen next)

- **Enable Banking** (EU/EEA PSD2): RS256 JWT signed on device with the user's private key; list banks
  (`/aspsps`), start authorisation (`/auth`) with the `ploutos://callback` deep link, create session
  (`/sessions`), fetch balances and transactions with `continuation_key` paging. Map
  `credit_debit_indicator` to signed amounts. Store the session's `valid_until` and prompt to re-consent
  before it lapses.
- **Plaid** (US/CA/UK): `plaid_flutter` Link with a link token created from the user's keys, public
  token exchange, `/transactions/sync` cursor per Item handling added / modified / removed. Plaid amounts
  are positive for outflows; normalise to Ploutos' sign.
- One `BankSyncAdapter` interface; sync runs on app open and on pull-to-refresh; idempotent upserts by
  `(account, externalId)`; pending transactions replaced by their booked versions.
- CSV import with column mapping and duplicate detection. ✅
- Rules screen; rules apply to synced transactions.

### M2 – Budgeting and analytics

- Envelope budget: assign per category per month, carry-over of remaining and overspent amounts,
  Ready to Assign = income received − assigned.
- Transfer matching between the user's own accounts (equal and opposite amounts within a few days),
  confirmed by the user, so card payments are not counted twice.
- Analytics: 6-month income vs expense, category donut, net-worth history from balance snapshots,
  safe-to-spend (balance − upcoming bills − remaining envelopes) ÷ days left.
- Multi-currency: ECB reference rates (cached) to show net worth in the base currency.

### M3 – Ploutos AI and recurring payments

- Provider adapters: OpenAI-compatible (OpenAI, Ollama, custom endpoint), Anthropic Messages API,
  Google Gemini, each with native tool calling.
- Read-only tools over the local database: spending by category, cash flow, recurring payments,
  budget status, search transactions. Write actions (`propose_rule`, `propose_budget_change`) produce
  suggestions the user approves.
- Redaction before anything leaves the device: IBANs, card and account numbers, institution
  identifiers. Ollama keeps everything on the local network.
- Insight cards generated when the app opens (overspending, duplicate subscriptions, price increases
  on recurring charges, idle cash), cached until the data changes.
- Recurring detection: cluster by normalised payee, regular interval (weekly / monthly / yearly) and
  stable amount; upcoming charges calendar; price-change alerts.

### M4 – Goals, backup and release

- Savings goals linked to accounts or envelopes; debt payoff planner (avalanche / snowball) with
  payoff date.
- Encrypted backup and restore to a file (share sheet / Files), plus CSV and OFX export.
- App lock with biometrics.
- iOS Universal Link for Plaid OAuth banks: Associated Domains entitlement (Apple Team ID) and an
  `apple-app-site-association` file on the Promethean Works domain; set
  `PlaidConnector.iosRedirectUri` and document the URI users register in their Plaid dashboard.
- Release: Google Play, F-Droid (reproducible build), App Store / TestFlight; website on the
  Promethean Works site.
