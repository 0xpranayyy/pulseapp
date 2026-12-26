# Developer guide

How Pulse is put together, how to work on it, and how it gets checked. New here? Start with the [README](../README.md).

## Architecture

```
Pulse/                    the iPhone app: views and view models only
  App/                    entry point, AppEnvironment (builds every service),
                          stores, crash reports, haptics, screenshot routes
  DesignSystem/           type scale, components, charts, results
  Features/               one folder per screen: Home, Explore, MarketDetail,
                          Trade, Combos, Perps, Portfolio, Activity, Live,
                          Goals, Onboarding, Auth, Account, Profile, Watchlist
PulseWidgets/             Live Activity and Dynamic Island
PulseWatch/               watch app: browse markets and books, no trading

PulseCore/                platform-independent and tested
  Models/                 markets, games, combos, perps and what screens show
  Networking/             HTTP client, errors, retry, cache
  Services/               Polymarket's APIs, combos, perps, the relay
  Realtime/               live price sockets
  Auth/                   Keccak-256, EIP-712, signing, Keychain, sealed keys
  Trading/                quotes, fees, validation, orders, session keys
  Activity/ Design/ Util/ Live Activity data, brand colours, formatting

server/pulse-relay/       Cloudflare Worker: wallet setup, live plays,
                          account deletion, crash reports, outage checks
website/                  Astro site, deployed by Vercel from the main branch

Supporting/
  generate_project.py     regenerates Pulse.xcodeproj
  check_sources.py        static checks for the app's sources
  screenshots/            simulator runs: screenshots, crash hunt, freezes
  render/ trailer/ sound/ design boards, the app icon, the films, the sounds
```

`Pulse/` is a **synchronized file group** (Xcode 16), so files added to that
folder join the target automatically with no pbxproj edit. The one consequence
worth knowing: anything in there is also a candidate bundle resource, so
`Info.plist` lives in `Supporting/` instead. Inside `Pulse/` it would be both
copied as a resource and processed via `INFOPLIST_FILE`, and Xcode fails the
build with *"Multiple commands produce …/Pulse.app/Info.plist"*.

The split is deliberate: everything with a correct answer — decoding, money
arithmetic, signing, validation — lives in `PulseCore`, which has no UI
dependency and runs its tests anywhere. Views hold no business logic and
reach for no singletons; `AppEnvironment` constructs every service and
injects it down the tree.

Dependencies, resolved by Swift Package Manager on the first build: [swift-secp256k1](https://github.com/21-DOT-DEV/swift-secp256k1) and [swift-crypto](https://github.com/apple/swift-crypto) for signing, and [privy-ios](https://github.com/privy-io/privy-ios) for sign-in and the embedded wallet.

## Tests

| What | Command |
|---|---|
| The core | `cd PulseCore && swift test` |
| Against Polymarket's live APIs (read-only) | `cd PulseCore && PULSE_LIVE_TESTS=1 swift test --filter LiveSmokeTests` |
| The relay | `cd server/pulse-relay && npm ci && npx tsc --noEmit && npm test` |
| The website | `cd website && npm ci && npm run build` |
| The app's sources, without a Mac | `python3 Supporting/check_sources.py` |

The core builds on Linux as well as macOS. `.github/workflows/tests.yml` runs all but the live tests on every push.

## Simulator runs

The app itself is compiled on [Codemagic](RELEASING.md). The `ios-screenshots` workflow opens every screen in a simulator and keeps the pictures. Set `ONLY` to run one part:

| `ONLY` | What it does |
|---|---|
| `audit` | Every screen scrolled top to bottom, then idle frames compared to catch jitter |
| `hunt` | Browses and trades at random, looking for crashes, freezes and memory growth |
| `scenes` | Records the live games |
| `gallery` | Photographs the screens in [the gallery](SCREENS.md), see [keeping the pictures current](RELEASING.md#keeping-the-pictures-current) |

`Supporting/screenshots/capture.sh` lists the rest. Debug builds can also be started with `-PulseData stress` (very long names, broken pictures, absurd numbers) or `-PulseData offline`.

## The App Store version

The App Store version has no perps; every other build does. It's one source
tree and one switch:

- `PULSE_APP_STORE=1` leaves the `PERPS` condition undefined in
  `PulseCore/Package.swift`, and the workflow empties `PULSE_FEATURES` from
  `Config.xcconfig`, which does the same for the app.
- Anything about perps sits inside `#if PERPS`, copy included.
  `Supporting/check_sources.py` fails if something is outside it.
- `Supporting/check_perps.sh` opens the built app and fails if perps are in the
  App Store version, or missing from any other.

To upload it, start **Pulse → App Store version (no perps)** on Codemagic. To
look at it first, run **Pulse · screenshots** with `PULSE_APP_STORE=1` and
`ONLY=store`. Core tests: `PULSE_APP_STORE=1 swift test`.

Someone with money in Perps can't see it in the App Store version, so close
positions and move the money back before changing to it.

## Hot reload in the Simulator

Save a `.swift` file and the running app shows the change in about a second,
on the same screen, still signed in. No rebuild.

**One-time setup**

1. Download **InjectionNext** from
   [its releases page](https://github.com/johnno1962/InjectionNext/releases)
   and move it to `/Applications`.
2. Quit Xcode, open InjectionNext, and choose **Launch Xcode** from its
   menu-bar icon. Open `Pulse.xcodeproj` in that Xcode.
3. Run the **Pulse** scheme (Debug) on an iPhone Simulator. The menu-bar icon
   turns orange when the app has connected.

After that, just save. Green means it's compiling. Yellow means the file
didn't compile: the app keeps the last good code, and the error shows in
Xcode's console.

**What reloads, and what needs a rebuild**

| Change | Result |
|---|---|
| Layout, spacing, colours, fonts, text, show/hide logic in a screen's `body` | Shows at once |
| Logic in methods and computed properties (formatting, sorting, tap handlers) | Next time it runs |
| `init`, `.task`, `.onAppear` and other setup code | Leave the screen and come back |
| A new stored property or `@State`, enum cases, function signatures, generic types | Rebuild |
| Anything in `PulseCore`, assets, `Info.plist`, `Config.xcconfig`, `Package.swift` | Rebuild |

Rule of thumb: if you changed what code *does* and it runs again, it reloads.
If you changed what something *is*, rebuild. "Reloaded" doesn't mean safe:
after adding a stored property the app may show stale state or crash, so
rebuild.

Screens redraw themselves after a reload because each one has
`@HotReloadObserver private var hotReload`. A small component redraws when its
screen does. If one doesn't update, go back and reopen the screen, or add
that line to the component.

**What ships:** nothing. The injection code is loaded at run time from the
Mac app, only in Debug Simulator builds (`Pulse/App/HotReload.swift`). The
extra linker flag (`-interposable`) is set for Debug Simulator builds only.
Release and device builds are unchanged. `Supporting/check_sources.py` fails
if injection code appears anywhere else.

## Trading accounts

Everyone signs in with email, Apple or Google through Privy, then trades from a new Pulse wallet
or links the Polymarket account they already use, by its private key or, for wallet-app
accounts, by the app's recovery phrase. Either way only that one account's key is kept, sealed
by the Secure Enclave behind Face ID; the phrase is never stored. There is no wallet-app
connection.

- **Owner key.** Privy creates and holds the wallet's key and signs on request, without a
  prompt. Pulse never sees it.
- **Deposit Wallet.** On first sign-in Pulse sets up the user's Polymarket Deposit Wallet for
  free through Polymarket's relayer: it deploys the wallet and approves it for trading. The
  relayer needs Builder API credentials, which live only in `server/pulse-relay` (a Cloudflare
  Worker; see its README). The relay accepts only signed-in Pulse users.
- **Session key.** The owner then authorizes a trade-only session key, which signs every order
  on the phone. It can't withdraw, is sealed by the Secure Enclave, and is renewed by the owner
  before it expires. If it can't be set up, the owner signs orders instead and the next launch
  tries again. Signing out revokes it on-chain.
- **Linked Polymarket account.** Existing traders export their key on polymarket.com and paste
  it once, during onboarding or from Account. Pulse looks up the account (Deposit, Proxy or Safe
  wallet), shows it for confirmation, seals the key with the Secure Enclave behind Face ID, and
  then shows that account's real balance, positions, open orders and history. Deposit Wallet
  accounts get a session key, so orders sign instantly; older Proxy and Safe accounts ask for
  Face ID on each order and withdraw on polymarket.com. Unlinking or signing out deletes the key.
- **Security.** See `SECURITY.md`: where each key lives, the relay's rules (sign-in first, a
  32 KB body cap, an allowlist of contract calls, rate limits) and the December 2026 review.
- **Funding.** Users send pUSD on Polygon to the address in the Deposit sheet (QR code and text).

Every prediction order carries Pulse's builder code
(`0xbf6c…9377`), signed into the order's `builder` field. The code is
compiled into `PulseCore` as well as set in `Config.xcconfig`, so a build
with a missing or mistyped setting still attributes every trade, and
`TradingService` refuses to sign an order without a valid code.

**Keys:** see [SECURITY.md](../SECURITY.md) for exactly what is stored, where, how it is locked
(Secure Enclave sealing, Face ID), and what never leaves the phone.

Configuration, all in `Config.xcconfig`, all public values: `PRIVY_APP_ID`, `PRIVY_CLIENT_ID`
and `PULSE_RELAY_URL` (the deployed worker, `https://pulse-relay.pulse-markets.workers.dev`). Apple and Google sign-in must also be switched on in
the Privy dashboard (Login methods → Socials; Apple's Client ID is the bundle ID).

## Safety properties worth knowing

* **Nothing is simulated.** Every order goes to the real CLOB. The success
  screen appears only when the exchange acknowledges the order; the CLOB
  signals business failures inside a 200 response, and that case is checked.
* **What you confirm is what is signed.** The confirmation screen renders the
  same `PreparedOrder` that submission sends. Nothing is recomputed between.
* **Unknown is not zero.** A missing balance renders as `—`, never `$0.00`.
* **Stale prices say so.** When the socket drops, the header shows *Delayed*
  instead of presenting frozen numbers as live.
* **Open markets never show certainty.** A 99.85% market renders as `>99%`,
  because `100%` is a resolution value.
* **Keys stay where they are.** For a new Pulse wallet, Privy holds the owner
  key and signs on request. The keys Pulse holds itself (a trade-only session
  key, and a linked account's key) are sealed by the Secure Enclave on this
  phone and left out of backups. Details in [SECURITY.md](../SECURITY.md).
* **Withdrawals always ask for Face ID** (or the passcode), whatever the
  trade setting, and are signed by the owner key. A session key can't move
  funds out.
