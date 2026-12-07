# Connecting European banks (Enable Banking)

Ploutos reads accounts, balances and transactions from European banks through
[Enable Banking](https://enablebanking.com) (PSD2 open banking, 2,500+ banks). You use **your own**
Enable Banking application, so there is no Ploutos server between you and your bank.

## 1. Create your Enable Banking application

1. Sign up at the [Enable Banking control panel](https://enablebanking.com/cp/).
2. Create an application in the **Production** environment (or **Sandbox** to try mock banks first).
3. Let the browser generate the key pair. The private key downloads as a `.pem` file; keep it safe.
4. Under **Redirect URLs** add:

   ```text
   https://promethean-works.github.io/ploutos/callback/
   ```

   This static page only hands the bank's answer back to the Ploutos app on your phone
   ([source](../site/callback/index.html)). You can host that page anywhere else and use your own URL.
5. Production apps start inactive. Choose **Activate by linking accounts** and log in to your bank(s).
   The application is then active in *restricted mode*: it can read only the accounts you linked here,
   which is exactly what personal use needs.

## 2. Add the keys to Ploutos

Settings → **Keys** → *Enable Banking*:

- **Application ID** – shown in the control panel.
- **Private key (PEM)** – paste the whole file, including the `BEGIN`/`END` lines.
- **Redirect URL** – leave empty to use the default above, or enter your own.

Keys are stored in the iOS Keychain / Android Keystore and never leave the phone except to sign
requests to Enable Banking.

## 3. Connect a bank

Home → bank icon (or Settings → Bank connections) → **Connect bank** → choose country and bank. Your
browser opens the bank's login; approve access and you return to Ploutos, which imports your
accounts, balances and recent transactions.

## How syncing works

- Ploutos refreshes connections when the app opens or returns to the foreground, at most every
  6 hours. Pull down on Home to refresh now.
- Banks allow only a few automatic refreshes per day; if you hit the limit Ploutos says so and you can
  try again later.
- Access lasts up to 180 days (the bank decides). Ploutos warns you a week before it ends; tap
  **Reconnect** to renew. Your accounts and history are kept.
- **Remove** revokes bank access and deletes that bank's accounts and transactions from the phone.

## Troubleshooting

| Message | Fix |
|---|---|
| *Enable Banking rejected the credentials* | Check the application ID and that the full PEM was pasted. |
| *The redirect URL is not registered* | Add the redirect URL (step 1.4) to your application. |
| *No accounts were shared* | In restricted mode, link the account in the control panel first (step 1.5). |
| *Bank access has ended* | Tap **Reconnect** on the connection. |
