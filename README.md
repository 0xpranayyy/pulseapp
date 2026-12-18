# Pulse

A native SwiftUI client for Polymarket's prediction markets.

Pulse is an independent client built on Polymarket's public APIs. It is not
affiliated with or endorsed by Polymarket.

---

## Build caveat — read this first

**The app target has never been compiled.** It was written in a Linux
container with no macOS, Xcode or iOS SDK, so `Pulse/` has had no compiler
run over it. Expect to fix some errors on first build.

What *has* been verified, by a Swift 6.2 toolchain on Linux (last run
2026-12-18):

* `PulseCore` — all 30 source files — **compiles clean**, with no warnings,
  under Swift 6 strict concurrency.
* **All 201 offline tests pass**, including decoding of unmodified production
  JSON and cryptographic vectors from outside this codebase. Eight more live
  tests call the real APIs and skip unless `PULSE_LIVE_TESTS=1` is set.
* **All 8 live tests pass** against production, including price history
  for every chart range and Pulse's builder code being enabled. (Polymarket retired the CLOB's `/prices-history`;
  the chart now reads the Data API's `/v2/prices-history`.)
* The relay worker's 11 tests pass.
* `Supporting/check_sources.py` runs static checks over the app targets'
  sources, since they can't be compiled here. It reports no issues, and
  every app, widget and watch source file parses with `swiftc -parse`.
* The Liquid Glass redesign uses iOS 26 SDK APIs (`glassEffect`,
  `GlassEffectContainer`, `safeAreaBar`, `Tab(role: .search)` and others)
  that no compiler has checked yet. That is where first-build errors are
  most likely.

Verifying the core this way caught two real bugs that would otherwise have
shipped: `Data` slices keep their parent's indices, so hashing anything from
`dropFirst()` trapped; and the currency formatter rendered `US$` instead of
`$` on a non-US locale.

---

## Requirements

* Xcode 26 or later (the iOS 26 SDK, for Liquid Glass)
* iOS 26.0+ deployment target (watchOS 26.0+ for the watch app)
* Swift 6

`PulseCore` itself still declares iOS 17, so it builds and tests anywhere.

## Running it

```bash
open Pulse.xcodeproj
```

Select the **Pulse** scheme and an iPhone simulator, then run. Swift Package
Manager resolves four dependencies on first build. `PulseCore` uses two:

* [`swift-secp256k1`](https://github.com/21-DOT-DEV/swift-secp256k1) — the
  audited libsecp256k1 wrapper, for order signing
* [`swift-crypto`](https://github.com/apple/swift-crypto) — HMAC-SHA256 for
  CLOB request signing

The app target adds two more:

* [`privy-ios`](https://github.com/privy-io/privy-ios) (2.19 or later, below 3) — sign-in with
  email, Google or Apple, and the embedded wallet that holds a Pulse wallet's key
* [`reown-swift`](https://github.com/reown-com/reown-swift) (exactly 2.4.0) — WalletConnect, for
  trading an existing Polymarket account from its wallet app

No configuration is needed to browse markets. To place orders, see
[docs/CONFIGURATION.md](docs/CONFIGURATION.md).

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

## Running the core tests

On macOS, via Xcode, or from the command line on any platform with a Swift
toolchain:

```bash
cd PulseCore && swift test
```

The live tests make read-only calls to Polymarket's production APIs (no
credentials, no orders) and only run when asked:

```bash
cd PulseCore && PULSE_LIVE_TESTS=1 swift test --filter LiveSmokeTests
```

The relay worker has its own tests (Node 18+):

```bash
cd server/pulse-relay && npm install && npm test
```

Static checks for the app targets, which can't be compiled off a Mac:

```bash
python3 Supporting/check_sources.py
```

## Making a distributable build

```bash
xcodebuild -project Pulse.xcodeproj -scheme Pulse -configuration Release -destination 'generic/platform=iOS' -archivePath build/Pulse.xcarchive archive
```

```bash
xcodebuild -exportArchive -archivePath build/Pulse.xcarchive -exportPath build/export -exportOptionsPlist ExportOptions.plist
```

You will need your own signing team (`DEVELOPMENT_TEAM` in `Config.xcconfig`). The bundle
identifier is `APP_BUNDLE_ID` in `Supporting/generate_project.py`; the widget and watch app
use it plus `.PulseWidgets` and `.watchkitapp`.

## Building to TestFlight (Codemagic)

`codemagic.yaml` builds Pulse on a Codemagic Mac and uploads it to TestFlight, so you can
ship from any computer (Windows included). It runs on every push to `main` or the
`claude/practical-cannon-2s7m77` branch, or when you press **Start new build** in Codemagic.
It creates the distribution certificate and the three provisioning profiles itself on the
first run, and picks the next build number from TestFlight.

One-time setup, all in the Apple and Codemagic websites. Never put these keys in the repo
or in a chat.

1. **API key.** App Store Connect → Users and Access → Integrations → App Store Connect API →
   **+**. Role **App Manager**. Download the `.p8` file (Apple lets you download it once) and
   note the Issuer ID and Key ID.
2. **Give it to Codemagic.** Codemagic → Team settings → Integrations → Developer Portal →
   Connect. Name it exactly **`Pulse ASC`** (the YAML looks it up by that name), then add the
   Issuer ID, Key ID and `.p8` file.
3. **Bundle IDs.** Apple Developer → Certificates, Identifiers & Profiles → Identifiers → **+** →
   App IDs. Register `com.pulse.polymarket`, `com.pulse.polymarket.PulseWidgets` and
   `com.pulse.polymarket.watchkitapp`. No extra capabilities are needed.
4. **App record.** App Store Connect → Apps → **+** → New App, iOS, bundle ID
   `com.pulse.polymarket`. Then open App Information and copy the numeric **Apple ID** into
   `APP_STORE_APPLE_ID` in `codemagic.yaml` (it is not a secret). Until it is set, build numbers
   come from Codemagic's own counter.
5. **Certificate key.** On any computer (Git Bash on Windows works):

   ```bash
   ssh-keygen -t rsa -b 2048 -m PEM -f pulse_cert_key -q -N ""
   ```

   In Codemagic → the Pulse app → Environment variables, add `CERTIFICATE_PRIVATE_KEY` with the
   full contents of `pulse_cert_key` (not the `.pub`), group `appstore_credentials`, **Secure**
   ticked. Keep the file somewhere safe: later builds reuse the same certificate.
6. **Team.** If your Apple team ID (Apple Developer → Membership) isn't `49BZ7S974W`, change
   `DEVELOPMENT_TEAM` in `Config.xcconfig`.
7. **Connect the repo.** Codemagic → Add application → GitHub → this repo → **codemagic.yaml**.
   Press **Start new build**, pick the branch and the `ios-testflight` workflow.
8. **Install.** After upload, App Store Connect processes the build (about 10–20 minutes). Add
   yourself under TestFlight → Internal Testing, install the TestFlight app on the iPhone and
   open Pulse from there.

If the first build fails, the step name in the Codemagic log says where: "Fetch signing files"
means an API key, bundle ID or certificate key problem; "Build IPA" means a compile or signing
problem.

---

## Architecture

```
Pulse/                    SwiftUI app — views and view models only
  App/                    entry point, DI container (AppEnvironment), session,
                          watchlist and settings stores, hot reload hook
  DesignSystem/           type scale, glass controls, surfaces, states,
                          the brand stage
  Features/               Onboarding, Auth, Home, Explore, MarketDetail,
                          Trade, Portfolio, Activity, Profile (with Withdraw)
PulseWidgets/             Live Activity / Dynamic Island
PulseWatch/               standalone watchOS app: browse markets and books,
                          no trading

PulseCore/                platform-independent, fully tested
  Models/                 Gamma, CLOB and Data API v2 types, categories
  Networking/             HTTPClient, errors, retry, response cache
  Services/               GammaService, ClobService, DataService
                          (PolymarketAPI.swift); RelayerClient
  Realtime/               MarketSocket
  Auth/                   Keccak-256, EIP-712, typed data, signer, CLOB auth,
                          Keychain, sealed key envelopes
  Trading/                quotes, fees, validation, order building, wallet
                          address derivation, session keys, portfolio
  Activity/               Live Activity attributes, shared with the widget
  Design/                 brand colours and palette, shared with the watch
  Util/                   lenient decoding, formatting

server/pulse-relay/       Cloudflare Worker that holds the Builder API
                          credentials and forwards wallet setup to the relayer

Supporting/               Info.plists (outside the synced folders — see below)
  generate_project.py     regenerates Pulse.xcodeproj; refuses to write a
                          file with a dangling object id
  check_sources.py        static checks for the app targets (no compiler here)
  render/                 Node scripts that render design images and the icon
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

### Design

![The redesign, rendered with live markets](docs/redesign.png)

Calm, precise and lit from within. Each part takes its cue from a product
that does that part best, applying the principle rather than copying the
look:

| Borrowed principle | From | Where it shows in Pulse |
|---|---|---|
| One ownable colour, used sparingly | Spotify | **Ultraviolet** (`Brand.accent`) is the only brand colour. It marks "go" and the current selection, and nothing else. |
| Art sets the mood of the page | Spotify, Aesop | Market detail blurs the market's own artwork into its category colour; featured cards fade the picture into that shade. |
| Motion that follows physics | Apple | Springs throughout (`Motion`), SF Symbol effects, interactive glass that responds to touch. Everything stills under Reduce Motion. |
| One idea per screen, early reward | Duolingo | Onboarding is five short steps with a progress bar: live markets, interests, a price you drag, a first call that shows in dollars what it would mean, then the risks. Skip goes to the risks, never past them. |
| Hairlines, density, restraint | Linear | 1px hairlines replace shadows; rows share one surface; segmented controls slide a thumb. |
| Type does the work | Pentagram | Allo Display at tight tracking for titles and figures; Allo Text for UI; tabular numbers on anything that ticks. |
| Nothing extra | Muji | No mascot, no decoration on content. Colour appears only when it means something. |
| Search first, filters in one sheet | Airbnb | Explore is the system search tab. Categories sit in an icon row; sort is a sheet with plain descriptions. |
| A dashboard is a page of properties | Notion | Portfolio leads with one large figure, then a quiet grid of labelled values. Profile settings are rows with small icon tiles. |
| One promise, one action | Stripe | Sign-in and onboarding: a headline, one field or button, quieter alternatives below. |
| Small responses to every touch | Framer | Press springs, a haptic vocabulary (below), numeric transitions, a shake on a wrong code. |

* **Liquid Glass, per Apple's guidelines.** Glass is the layer of controls
  floating above content, never the content itself. Buttons, the tab bar,
  toolbars, the trade bar and the sign-in fields are glass; cards and rows
  are solid surfaces with a hairline. Tint is meaning only: green glass is
  Buy Yes, red is Buy No, ultraviolet is the one primary action. Adjacent
  glass shares a `GlassEffectContainer` so it blends; the tab bar, search
  tab, navigation bars and sheets are the system's own; content scrolls
  under soft scroll-edge effects (`safeAreaBar`).
* **Green is Yes, red is No**, everywhere, and nothing else is green or red.
  No category colour is green, red or ultraviolet; a test enforces it.
* **The tug.** Every market shows its odds as a split bar: Yes share on the
  left, No on the right (`TugBar` in `DesignSystem/Components/Controls.swift`).
* **Category colour.** A market's Gamma tags pick its category in
  `MarketCategory`. Each has a bright *fill* for dots and icons and a deeper
  *panel* shade under white text, for headers and featured cards.
* **Onboarding sits on solid pastels** (`Pastel`): lavender, peach, sky,
  butter and oat, one per step, easing from one to the next as you move.
  Content is white cards with a hairline, the type is a violet-black ink,
  and the one ultraviolet thing on each page is the button. No pastel is
  green or red, and a test holds every text colour at 4.5:1 on all five.
* **The brand stage** (`BrandStage`) is a slow ultraviolet mesh gradient,
  shown only behind sign-in and never behind data. `Mood` glyphs
  (animated SF Symbols) mark outcomes such as an order placed or an empty
  list.
* **Light and dark.** Every token in `Brand` has both forms, each checked
  for 4.5:1 text contrast. Profile → Appearance picks System, Light or Dark.
* **Haptics** (`Pulse/App/Haptics.swift`) are a small vocabulary, each feeling
  with one meaning, following Apple's guidance (consistent, complementary,
  sparing): `selection` for moving between choices, `toggle` for on/off,
  `detent` for dragging past a mark (the price dial, the chart, which also
  marks crossing the range's opening price), `step`/`back` through a flow,
  `impact` to commit, and `success`/`warning`/`error` for outcomes. Four
  Core Haptics signatures are used once each: `heartbeat` with the
  wordmark's first beat, `celebrate` for the first call in onboarding,
  `reject` in time with the wrong-code shake, and `arrive` at the end of
  onboarding. Nothing is felt on scroll, loading or a ticking price, and the
  Profile switch silences all of it.

![Onboarding, every step](docs/onboarding.png)

Type is **Allo** by Josh Puckett (OFL-1.1, bundled with its licence).
`Supporting/fonts/build_fonts.sh` cuts static Text and Display instances from
the variable font. All type goes through `relativeTo:`, so Dynamic Type
works, and figures use tabular numbers, so live prices don't jitter.

`Supporting/render/redesign.js` renders the screens above in a browser. It
uses colours parsed from `Brand.swift`, the bundled fonts and live market
data. It is not the app, and CSS can only approximate glass. The app icon
(a white pulse line on the ultraviolet light) comes from
`Supporting/render/make_icon.js`.

### Trading accounts

Polymarket trades from smart account wallets, not from bare keys. Pulse supports two kinds:

- **Pulse wallet (email, Google, Apple).** Privy holds the key. On first sign-in Pulse sets up the user's
  **Deposit Wallet** for free through Polymarket's relayer: it deploys the wallet, approves it for trading
  and connects it to the exchange. The relayer needs Builder API credentials, which live only in
  `server/pulse-relay` (a Cloudflare Worker; see its README). Users fund the Deposit Wallet by sending pUSD
  on Polygon to the address shown in Profile.
- **Existing Polymarket account (WalletConnect).** For accounts created with a wallet app such as MetaMask
  or Rabby. Pulse finds the account from the wallet's public Polymarket profile, works out whether it is a
  Safe or a Deposit Wallet from its address, and trades it directly. Every signature is approved in the
  wallet app, and Pulse checks it recovers to the connected account before using it. Accounts created with
  email or Google on polymarket.com can't be connected, because Polymarket holds their keys.

Every order from either kind carries Pulse's builder code
(`0xbf6c…9377`), signed into the order's `builder` field. The code is
compiled into `PulseCore` as well as set in `Config.xcconfig`, so a build
with a missing or mistyped setting still attributes every trade, and
`TradingService` refuses to sign an order without a valid code.

**Keys and recovery phrases:** see [SECURITY.md](SECURITY.md) for exactly what is stored, where, how it is locked
(Secure Enclave sealing, Face ID), and what never leaves the phone.

Configuration, all in `Config.xcconfig`, all public values:
`PULSE_RELAY_URL` (the deployed worker) and `REOWN_PROJECT_ID` (from dashboard.reown.com).

### Safety properties worth knowing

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
* **Keys never leave the device that holds them.** A Pulse wallet's key is
  held by Privy, which signs on request. Any key Pulse stores itself (a
  trade-only session key, or a legacy owner key) is sealed to the Secure
  Enclave inside a device-only Keychain item, excluded from backups. Only
  addresses and signatures leave the phone. Details in
  [SECURITY.md](SECURITY.md).
* **Withdrawals always ask for Face ID** (or the passcode), whatever the
  trade setting, and are offered only where Pulse can get the owner's
  signature: a Pulse wallet or a connected wallet app. A session key can't
  move funds out.

---

## Documentation

* [docs/API_INTEGRATION.md](docs/API_INTEGRATION.md) — every endpoint used,
  the auth scheme, order signing, and three API behaviours that are easy to
  get wrong
* [docs/CONFIGURATION.md](docs/CONFIGURATION.md) — credentials and what is
  and is not a secret
* [docs/CHECKLIST.md](docs/CHECKLIST.md) — feature status

## Risk

Prediction markets carry risk, and a position can lose its entire value.
Prices are set by other traders, not by any forecast. Nothing in this app is
financial advice. Availability depends on your jurisdiction and account
eligibility, which Polymarket determines — this client does not work around
those controls.
