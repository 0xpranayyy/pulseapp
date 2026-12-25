# Contributing

How changes get into Pulse, and how to keep the history easy to read.

## Branches

`main` is what's released. `develop` is where the next build comes together. For anything else, start from `develop` and name the branch after what it changes, in lowercase words joined by hyphens, with one of these in front:

| Prefix | For | Example |
|---|---|---|
| `feature/` | Something new | `feature/daily-paper` |
| `fix/` | A bug | `fix/market-page-crash` |
| `design/` | How it looks or moves | `design/receipt-print` |
| `website/` | The website only | `website/privacy-page` |
| `docs/` | Guides and comments | `docs/readme` |
| `chore/` | Tools, builds and tidying | `chore/remove-unused-views` |

One branch, one change. Delete it once it's merged: the pull request keeps the history.

## Commits

Say what changed and why in one plain sentence, the way you'd tell a teammate:

- Good: `Keep the sell button when a position is under a dollar`
- Not: `fixes`, `wip`, `update TradeSheetView.swift`

Add a body when the reason isn't obvious from the change.

## Before you open a pull request

1. `cd PulseCore && swift test`
2. `python3 Supporting/check_sources.py && python3 Supporting/check_docs.py`
3. If you touched the relay: `cd server/pulse-relay && npx tsc --noEmit && npm test`
4. If you touched the website: `cd website && npm run build`
5. If you touched a screen: look at it in light and dark, at the largest text size, and with long names. Then [update its picture](docs/RELEASING.md#keeping-the-pictures-current).
6. Add a line to **Next build** in [CHANGELOG.md](CHANGELOG.md), written for someone who uses the app.

## Review

Read the whole diff before merging, your own included. Look hardest at:

- **Money and orders:** the person must agree to exactly what is signed. An unknown amount shows as "—", never as zero.
- **Keys:** nothing secret in the app, the repo, a log or an error message.
- **Numbers from a server:** they can be missing, huge or not numbers at all. Use `.whole` instead of `Int(...)`, which stops the app.
- **Async closures:** return one value or a named type from `concurrentMap`, never a tuple. Swift 6.4.2 miscompiles the tuple and the app crashes.
- **Motion:** nothing on screen moves unless it means something, and Reduce Motion is respected.

## Secrets

Never commit API keys, certificates or tokens. App settings that are safe to publish live in `Config.xcconfig`. Server secrets live in Cloudflare, and signing keys in Codemagic. Report a security problem privately, as [SECURITY.md](SECURITY.md) describes.
