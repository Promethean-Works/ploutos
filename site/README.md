# Ploutos website

Static site (plain HTML and CSS, no build step, no dependencies). Open `index.html`, or serve the folder:

```bash
cd site && python3 -m http.server 8425
```

Styled like the shared Promethean Works sites (Libre Baskerville headings, Greek meander dividers), in Ploutos dark gold.

| File | Purpose |
| --- | --- |
| `index.html` | Landing page: about, features, banks, build, support |
| `style.css` | Shared styles |
| `copy.js` | Adds copy buttons to install commands (`.cmd`) |
| `star.js` | Fills GitHub star counts |
| `assets/` | Font |
| `callback/` | OAuth callback page for Enable Banking and Plaid (kept as-is) |

Preview it with `python3 -m http.server 8425` in this folder, then open <http://localhost:8425>.

The site is published to GitHub Pages by `.github/workflows/pages.yml` when `site/**` changes on `main`.
