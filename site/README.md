# Ploutos website

Static site (plain HTML and CSS, no build step, no dependencies). Open `index.html`, or serve the folder:

```bash
cd site && python3 -m http.server 8425
```

Styled like the shared Promethean Forge sites (Libre Baskerville headings, Greek meander dividers), in Ploutos dark gold.

| File | Purpose |
| --- | --- |
| `index.html` | Landing page: about, features, banks, build, support |
| `docs.html` | Detailed documentation: build, Enable Banking and Plaid setup, features, privacy, roadmap |
| `style.css` | Shared styles |
| `copy.js` | Adds copy buttons to install commands (`.cmd`) |
| `star.js` | Fills GitHub star counts |
| `assets/` | Font and app icon |
| `callback/` | OAuth callback page for Enable Banking and Plaid |

Preview it with `python3 -m http.server 8425` in this folder, then open <http://localhost:8425>.

## Build

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos
flutter test
flutter run
```

Connect banks with your own keys: [Enable Banking](docs/enable-banking.md) (Europe) or [Plaid](docs/plaid.md) (US, Canada, UK). See [docs/plan.md](docs/plan.md) for the roadmap and [docs/architecture.md](docs/architecture.md) for the code layout.

## Licence

[Apache License 2.0](LICENSE).
