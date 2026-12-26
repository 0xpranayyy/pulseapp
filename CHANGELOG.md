# Changelog

What changed in Pulse, newest first, by TestFlight build. The version is 1.0
throughout; the number in brackets is the build. Times are UTC.

## Next build

**Website**
- **Pulse on the web (new):** live markets, games, search, charts with the order
  book beside them, and any Polymarket portfolio, at `/trade`. It works on
  desktop, tablet and phone, in dark and light.
- Trading on the web is built but switched off. It needs the relay change below
  and a small test with real money first.
- Homepage: a section for the web version, team names that change colour where
  the odds cut them, and app pictures without perps.
- Privacy and Licences cover the web version.
- The fees page no longer covers perps, which the App Store version doesn't
  have. Testers still see that fee in the app before they agree to it.

**Relay (not deployed yet)**
- Pages on pulseswipe.online may call the wallet routes. Every other site is
  refused, and signing in is still required.

## Builds 52 and 53: 26 Dec, 08:22 and 08:33

The same app twice: 52 is the App Store version, without perps, and 53 is the
testers' version, with them.

**App**
- **An App Store version without perps (new):** the first version for the App
  Store leaves perps out: no Perps tab, positions, balance or trading. The code
  isn't in that app at all, rather than switched off. TestFlight builds for our
  own testers keep perps as they are.

- **Leagues in sports:** pick a sport, then its league: Premier League, LaLiga,
  Serie A, NBA, College Basketball, CS2 and every other one Polymarket lists,
  each with its own badge. It works in Sports on Home, in Live and in Search.
  "All leagues" opens the full list with a search field.
- A league's page has all of its games, not only the busiest few. A sport used
  to show about 27 of the 246 soccer matches in a week.
- A league between seasons still has a page, with its season markets such as
  the champion and top four.
- Rugby, golf, racing, volleyball, handball, table tennis and darts show as
  sports of their own while they have something open. They were under "Other".
- The Sports page uses much less data: scores refresh every half minute, the
  long list of games every two and a half.
- Dark badges such as the Champions League's are lighter in dark mode, and a
  red logo on a red card turns pale, so both can be seen.
- Percentages line up with the words under them, and a stopped match says
  "Suspended" instead of "SUS".
- Turning down Face ID on an order takes you back to it. It used to say the
  order "may have gone through" when nothing had been sent. The same goes for
  being offline and for a key that needs Face ID set up again.
- A limit order priced to fill straight away now shows the fees it will pay.
  It used to show the lower fee of an order that waits.
- Orders are for exactly the shares and price you typed. About one in seven
  came out a hair different: selling 2.28 shares sold 2.27, and a very small
  limit order could miss its price. "Max" no longer drops a cent either.
- Tapping History straight after opening Activity loads it. It could say "No
  history yet" to someone with plenty.
- A linked Polymarket account renews its trading key with one Face ID when the
  key is due. Before, every order would have started asking for Face ID.
- Home shows real prices sooner, and starred markets and interests load
  together instead of one after another.
- Placing an order no longer hangs when Polymarket's balance check is slow.

**Website**
- **Our film (new):** "Knew it.", the 30 second commercial, plays on the
  homepage. Phones get a lighter copy, and nothing downloads until you press
  play. It replaces the old trailer at `/pulse.mp4`.

**Behind the scenes**
- The App Store version has its own upload, started by hand. It opens the
  finished app and stops if it finds any trace of perps, byte by byte.
- Tests now run on both versions.

## Build 51: 25 Dec, 19:42

**App**
- **Take the other side (new):** pick a side of any market and send the other
  one to a friend. It's free to take. When the market ends, whoever was right
  scores, and "You and friends" in your account keeps the tally. Links hold a
  first name, a market and a side, never an amount or a wallet.
- Your free daily calls are marked right or wrong once their market ends. Until
  now they stayed open: Polymarket leaves finished markets out of the lookup
  Pulse used.
- Going back from a market, the tab bar comes in together with the page. It
  used to be missing for half a second and then pop in.
- If you start a swipe back and let go, the tab bar no longer flashes over the
  Buy buttons.
- Going back from a game, the list shows the score you just saw, and catches up
  at once. It used to show an older one for up to 20 seconds.

## Build 50: 25 Dec, 17:55

**App**
- **The Pulse, a daily paper (new):** one short edition each morning on Home, up
  to six pages: the front page, markets, new questions, sport, what the market
  got wrong, and a front page from a future date you pick. It prints on the
  phone from Polymarket's data, stays the same all day and reads offline. Every
  story opens its market.

**Repo**
- Every screen now has a picture, dark and light, in `docs/SCREENS.md`. They're
  real screenshots, and one list and one command rebuild them all.
- New README, led by the app itself.
- The design boards are sorted into folders by topic, with an index.
- A new check fails if a guide links to something that isn't there, or a screen
  has no picture. It runs with the other tests.

## Build 49: 25 Dec, 15:56

**App**
- A crash report agreed to while another is being sent now goes out straight away.
  Before, it waited until Pulse was next opened.
- The crash question lines up at the largest text size.

**Repo**
- A shorter README with real screens, and separate guides for developing, design and
  releasing. Contribution rules, branch names and a pull request form.
- The main branch is `main` and day-to-day work goes to `develop`. The history was
  rewritten so every commit has one author; files and dates are unchanged.
- 23 unused views and types removed (about 1,300 lines). Design boards moved to
  `docs/design/`.

## Build 48: 25 Dec, 13:36

The crash test ran clean: 8.5 minutes of random browsing, 6.5 minutes of trading
and saving a card, on a simulator. The crash testers reported on earlier builds is
still not identified.

**Crashes**
- Every market page crashed as its chart arrived, in this build only: it came
  in with the faster charts and never reached TestFlight. Apple's Swift 6.4.2
  compiler breaks an async closure that returns a pair from a `do`/`catch`.
  The three places written that way are changed, and
  `Supporting/check_sources.py` now refuses it.
- Saving a share card, receipt or sticker to Photos: the permission text iOS
  requires was missing, so it never asked. It does now.
- One odd figure from a server (far too large, or not a number), a combo with
  an enormous payout, a huge withdrawal amount or a market listed twice could
  each close the app. None can now.
- A system callback from the vibration engine could arrive on the wrong
  thread and close the app.
- A new crash hunt uses the app at random and records crashes, freezes and
  memory (`ONLY=hunt`).

**Speed**
- The odds chart asks for all its lines at once, not one after another.
- Home downloads about half as much: games already have lists of their own.
- Dates are read without a formatter, which sorting a feed did hundreds of times.
- Rings and confetti stop redrawing once they finish.
- Large pictures and downloads keep less in memory.

**Crash reports**
- If Pulse stops unexpectedly, it asks on the next open whether to send a
  report. It holds the place in the code, the versions and the phone model:
  no name, account or wallet. Settings has a switch to always send them.

**Relay: reports and alerts** (live since 25 Dec, 12:48)
- Takes those reports, groups the same fault together, and sends an alert for
  a new one. Checks Polymarket and the website every five minutes, and alerts
  when one goes down or comes back.

**Relay** (live since 25 Dec, 12:30)
- Live matches have a request limit of their own, so people watching a match
  on one mobile network can't use up what a withdrawal needs.

**Market page**
- **Market page, lower half (redrawn):** below the chart is no longer grey
  lists. "What your money buys" shows the average price $20, $100, $1,000 or
  $10K really pays. "Latest trades" draws the last 100 as circles sized by
  money. "Who's holding" puts both sides back to back. The full order book and
  every trade are one tap away.
- **Dates:** a "by when" market shows its dates in order on a line, with the
  ones that have passed folded away.
- **Tiny prices:** a price under 1¢ or over 99¢ shows its tenth, so 0.3¢ no
  longer reads as 1¢.
- **Related markets:** a card's number now belongs to the date in its title.

## Build 47: 25 Dec, 11:56 ([#18](https://github.com/0xpranayyy/pulseapp/pull/18))

- **Wording:** plainer words where trades used jargon ("Now, at the best price"
  instead of "fill and kill"), and the same apostrophes everywhere.
- **Light mode:** small grey and green text is a shade darker, so it reads
  clearly on tinted cards.
- **Trade sheet:** the number keys now stand with the Buy button, so all twelve
  are on screen on every iPhone and at every text size. Before, the button
  covered most of them on the smallest one. The price is shown once, not three
  times.
- **Totals agree:** your account menu now counts Perps, like Portfolio does.
  Deleting an account warns about money in Perps too.
- **Odds that add up:** a line with two sides always totals 100%, on the welcome,
  Home, Live and the game page, and so do long and short on Perps.
- **Reads better:** question cards on Home no longer split a word into two
  colours, market titles keep their date, and open orders show two lines.
- **Offline:** one clear message, with no placeholders loading under it.
- **Sorting:** one tap picks an order and closes the sheet.
- **Welcome:** the logo, Skip and the story stay readable over bright pictures.
- **Largest text:** the order book, recent trades, the account menu and your
  stats no longer overlap. Market titles and open orders take a full line, so
  words don't break in half.
- **Linking an account:** switching between private key and recovery phrase is
  clean, without the two forms showing through each other.
- **Smallest iPhone:** sign-in fits with its terms on screen.
- **Smaller things:** a result of $0.00 is no longer green, an address shows its
  real last four, the position strip hides on Portfolio where it repeated, and
  switches and selected lines are stronger in light mode.

## Build 46: 25 Dec, 06:34 ([#17](https://github.com/0xpranayyy/pulseapp/pull/17))

- **Combos:** pick two or more results and get one bigger payout if every pick
  is right. Everything Polymarket takes in combos is there: winners, spreads,
  totals, player lines and exact scores for each game, plus world questions.
- What it pays shows on every side and adds up as you tap: "4.64x, $10 pays
  $46.40, +364%". It becomes exact once a trader's live price arrives.
- Picks that can't both happen are caught by Polymarket's own rule, and Pulse
  asks which one to keep.
- A spread's slider shows the sign on both ends ("+26.5").
- Every market's page has a combo button beside Buy that turns its prices into
  picks. Your combo follows you above the tab bar until you buy or clear it.
- One screen to change the amount, flip a pick, move its line or take it out.
  Hold to buy: Pulse buys at the price you saw or a better one, never a worse one.
- Held combos sit in Portfolio with their multiplier and return, each pick
  marked as it settles, a way to cash out early, and redeeming when it wins.
- The portfolio total now stays right for accounts that hold combos.
- **Perps:** a new tab on Home with all 89 of Polymarket's perps markets:
  crypto, stocks, companies before they list, indexes, commodities and AI chips.
  The most traded, today's movers and the newest come first. Sort by volume,
  gainers, fallers, newest, leverage or name, or search.
- Going long or short shows the risk before the button: how far the price can
  move before a forced close, what a 5% move earns or costs, and the most you
  can lose. It starts at 2× with a stop loss on, never the market's highest.
- The stop waits at Polymarket, so it works with Pulse closed. If Polymarket
  doesn't take it, Pulse says so at once and asks you to set it.
- An open position is watched live: profit, how much room is left, and buttons
  to move the stop, add money or close. The riskiest one rides above the tab
  bar, and a banner drops down on any screen when one gets close to closing.
- An order fills in full within 0.5% of the price you saw, or not at all. If the
  connection drops, Pulse checks what happened and never sends it twice.
- Every perps order carries Pulse's builder account, so Pulse earns its fee:
  0.1% of the position's size, shown beside Polymarket's before you open and
  counted in the fee to close. You agree to it once. If the fee ever causes a refusal, closing goes ahead without it.
- Portfolio's total counts the money in Perps, shown as its own part of the bar.
- Perps keeps its own balance. Money moves in from your wallet and back to it.
- **Withdrawals:** if the connection drops before the answer arrives, Pulse now
  says to check your balance first, instead of saying the money hasn't moved.

## Website: 25 Dec, with [#17](https://github.com/0xpranayyy/pulseapp/pull/17)

- The Privacy page explains the relay's request logs, and the Fees page covers
  perps. The homepage still shows no fees.

## Relay: 25 Dec, 05:30

- The relay now lets people move money from their wallet into Perps. It only
  accepts pUSD, only through Polymarket's own Perps deposit contract, and only
  into the sender's own Perps account.

## Build 45: 24 Dec, 17:40 ([#16](https://github.com/0xpranayyy/pulseapp/pull/16))

- **Home starts with the matches.** One big card at a time, split between the two
  teams' colours exactly at the odds: games in play first, then the biggest to
  come. Scroll past them and the live match stays in a slim line at the top.
- **New tabs on Home:** Popular, New (with when each market was added), Live
  (every game, by sport), Sports (tonight and tomorrow, in your time) and Crypto
  (15-minute up or down, and this month's Bitcoin prices), then the topics.
- **Most traded today** now includes the busiest markets, which Home used to
  leave out. Today's call sits below it.
- **Website:** rebuilt, with a market desk, live matches and a practice trade
  ([#15](https://github.com/0xpranayyy/pulseapp/pull/15)).
- **Legal links** in the app open on www.pulseswipe.online ([#14](https://github.com/0xpranayyy/pulseapp/pull/14)).

## Build 44: 24 Dec, 16:16 ([#13](https://github.com/0xpranayyy/pulseapp/pull/13))

- **Fixed: black team logos** disappeared on Home, Live and market pages in dark
  mode. They are now drawn in white; coloured logos and flags don't change.

## Build 43: 24 Dec, 15:38 ([#12](https://github.com/0xpranayyy/pulseapp/pull/12))

- **Search is its own round button** beside the tab bar. iOS 27 changed how this
  is asked for, so in build 42 it stayed in the row.
- **Largest text size:** the Home header no longer cuts off your balance, and
  "chance of Yes" sits under the big number on market pages instead of breaking
  mid-word.
- Behind the scenes: a read-only Codemagic check that reports TestFlight status.

## Build 42: 24 Dec, 12:29 ([#11](https://github.com/0xpranayyy/pulseapp/pull/11))

- **Tab bar:** a strip above it shows a position you hold, with its price and
  profit. Market pages have a back button beside the Buy buttons.
- **Legal page:** links to Terms, Privacy, Risks, Fees, regions and Licences.

## Build 41: 24 Dec, 09:29 ([#10](https://github.com/0xpranayyy/pulseapp/pull/10))

- **Charts with several outcomes:** a light glow under the leader replaces the
  heavy lilac block.

## Build 40: 24 Dec, 08:40 ([#9](https://github.com/0xpranayyy/pulseapp/pull/9))

- **Pip, the mascot,** in empty and error screens, onboarding and trade results.
  Settings has a "Show Pip" switch.
- **Today's call:** one free Yes or No call a day on a real market, with a streak.
- **Goals and stickers:** 16 goals, foil packs to tear open, and a yearly recap.
  No goal rewards deposits, number of trades or volume.
- **Market page:** the glow takes its colours from the market's picture. New range
  picker, outcome rows with chance bars, and softer Yes and No buttons.
- **Welcome:** shows the market's real picture, sharp and full width.
- **Fixed:** share counts cut off in Portfolio; the Polymarket account row in
  Settings opened the wrong page.

## Build 39: 23 Dec ([#8](https://github.com/0xpranayyy/pulseapp/pull/8))

- **Calmer design** on Home, Search, Watchlist, Live, Portfolio, Activity, Settings
  and sign-in. Home leads with live games, then trending.
- **Onboarding** is dark throughout and uses today's real markets.
- **Trade sheet:** Pulse's own number keypad for market orders.
- **Offline and errors:** a line says how old the prices are; an empty Portfolio
  offers a next step.
- **Money:** Share address on Add money, and a clearer withdrawal review.

## Build 38: 23 Dec ([#6](https://github.com/0xpranayyy/pulseapp/pull/6) and [#7](https://github.com/0xpranayyy/pulseapp/pull/7))

- **Trade sheet:** plain wording, what you'd win shown first, and an instant quote
  that refreshes before the order is sent.
- **Story welcome:** the first screen plays today's real moments.
- **Market page:** the market's picture glows behind the header.

## Build 37: 23 Dec ([#6](https://github.com/0xpranayyy/pulseapp/pull/6))

- **Trade receipt redesigned:** printer slot, clearer heading, even spacing, and a
  layout that holds at the largest text size.

## Build 36: 23 Dec ([#5](https://github.com/0xpranayyy/pulseapp/pull/5))

- **Opening animation:** the mark searches for its price, then opens into Home.
- **Live scenes** on big football, basketball, tennis, American football and hockey
  games. Hockey, basketball and American football can show real plays.
- **Smoother changes** between loading, errors and content.

## Build 35: 23 Dec ([#4](https://github.com/0xpranayyy/pulseapp/pull/4))

- **Fixed: small positions couldn't be sold.** A market sale now needs $1 of value,
  not 5 shares.
- **Portfolio** rebuilt around one total.
- **Share card** redesigned as a paper ticket.

## Build 34: 22 Dec ([#2](https://github.com/0xpranayyy/pulseapp/pull/2), [#3](https://github.com/0xpranayyy/pulseapp/pull/3))

- **Delete account** in Settings, which App Review requires.
- **Region check** before trading. Blocked regions can still browse, withdraw and
  redeem.
- **Automatic redemption** controls, off unless you turn them on.
- The Codex branches were merged.

## Builds 28 to 33: 22 Dec

- **Fixed: orders rejected with error 400.** Pulse explains rejections, refreshes the
  exchange's balance and repairs approvals.
- **Fixed: a crash** that testers hit in TestFlight.
- **Printed trade receipts** with a printer sound, and a full withdrawal receipt.
- **Security:** the relay only approves Pulse's own contracts and limits the wallets
  it pays gas for; error details stay out of logs.
- **Also:** football side markets, watchlist undo, iPad and wide-screen layouts.

## Builds 21 to 27: 19 to 21 Dec

- **Sign-in** moved to the current Privy app, with Apple, Google and email on.
- **Fixed:** cash and open orders missing from linked Polymarket accounts.
- **Account pictures:** your Polymarket photo, or a Pulse pattern.
- **Accurate trading:** live order book rules and dollar precision on market buys.
- **Clear errors** for each kind of problem, after an audit of every screen.

## Build 20 and earlier: to 19 Dec

- **Existing Polymarket accounts** can be linked by private key or recovery phrase.
- **Live prices** from Polymarket's order book across the app, and category tabs in
  Search.
- **Activity** opens on open orders. Portfolio has Deposit and Withdraw.
- **First redesign:** the Allo typeface, Liquid Glass, haptics and the Pulse mark.
- **Every order** carries Pulse's builder code; an order without it is refused.
- **Fixed:** the price chart, after Polymarket retired its old data source.

## Website

- **24 Dec:** a new home page built on a live market price, plus Support, Delete your
  account, Security, Risks, Fees, regions, Terms, Privacy and Licences. Live at
  https://www.pulseswipe.online.

## Design only, not built

- **Desktop web version:** eleven preview screens in `docs/desktop-*.jpg`.
