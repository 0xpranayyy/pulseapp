<picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/pixel/pulse.png"><img width="100%" src="docs/pixel/pulse.gif" alt="Pulse — a cat watches the city from a trading desk at night."></picture>

# Pulse

A native SwiftUI client for Polymarket. Follow the odds on iPhone and Apple Watch, place orders on iPhone, and track positions as prices change.

[Run locally](#run-locally) · [Developer guide](#developer-guide) · [API reference](docs/API_INTEGRATION.md) · [Watch the trailer](docs/pulse-trailer.mp4)

![Pulse on iPhone showing onboarding, markets, price history, order entry, and portfolio](docs/quiet.png)

**On iPhone**, explore markets, compare outcomes, review price history, and manage orders and positions. Live Activities put updates on the Lock Screen and Dynamic Island.

**On Apple Watch**, browse markets and order books without opening the phone app. Trading stays on iPhone.

Pulse is an independent client built on Polymarket’s public APIs. It is not affiliated with or endorsed by Polymarket.

## Risk

Prediction markets carry risk, and a position can lose its entire value.
Prices are set by other traders, not by any forecast. Nothing in this app is
financial advice. Availability depends on your jurisdiction and account
eligibility, which Polymarket determines — this client does not work around
those controls.

## Run locally

Use Xcode 26 or later with Swift 6. The app targets iOS 26 and watchOS 26.

```bash
git clone https://github.com/0xpranayyy/pulseapp.git
cd pulseapp
open Pulse.xcodeproj
```

Choose the **Pulse** scheme and an iPhone simulator. Run with **⌘R**. Swift Package Manager resolves the dependencies on the first build.

See [configuration](docs/CONFIGURATION.md) for credentials and [the feature checklist](docs/CHECKLIST.md) for implementation status.

<picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/pixel/tape.png"><img width="100%" src="docs/pixel/tape.gif" alt="An illustrated strip of moving market candles."></picture>

## Developer guide

<details>
<summary><strong>Build and test results from December 2026</strong></summary>

## Build status

**The app, widgets and watch app compile** with Xcode 27.2 (iOS 27.2 SDK)
on Codemagic, with no warnings in Pulse's own code, under Swift 6 strict
concurrency (last run 2026-12-18). The `ios-compile-check` workflow in
`codemagic.yaml` builds every target for the iPhone Simulator with signing
off, so it needs no Apple credentials. `ios-screenshots` launches the
Debug build in the Simulator on every screen, light and dark, and keeps the
screenshots as build artifacts (`Supporting/screenshots/capture.sh`; screens
open through the Debug-only `-PulseScreen` launch argument in
`Pulse/App/ScreenshotRoute.swift`). Every screen opens in the iOS 27.2
Simulator on an iPhone 18 Pro (`docs/app-light.png`, `docs/app-dark.png`).
Version 1.0 (build 21) is uploaded to TestFlight by the `ios-testflight` workflow.

Also verified, by a Swift 6.2 toolchain on Linux:

* `PulseCore` — all 29 source files — **compiles clean**, with no warnings,
  under Swift 6 strict concurrency.
* **All 198 offline tests pass**, including decoding of unmodified production
  JSON and cryptographic vectors from outside this codebase. Eight more live
  tests call the real APIs and skip unless `PULSE_LIVE_TESTS=1` is set.
* **All 8 live tests pass** against production, including price history
  for every chart range and Pulse's builder code being enabled. (Polymarket retired the CLOB's `/prices-history`;
  the chart now reads the Data API's `/v2/prices-history`.)
* The relay worker's 11 tests pass.
* `Supporting/check_sources.py` runs static checks over the app targets'
  sources for use off a Mac. It reports no issues.

Verifying the core this way caught two real bugs that would otherwise have
shipped: `Data` slices keep their parent's indices, so hashing anything from
`dropFirst()` trapped; and the currency formatter rendered `US$` instead of
`$` on a non-US locale.

</details>

<details>
<summary><strong>Requirements and dependencies</strong></summary>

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
Manager resolves three dependencies on first build. `PulseCore` uses two:

* [`swift-secp256k1`](https://github.com/21-DOT-DEV/swift-secp256k1) — the
  audited libsecp256k1 wrapper, for order signing
* [`swift-crypto`](https://github.com/apple/swift-crypto) — HMAC-SHA256 for
  CLOB request signing

The app target adds one more:

* [`privy-ios`](https://github.com/privy-io/privy-ios) (2.19 or later, below 3) — sign-in with
  email, Google or Apple, and the embedded wallet that holds the account's owner key

No configuration is needed to browse markets. To place orders, see
[docs/CONFIGURATION.md](docs/CONFIGURATION.md).

</details>

<details>
<summary><strong>Simulator hot reload</strong></summary>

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

</details>

<details>
<summary><strong>Core tests</strong></summary>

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

Static checks for the app targets, for use off a Mac (the real compile is
the Codemagic `ios-compile-check` workflow):

```bash
python3 Supporting/check_sources.py
```

</details>

<details>
<summary><strong>Distribution and TestFlight</strong></summary>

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
It creates the distribution certificate and the provisioning profiles itself, looks up the
app record by bundle ID, and picks the next build number after TestFlight's latest.

Setup status (2026-12-18): **working.** Pulse is added to Codemagic; the workflow uses the
team's App Store Connect key (`hoyakerii-asc`); `CERTIFICATE_PRIVATE_KEY` is a secure variable in
the `appstore_credentials` group; the bundle ID `com.pulse.polymarket`, an Apple Distribution
certificate and the App Store profiles exist; the app record exists (Apple ID 6849231860); the
App ID has Sign in with Apple (the workflow turns it on and replaces older profiles). Build 21,
with account pictures, linking by recovery phrase, the sign-in pass, zoom transitions and live-marked Portfolio, is uploaded for internal testers. External beta review is off
(`submit_to_testflight: false`) until Test Information is filled in on App Store Connect.

Apple rejects a build at upload or during processing (by email only) unless: every app in the
bundle has an icon, the watch app included (`PulseWatch/Assets.xcassets`); `Info.plist` has a
purpose string for every protected API the binary links, dependencies included; and `Pulse/PrivacyInfo.xcprivacy` declares every required-reason API
(UserDefaults, system boot time).

Never put API keys or the certificate key in the repo or in a chat.

**Install.** After upload, App Store Connect processes the build (about 10–20 minutes). Add
yourself under TestFlight → Internal Testing, install the TestFlight app on the iPhone and
open Pulse from there.

If a build fails, the step name in the Codemagic log says where: "Fetch signing files" means
an API key, bundle ID or certificate key problem; "Build IPA" means a compile or signing
problem; "Publishing" means App Store Connect rejected the upload (the log names the rule).

</details>

<details>
<summary><strong>Architecture and source layout</strong></summary>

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

</details>

<details>
<summary><strong>Interface and interaction design</strong></summary>

### Design

[View the interface overview](docs/quiet.png)

**Quiet**: black on white, and nothing on the page that doesn't mean
something. It grew out of the founder's own tab bar from Figma — five ink
icons, no labels, one pill of glass behind the current tab, and the Pulse
mark as Home — carried through every screen. `docs/compare.png` sets each
screen beside the design it replaced.

* **The mark is a market.** A solid circle cut at its odds: 62 on the ink
  side, 38 on the lilac (`PulseMark` in
  `DesignSystem/Components/BrandStage.swift`). It is the same split as every
  Yes/No in the app, made solid. One shape everywhere: the app icon, the
  launch screen, the Home tab, onboarding, sign-in and the Profile wallet.
  Because it is a price it can move: it beats by ticking its split up and
  back, and moods slide it towards one side.
* **The opening** (`Pulse/App/SplashView.swift`). The launch screen shows
  the mark at 50/50. The opening starts from exactly that frame: the split
  springs to 62 with a small overshoot, like a price settling, and a crisp
  haptic tick lands with it. Then the two sides part along the cut and
  fade while the app settles from 96.5% to full size. It takes about 1.1
  seconds, Home loads underneath from the first frame, a tap skips it, and
  under Reduce Motion it just fades.
* **Colour carries meaning or it isn't there.** The interface is ink at
  three strengths on a white page (`Brand`). "Go" is ink, so the primary
  action is the darkest thing on a screen. **Green is Yes, red is No**,
  everywhere, and nothing else is green or red. The only other colour is a
  market's own picture; category colours survive only as a stand-in when a
  market has no artwork.
* **Rows sit on the page.** Lists aren't boxed: rows line up with the
  headings above them, divided by dotted rules (`DottedRule`). A soft grey
  panel, with no border, is kept for forms and summaries, where grouping is
  the point.
* **Liquid Glass, per Apple's guidelines,** and only on what floats: the
  system tab bar and its selection pill, navigation bars, the round back,
  close and star buttons, the trade bar and sheets. Text fields and the
  sign-in code boxes are solid grey, the same in every form. Coloured
  buttons are solid paint, not tinted glass: tinted glass takes its tone
  from what is behind it, and on a phone a green Buy read as a grey,
  disabled one. Colour is meaning only: green is Buy Yes, red is Buy No,
  ink is the one primary action. Adjacent glass shares a
  `GlassEffectContainer`; content scrolls
  under soft scroll-edge effects (`safeAreaBar`).
* **The tab bar** is the system's own, line icons only: Home (the mark),
  Portfolio, Live, Activity and Search. Search is a tab in the row, with
  its field pinned at the top of the screen.
* **The mark is the data.** The live-odds mark is drawn at real odds
  wherever a single split says something: each market on the sign-in
  board, the Most traded cards on Home, and your account, split between
  cash and positions. A two-sided game stretches it into a tug bar.
* **The account is a capsule, then a sheet.** Home and Live carry a glass
  capsule at the top right with your cash beside that split mark (Sign in
  when signed out). It opens a sheet: your total, Deposit (a QR code) and
  Portfolio, then Watchlist, Activity, Settings, account security and legal.
* **Prices you can press are gauges** (`OddsKeyStyle`): a flat key that
  fills from its leading edge as far as the outcome's chance, green for
  Yes, red for No, ink for a side of a game, grey for the draw; pressing
  deepens the fill. Settings → Odds format writes prices as a chance
  (27%), a price (27¢) or a payout (3.70x).
* **Section tabs** (`PulseTabs`) are an outline icon and a word: each
  category has the same icon as in Search, and each sport on Live its own.
  The selected tab is in ink, its icon fills in and bounces once.
* **Seven sizes, one family** (`Typography`): 64 for the one figure a
  screen is about, 34 for headlines, 22 for a market's question, 20 for a
  row's probability, then 16, 14 and 12 for everything else. Medium is the
  default weight and SemiBold the heaviest; hierarchy comes from size and
  from ink at three strengths, not from bolder type. Tabular figures on
  anything that ticks. Labels are sentence case, never spaced capitals.
* **Every gap is on the scale** (`Layout.Space`: 2, 4, 8, 12, 16, 24, 32,
  64). An indent that lines up with text beside an icon is written as the
  icon's size plus a step.
* **Cards hold a number and a short label**, not sentences. Explanations
  live one tap away (the protection page, Legal and risks).
* **One icon set at one weight:** SF Symbols, Medium.
* **Try to break it first.** Debug builds have a stress mode
  (`-PulseData stress`, `Pulse/App/StressData.swift`): 200-character and
  unbroken titles, 30 outcomes, accents, emoji and right-to-left text, 1%
  and 99% odds, a billion-dollar volume and a zero one, broken pictures,
  long team names, an absurd order book. `-PulseData offline` fails every
  request. The screenshot workflow photographs both, and the stress screens
  at the largest accessibility text size.
* **Nothing moves unless it means something.** `ONLY=audit` on the
  screenshot workflow photographs every screen scrolled top, middle and
  bottom, then 30 idle frames each of Home, Search, a market and a game,
  and a timed sequence of each loading. Comparing the idle frames catches
  jitter (only the live dots and real price ticks may change); the load
  frames catch content jumping as it arrives. Lists, order books and chart
  lines are only set when a value actually changed, and each screen
  observes its prices in its own scope, so a price tick never redraws the
  navigation bar.
* **Icons are line icons in ink.** Settings, activity and safety rows use
  thin outlined symbols on soft grey, never coloured tiles; filled symbols
  are kept for state (a starred market, a selected option).
* **Moods are the mark.** Empty, error and success states show the mark
  itself, its split sliding with the mood: towards ink for a win, back
  towards lilac for an error, level when unsure or empty.
* **The tug.** Odds also show as a thin split bar: Yes share on the left,
  No on the right (`TugBar` in `DesignSystem/Components/Controls.swift`).
* **Market detail** puts the odds first: the question, the chance large,
  and the odds chart right under it.
  * **The chart** draws one line per outcome when outcomes compete (the
    leader in ink, then violet, blue and amber, `Brand.series`; never green
    or red), both sides of a two-sided line, or one Yes line over a dotted
    rule at the range's opening price. Scrubbing moves a legend of values.
  * **Two named sides** (a team, Over or Under) show both chances large over
    a tug bar, in the chart's ink and violet, and their Buy buttons match.
  * **Games** get a scoreboard (logos, score and clock, or the start time)
    and open on who wins. An NBA game is one event with around 500 markets,
    so `MarketBoard` (PulseCore) sorts them into sportsbook sections (game,
    spread, total, halves, quarters, player props), main line first, behind
    a row of chips. Every section shows five rows, then "Show all".
* **The live hero** (`LiveOddsHero`): the mark, large, split at the odds of
  a real featured market and turning to the next every few seconds, with
  the chance, what it's the chance of and the question beneath. It opens
  onboarding, so the first thing anyone sees is a price.
* **Account pictures** (`Avatar.swift`): the account's Polymarket photo
  when it has one, otherwise a pattern avatar in the mark's language
  (split, bands, quarters or moon, in one of eight colour pairs with no
  green or red), worked out from the address so it's the same everywhere.
  Tap the picture in Account to choose the photo or one of twelve
  patterns, with Shuffle for more; the choice is saved per account.
* **Sign-in** is its own scene: the account pass (`AccountPass`), a solid
  ink card that rises in, draws a heartbeat, beats with the mark and
  narrates the sign-in on its last line (ready, code sent, signing in,
  you're in). On the code step it stays, smaller.
* **Transitions:** market pages zoom out of the card or row that opened
  them and pull down to close (`MarketZoom`); onboarding pages and Home's
  sections push a short distance the way you moved, the old page fading
  faster so two pages never read as one.
* **Onboarding** is a welcome and five steps on the white page with a
  progress rail: interests (big tiles that fill with ink), one hands-on
  lesson (drag the price and the mark splits with it, then back a side and
  see the dollars either way), the risks, the account (new or existing
  Polymarket trader, signed in without leaving the flow), and a live setup
  checklist. "I already trade on Polymarket" on the welcome skips the
  lessons, never the risks.
* **Light and dark.** Every token in `Brand` has both forms, each checked
  for 4.5:1 text contrast. Settings → Theme picks System, Light or Dark.
  Onboarding is always light.
* **Results** (`Pulse/DesignSystem/Components/Outcomes.swift`) say exactly
  what the exchange did: Bought, Sold, Order placed (resting on the book),
  Order received (a live game's matching delay), Not filled, or Order not
  placed. Each has one movement: rings and confetti for a buy, a rolling
  figure, a beacon while an order waits, a head-shake for a failure.
  Cancelling an order and collecting a win confirm with a toast.
* **Live odds.** Every price is the order book's, by Polymarket's display
  rule (midpoint, or the last trade past a 10¢ spread): batched CLOB quotes
  on every load and every 10 seconds, and the market socket for the market
  in view, its chart lines and the rows on screen.
* **Haptics** (`Pulse/App/Haptics.swift`) are a small vocabulary, each feeling
  with one meaning, following Apple's guidance (consistent, complementary,
  sparing): `selection` for moving between choices, `toggle` for on/off,
  `detent` for dragging past a mark (the price dial, the chart, which also
  marks crossing the range's opening price), `step`/`back` through a flow,
  `impact` to commit, and `success`/`warning`/`error` for outcomes. Five
  Core Haptics signatures are used once each: `open` with the opening
  animation, `heartbeat` with the mark's first beat, `celebrate` for the first call in onboarding,
  a filled buy and a collected win,
  `reject` in time with the wrong-code shake, and `arrive` at the end of
  onboarding. Nothing is felt on scroll, loading or a ticking price, and the
  Profile switch silences all of it.

Type is **Allo** by Josh Puckett (OFL-1.1, bundled with its licence).
`Supporting/fonts/build_fonts.sh` cuts static Text and Display instances from
the variable font. All type goes through `relativeTo:`, so Dynamic Type
works, and figures use tabular numbers, so live prices don't jitter.

`Supporting/render/compare.js` renders the Quiet screens above, and the
before-and-after board, in a browser with the bundled fonts and live market
data. They are mockups, not the app, and CSS can only approximate glass.
The app icon (light, dark and tinted), the watch icon, the launch screen
image and the Home tab's `PulseMark` image come from
`Supporting/render/make_icon.js`, which draws them from the same geometry
as the in-app mark (`Supporting/render/odds.js`).

</details>

<details>
<summary><strong>Trading accounts and safety</strong></summary>

### Trading accounts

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

Every order carries Pulse's builder code
(`0xbf6c…9377`), signed into the order's `builder` field. The code is
compiled into `PulseCore` as well as set in `Config.xcconfig`, so a build
with a missing or mistyped setting still attributes every trade, and
`TradingService` refuses to sign an order without a valid code.

**Keys:** see [SECURITY.md](SECURITY.md) for exactly what is stored, where, how it is locked
(Secure Enclave sealing, Face ID), and what never leaves the phone.

Configuration, all in `Config.xcconfig`, all public values: `PRIVY_APP_ID`, `PRIVY_CLIENT_ID`
and `PULSE_RELAY_URL` (the deployed worker, `https://pulse-relay.pulse-markets.workers.dev`). Apple and Google sign-in must also be switched on in
the Privy dashboard (Login methods → Socials; Apple's Client ID is the bundle ID).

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
* **Keys never leave the device that holds them.** The owner key is held by
  Privy, which signs on request. The one key Pulse stores itself, the
  trade-only session key, is sealed to the Secure Enclave inside a
  device-only Keychain item, excluded from backups. Only addresses and
  signatures leave the phone. Details in [SECURITY.md](SECURITY.md).
* **Withdrawals always ask for Face ID** (or the passcode), whatever the
  trade setting, and are signed by the owner key. A session key can't move
  funds out.

</details>

## Documentation

* [docs/API_INTEGRATION.md](docs/API_INTEGRATION.md) — every endpoint used,
  the auth scheme, order signing, and three API behaviours that are easy to
  get wrong
* [docs/CONFIGURATION.md](docs/CONFIGURATION.md) — credentials and what is
  and is not a secret
* [docs/CHECKLIST.md](docs/CHECKLIST.md) — feature status
