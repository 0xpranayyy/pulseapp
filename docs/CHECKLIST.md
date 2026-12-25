# Development checklist

"Verified" means covered by a test that runs, or exercised against the live
API during development. Items were last gone through on 2026-12-18; everything
since then (combos, perps, daily calls, crash reports) is in the
[changelog](../CHANGELOG.md).

Test counts on 2026-12-25: `PulseCore` has 466 tests, 12 of which only run when
switched on, and the relay has 52. All pass.

## Core — verified

### Decoding

- [x] Gamma models decode unmodified production JSON — *verified, test*
- [x] JSON-string-encoded arrays (`outcomes`, `clobTokenIds`) — *verified, test*
- [x] Mixed string/number numerics — *verified, test*
- [x] Data API **v2** envelope, snake_case, cursor paging — *verified, test*
- [x] Order book normalisation (best-first, zero levels dropped) — *verified, test*
- [x] Price history decode (Data API v2, and the retired CLOB shape) — *verified, test*
- [x] Price series fitted to the range on screen: clipped, opened by the
      last earlier price, ended at the live price — *verified, test*
- [x] All five date formats Polymarket emits — *verified, test*
- [x] Market categories from Gamma tags (first match wins, unknown is "other") — *verified, test*
- [x] View contracts: Yes/No complementary, one-sided books don't invent a midpoint,
      tradability needs every flag — *verified, test*

### Crypto and signing

- [x] Keccak-256 vs published vectors — *verified, test*
- [x] Address derivation vs known keys — *verified, test*
- [x] EIP-55 checksum — *verified, test*
- [x] EIP-712 domain separators per exchange, protocol v2 domains — *verified, test*
- [x] Order struct hash, field-sensitive — *verified, test*
- [x] Order typed data matches a reference encoder and the hand-rolled hash — *verified, test*
- [x] uint256 encoding of 77-digit token ids — *verified, test*
- [x] secp256k1 recoverable signing, `v = 27 + recid`; recovery returns the signer — *verified, test*
- [x] L2 HMAC covers timestamp, method, path and body — *verified, test*
- [x] L1 header construction — *verified, test*

### Accounts and wallets

- [x] Deposit Wallet, Safe and Proxy address derivation vs vectors — *verified, test*
- [x] Account classification from an address (Deposit Wallet, Safe or Proxy) — *verified, test*
- [x] Deposit Wallet order digest and signature wrapping — *verified, test*
- [x] Trading approval calldata and wallet batch digest — *verified, test*
- [x] Session keys: authorize/revoke calldata, batch digest, signature wrap — *verified, test*
- [x] Withdraw: pUSD transfer calldata, amounts round down, recipient checks — *verified, test*
- [x] Redeem calldata, including the neg-risk adapter — *verified, test*
- [x] Sealed key envelopes: round-trip, reject wrong key and tampering, no plaintext stored — *verified, test*
- [x] A session-key authorization sends no private key in any request — *verified, test*
- [x] Secret store round-trip — *verified, test*

### Trading

- [x] Order amount rounding vs the documented worked example — *verified, test*
- [x] Order book walking (buy/sell, partial, limits) — *verified, test*
- [x] Tick conformance and snapping — *verified, test*
- [x] Order validation (balance, size, tick, slippage, auth) — *verified, test*
- [x] Fee estimation, platform + builder — *verified, test*
- [x] Builder code on every order: compiled-in fallback, validated, and
      submission refused without it — *test; live check that the code is
      enabled*
- [x] Order preparation: quote, worst-price signing, fees, rejections — *verified, test*
- [x] Portfolio aggregation, allocations sorted by value — *verified, test*

### Other

- [x] WebSocket frame parsing, all event types — *verified, test*
- [x] Retry classification and user-facing messages — *verified, test*
- [x] Response caching: live data never served from cache — *verified, test*
- [x] Money/probability formatting — *verified, test*
- [x] Category panel colours clear 4.5:1 under white text; none is green or red — *verified, test*

## Live integration — verified against the real APIs

Run with `PULSE_LIVE_TESTS=1 swift test --filter LiveSmokeTests`. On 2026-12-18, all 7
passed against production hosts. Read-only: no credentials, no orders.

- [x] Existing account lookup and wallet-type classification
- [x] Gamma returns tradable events with usable token ids and probabilities
- [x] CLOB book parses, is best-first, uncrossed, and agrees with `/midpoint`
- [x] Tick size is one of the six documented values
- [x] Price history from the Data API (`/v2/prices-history`) for all six
      chart ranges, each drawable once fitted. The CLOB endpoint it replaces
      answers HTTP 410.
- [x] Data API **v2** envelope, cursor paging, `/value`, `/activity`
- [x] Recent trades decode, notional arithmetic holds
- [x] Search returns relevant events

## Networking — implemented

- [x] Centralised `HTTPClient`, retry with jittered backoff, `Retry-After`
- [x] Request cancellation, offline detection
- [x] L2 auth injected without the HTTP layer owning secrets
- [x] Shared response and image cache, sized for a feed
- [x] Artwork downsampled to its drawn size off the main thread and kept
      decoded in memory (`ImagePipeline`), with shared in-flight downloads
- [x] JSON decoded off the HTTP actor, so concurrent feeds decode in
      parallel
- [x] Market WebSocket: reconnect, re-subscribe, 10s heartbeat, stale-state publishing
- [x] Subscriptions change with `subscribe`/`unsubscribe` operations (a
      second subscription message is ignored by the server), and returning
      to a market reconnects
- [x] Live odds from the order book everywhere: batched `/midpoints`,
      `/spreads` and `/last-trades-prices` (200 tokens a request, in
      parallel), with Polymarket's display rule (midpoint, or last trade past
      a 10¢ spread) — *verified, test + live test*
- [x] Home and Search reprice every 10s; the market page streams the market
      in view, every chart line and the rows on screen
- [x] Cursor pagination (Data API) and offset pagination (Gamma)
- [x] Debounced search (280 ms)

## Relay server — implemented, tested

- [x] Cloudflare Worker (`server/pulse-relay`) holding the Builder API credentials
- [x] Checks the caller's Privy access token
- [x] Allows six relayer routes only; Deposit Wallet batches must go to the factory
- [x] Every route needs a signed-in Pulse user (Privy access token)
- [x] Adds builder signature headers and forwards to the relayer
- [x] Deployed to Cloudflare at `pulse-relay.pulse-markets.workers.dev`; `PULSE_RELAY_URL` points at it
- [x] Builder API key, secret and passphrase set on the worker as encrypted Cloudflare secrets (never in the app or repo)

## App — implemented, not yet run on a simulator

### Accounts

- [x] Sign-in with email code, Google or Apple (Privy), with an embedded wallet
- [x] Gas-free Deposit Wallet setup through the relay on first sign-in
- [x] Link an existing Polymarket account (Deposit, Proxy or Safe wallet):
      key pasted once, account shown for confirmation, sealed by the Secure
      Enclave behind Face ID, tied to the Pulse sign-in that linked it
- [x] Link by recovery phrase (BIP-39, 12–24 words, optional passphrase):
      masked word grid with completions from the official list, word and
      checksum checks, first ten accounts of `m/44'/60'/0'/0/n` searched,
      only the chosen account's key kept, phrase never stored — *verified,
      official vectors + known MetaMask address*
- [x] Linked accounts show their real balance, positions, open orders and
      history; Deposit Wallets trade with a session key, older accounts sign
      each order with Face ID
- [x] Unlink from Account; signing out deletes the linked key
- [x] Onboarding ends signed in, linked or set up, and ready to trade
- [x] Activity opens on Open orders (left), History on the right
- [x] Deposit and Withdraw buttons in Portfolio
- [x] Relay hardened: sign-in before reading bodies, 32 KB cap, contract
      call allowlist, ES256 pinned, Cloudflare rate limiter
- [x] Signed requests never touch the disk cache
- [ ] WalletConnect (needs a Reown project ID)
- [ ] Withdraw and redeem from older Proxy and Safe accounts in the app
- [x] Instant trading: the Privy owner authorizes a trade-only session key
      during setup and renews it; owner signs orders if that fails
- [x] Session key revoked on-chain at sign-out
- [x] Keys sealed to the Secure Enclave; optional Face ID before every trade
- [x] "How your account is protected" page
- [x] Sign in with Apple entitlement; TestFlight workflow enables the
      capability on the App ID
- [ ] Apple and Google switched on in the Privy dashboard (only email is on)

### Screens

- [x] Onboarding: a welcome around the live hero (the mark split at a real
      market's odds, turning), then five steps with a progress bar:
      interests (saved, used by Home), one lesson where the dragged price
      splits the mark and a call shows the dollars both ways, the risks
      (Skip leads to them, never past them), the account, and setup
- [x] "I already trade on Polymarket" on the welcome, straight to the risks
      and linking
- [x] Section tabs on Home and Live carry each section's own icon
- [x] System tab bar, line icons only: Home (the Pulse mark), Portfolio,
      Live, Activity, Search; a glass pill marks the current tab; each icon
      has its own small effect; minimises on scroll; reselecting scrolls to top
- [x] Account capsule on Home and Live (cash beside a mark split between
      cash and positions) opening an account sheet: total, Deposit,
      Portfolio, Watchlist, Activity, Settings, security, legal
- [x] Deposit sheet: QR code, address in groups of four, copy, what to send
- [x] Live tab: every game in progress, grouped by sport with counts; the
      clock in red, scores (tennis by set), and a price key per side that
      fills as far as its chance, draw included (`GameSide`, tested); odds every
      10 s, scores every 20 s
- [x] Home, a curated front page (rules in `PulseCore/HomeFeed`, tested):
      a header with the mark and the account capsule; topic tabs (Home, Sports,
      Politics, Crypto…) that switch the page under a fixed header; league
      chips with Polymarket's league icons (`/sports`); live cards with a tug
      bar between the sides; Most traded cards drawn as the mark at the
      leading chance; top stories from Polymarket's editorial picks with the top
      three outcomes and today's move; live games with logos, score, clock
      and win odds, refreshed every 30 s; trending (no side listings,
      settled markets or live games); biggest movers (no games, thin or
      near-certain markets); watchlist; for you; ending soon within the
      week from busy markets only. Rows show the leading outcome.
- [x] Search: field pinned at the top; Polymarket's 14 categories in an
      icon row (Trending, New, Politics, Sports, Crypto, Finance,
      Geopolitics, Tech, Culture, World, Economy, Science, Elections,
      Weather), each with its sub-topic chips from Gamma's related tags; a
      sort sheet with 6 described orders; infinite scroll
- [x] Market detail: the chance large with the odds chart right under it;
      a line per competing outcome (up to 4, histories fetched in parallel)
      with a scrubbable legend, both sides of a two-sided line, or one line
      over its opening price; 6 ranges that end at the live price; stats,
      depth-visualised order book, recent trades, top holders, related
      markets, rules sheet, live price follows the scroll
- [x] Games: open on the moneyline, scoreboard header, markets in
      sportsbook sections with the main line first (`MarketBoard`, 12 tests),
      five rows per section then Show all
- [x] Buy buttons in solid colour; team and Over/Under buttons in the
      chart's ink and violet
- [x] Multi-outcome event handling
- [x] Trade sheet: market + limit, buy + sell, live quote, fees, payout,
      confirmation step, and a result for each thing the exchange can do
      (bought, sold, placed, received, not filled, failed), each with its own
      motion and haptic — *status mapping verified, test*
- [x] Portfolio: value, P&L, allocations, 5 lifecycle filters, manual redeem
      (a collected win celebrates)
- [x] Activity: history with paging, open orders, cancel (the order slides
      away, with a toast)
- [x] Settings (from the account sheet): account card with balance, deposit and
      withdraw, lifetime stats, watchlist, theme (System, Light, Dark), odds
      format (percent, price, payout), haptics, trading safeguards, account
      security, legal and risks, sign out — flat rows, ink switches
- [x] Watchlist page: every starred market, newest first, live prices
- [x] Sign-in: its own scene, the account pass (draws a heartbeat, beats,
      narrates the sign-in), then Apple, Google, email in place, then the
      code on the same page; fits one screen
- [x] Zoom transitions from every market card and row into the market page
- [x] Account pictures: Polymarket profile photo, or pattern avatars made
      from the address (choose in Account, Shuffle for more)
- [x] Portfolio value and P&L marked at live order-book prices every 10 s
- [x] Withdraw pUSD to a Polygon address (Pulse wallets and wallet-app
      accounts; always asks for Face ID)
- [x] Live Activity and Dynamic Island for a market
- [x] Standalone watch app: browse markets and order books, no trading

### Design and accessibility

- [x] Quiet: black on white, colour only for Yes, No and market pictures;
      the Live odds mark, a circle split 62/38 (Home tab, app icon in light,
      dark and tinted, watch icon, launch screen, onboarding, sign-in); rows on the page with dotted rules; Allo type
- [x] Liquid Glass (iOS 26) for controls only: glass buttons, toolbars,
      trade bar, system tab bar and sheets (fields and code boxes are solid
      grey, with an ink rim and drawn caret on focus); tint only
      for Yes, No and the ink primary action; GlassEffectContainer for adjacent
      glass; soft scroll-edge effects
- [x] Design system: borderless grey panels, dotted rules, tug bar, mood
      glyphs drawn from the mark, skeletons shaped like the rows they
      replace, empty and error states for every screen
- [x] Sentence-case labels and line icons throughout; amounts typed large
      and centred in the trade sheet and withdraw flow
- [x] Light and dark themes, every text colour at 4.5:1 or better in both
- [x] Haptic vocabulary (`Haptics.swift`): prepared UIKit generators plus
      Core Haptics signatures (open, heartbeat, celebrate, reject, arrive), all
      behind the Profile switch
- [x] Launch screen (the mark at 50/50) and an opening animation that
      continues from it: the split settles at 62, the sides part, the app
      settles in; tap to skip, fades under Reduce Motion
- [x] Dynamic Type throughout, VoiceOver labels, 44pt touch targets, Reduce
      Motion respected
- [x] Browser mockups of the key screens, before and after
      (`Supporting/render/compare.js` → `docs/design/early/quiet.png`, `docs/design/early/compare.png`)

### Tooling

- [x] Hot reload in the Simulator (InjectionNext, Debug Simulator builds only)
- [x] `Supporting/check_sources.py` static checks pass (31 app files, 29 core files)
- [x] Codemagic workflow that builds and uploads to TestFlight
- [x] Compiles: app, widgets and watch app build with Xcode 27.2 on
      Codemagic (`ios-compile-check`), no warnings in Pulse's own code

## Not done

- [x] Runs in the iOS 27.2 Simulator (iPhone 18 Pro): every screen opens,
      light and dark, captured by the `ios-screenshots` workflow
- [x] Jitter and load audit (`ONLY=audit`): idle frames show no movement
      beyond live dots and real price ticks; no content jumps while loading
- [x] Finished games and ended markets show "awaiting the result" instead
      of Buy buttons
- [ ] Run on a real phone (needs TestFlight signing, below)
- [x] TestFlight signing in Codemagic: App Store Connect key, certificate
      key, bundle ID, distribution certificate and profiles; signed IPA builds
- [x] App Store Connect app record for `com.pulse.polymarket`; version 1.0
      (build 21, account pictures, link by recovery phrase, sign-in pass, zoom transitions, live-marked Portfolio) uploaded to TestFlight for internal testers
- [ ] TestFlight Test Information (feedback email, review contact), needed
      before external testers
- [ ] Deposits other than sending pUSD on Polygon to the wallet address:
      no in-app bridging or buying
- [ ] Push notifications (no server to send them)
- [ ] User WebSocket channel for order/trade push (the URL is defined, not used)
- [ ] iPad-optimised layouts (builds universal, laid out for iPhone)
