# Connecting US, Canadian and UK banks (Plaid)

Ploutos uses [Plaid](https://plaid.com) for banks and card issuers in the United States, Canada and the
United Kingdom. You use **your own** Plaid account: Ploutos talks to Plaid directly with your keys and
there is no Ploutos server in between.

## 1. Get your Plaid keys

1. Create an account at the [Plaid dashboard](https://dashboard.plaid.com).
2. Under **Developers → Keys** copy your `client_id` and the secret for the environment you want:
   - **Sandbox** – test banks and fake data (user `user_good`, password `pass_good`).
   - **Production** – your real banks. Request Production access in the dashboard first.
3. Android only: under **Developers → API → Allowed Android package names** add
   `works.promethean.ploutos`. Banks that sign you in on their own site (OAuth) need it.

## 2. Add the keys to Ploutos

Settings → **Keys** → *Plaid*: client ID, secret and environment. They are stored in the iOS
Keychain / Android Keystore. The access token Plaid issues for each bank is kept there too, never in
the database.

## 3. Connect

Home → bank icon → **Connect bank** → **Connect with Plaid**. Plaid Link opens; pick your bank and sign
in. Ploutos imports your accounts, balances and up to two years of transactions (as much as the bank
provides).

## How syncing works

- Ploutos asks Plaid only for what changed since the last sync (`/transactions/sync`), when the app
  opens or returns to the foreground, at most every hour. Pull down on Home to refresh now.
- Plaid's own category for each transaction is used when none of your rules match; your rules and
  manual choices always win.
- Pending transactions are replaced by their posted version automatically.
- If your bank asks you to sign in again, the connection shows **Reconnect**; this opens Plaid Link in
  update mode and keeps your history.
- **Remove** deletes the Item at Plaid and its accounts and transactions from the phone.

## Troubleshooting

| Message | Fix |
|---|---|
| *Plaid rejected the credentials* | Check the client ID, secret and that the environment matches the secret. |
| *Add works.promethean.ploutos to the allowed Android package names* | Step 1.3. |
| *Your bank needs you to sign in again* | Tap **Reconnect**. |
