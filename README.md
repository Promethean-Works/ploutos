# Ploutos

Open-source, local-first personal finance for Android and iOS, by Promethean Works.

- **All your accounts in one place:** checking, savings, credit cards, cash, loans, in any currency.
- **Bank sync with your own keys:** Enable Banking for European banks (PSD2) and Plaid for the US,
  Canada and the UK. There is no Ploutos server; your bank credentials never touch anyone but your bank.
- **Earned vs spent:** see what you earn and spend per category each month, and the result.
- **Envelope budgeting:** give every euro a job.
- **Ploutos AI:** an assistant that organises your spending and suggests savings, on your own OpenAI,
  Anthropic, Gemini or local Ollama key.
- **Private by design:** encrypted database on your device, keys in the system keychain, no telemetry.

## Development

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos
flutter test
flutter run
```

Connect banks with your own keys: [Enable Banking](docs/enable-banking.md) (Europe) or [Plaid](docs/plaid.md) (US, Canada, UK).
See [docs/plan.md](docs/plan.md) for the roadmap and [docs/architecture.md](docs/architecture.md) for the code layout.

## Licence

[Apache License 2.0](LICENSE).
