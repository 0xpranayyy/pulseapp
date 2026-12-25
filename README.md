<picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/pixel/pulse.png"><img width="100%" src="docs/pixel/pulse.gif" alt="Pulse: a cat watches the city from a trading desk at night."></picture>

# Pulse

A native iPhone app for trading on Polymarket, where prices show how likely something is to happen. Built in SwiftUI, with a companion Apple Watch app for browsing.

[Website](https://www.pulseswipe.online) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [Developer guide](docs/DEVELOPMENT.md) · [Contributing](CONTRIBUTING.md)

![Five Pulse screens: Home, building a combo, a Bitcoin perps ticket, the latest trades in a market, and the portfolio](docs/app-screens.jpg)

## What it does

- **Live odds:** sports, crypto, politics and world events, priced from Polymarket's order book.
- **Live games:** the score, the plays and the odds moving together.
- **Trade:** buy, sell, set limit orders and cash out early. Every result prints a receipt.
- **Combos:** two or more picks with one payout, and clashing picks caught before you buy.
- **Perps:** long or short with a stop loss on from the start, and the forced-close price always in view.
- **Portfolio:** cash, predictions, combos and perps in one total, with deposits and withdrawals.
- **Daily call:** one free prediction a day, no money involved, and a record of how often you're right.

Sign in with Apple, Google or email, or link the Polymarket account you already use. The keys Pulse holds stay on the phone, sealed by the Secure Enclave. [SECURITY.md](SECURITY.md) says exactly what is stored and where.

## Run it

You need Xcode 26 or later. The app runs on iOS 26 and watchOS 26.

```bash
git clone https://github.com/0xpranayyy/pulseapp.git
```

```bash
open pulseapp/Pulse.xcodeproj
```

Choose the **Pulse** scheme and an iPhone simulator, then press **⌘R**. Browsing markets needs no setup. For signing in and trading, see [configuration](docs/CONFIGURATION.md).

## What's in here

| Folder | What it holds |
|---|---|
| `Pulse/` | The iPhone app: screens and view models |
| `PulseCore/` | Everything with a right answer: prices, orders, signing, money. No UI, fully tested |
| `PulseWatch/`, `PulseWidgets/` | The watch app, and Live Activities |
| `server/pulse-relay/` | A Cloudflare Worker that keeps server keys off the phone |
| `website/` | [pulseswipe.online](https://www.pulseswipe.online), built with Astro |
| `Supporting/` | Project generator, checks, screenshot runs and design tools |
| `docs/` | [Guides](docs/README.md) and design history |

## Test it

```bash
cd PulseCore && swift test
```

```bash
cd server/pulse-relay && npm ci && npm test
```

```bash
python3 Supporting/check_sources.py
```

The [developer guide](docs/DEVELOPMENT.md) covers the architecture, hot reload and the simulator runs.

## Risk

You can lose everything you put into a position. Prices are set by other traders, and nothing in Pulse is financial advice. Trading is available only where Polymarket allows it, and Pulse doesn't work around that.

Pulse is an independent app built on Polymarket's public APIs. It isn't affiliated with or endorsed by Polymarket.
