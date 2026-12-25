# Reply to App Review: Guideline 2.1, Information Needed

Paste the "Reply" section into Resolution Center in App Store Connect, and
the same text into App Review Information → Notes. Fill in the two
`[brackets]` first. The checklist at the bottom has to be done before you
reply.

---

## Reply

Hello, and thank you for reviewing Pulse.

**1. Screen recording**

Attached: a recording on an iPhone running iOS 26. It starts at launch and
shows: browsing markets, a market's chart and order book, signing in (Sign
in with Apple), the automatic wallet setup, the trade screen, Portfolio and
Activity, Settings, and deleting the account (Settings → Delete account).

Pulse has no user-generated content and no paid content or In-App
Purchases.

**2. Purpose and audience**

Pulse is an independent iPhone app for following and trading on
Polymarket's prediction markets. It is not affiliated with Polymarket. It
shows each market's live odds, price history and order book in a fast,
native app. Signed-in users can place orders on Polymarket from the app,
and track their positions and history.

It is for adults (18+) who follow events in politics, sports, economics
and culture, and want a clear, native way to see what the market expects
and act on it. Browsing needs no account.

**3. How to use it**

- Browse: open the app. Home, Search and market pages need no account.
- Sign in: Settings → Sign in, or tap Buy on any market. Pulse supports
  Sign in with Apple, Google and email. After sign-in Pulse creates a
  wallet for the account automatically; there is no seed phrase.
- Demo account (email with a fixed code):
  - Email: `[test email from Privy]`
  - Code: `[test code from Privy]`
- Trading: Pulse checks Polymarket's location service before offering
  orders. Polymarket does not accept orders from the United States, so
  reviewers in the US will see "Trading isn't available here" on the trade
  screen. Everything else works there: browsing, Portfolio, Activity,
  Settings and account deletion. Placing an order also needs pUSD in the
  account's wallet, sent on the Polygon network.
- Delete account: Settings → Delete account. Type DELETE and confirm with
  Face ID. The login and the wallet created for it are deleted.

**4. External services**

- **Polymarket** (`gamma-api`, `clob`, `data-api`, `polymarket.com`
  location check, and the WebSocket price feed): market data, order book,
  order placement, positions and history.
- **Privy** (privy.io): sign-in (Apple, Google, email) and the wallet
  created for each account.
- **Pulse relay**, a Cloudflare Worker we operate: submits wallet setup and
  withdrawals to Polymarket's relayer, which pays network fees, and handles
  account deletion. It also receives crash reports, only when a person
  chooses to send one; they hold no name, account or wallet.
- **Polygon network nodes** (publicnode.com, drpc.org): read the wallet's
  balance.
- **Polygonscan**: links to transaction receipts.
- No AI services, analytics or advertising SDKs.

**5. Regional differences**

Browsing works the same everywhere. Trading is only offered where
Polymarket accepts orders. Pulse asks Polymarket's location service
(`polymarket.com/api/geoblock`) before offering an order, and Polymarket
checks every order again. In blocked regions, including the United
States, the app explains this and doesn't offer orders. Withdrawing and
redeeming stay available. `[If you restricted availability in App Store
Connect, add: "The app is offered only in countries where Polymarket
accepts orders."]`

**6. Regulated activity**

Pulse is a non-custodial interface:
- It doesn't hold user funds or run an exchange. Orders are signed on the
  device and executed by Polymarket.
- Each user's funds are in a wallet controlled by that user.
- Pulse is registered in Polymarket's Builder program, which is how
  third-party apps place orders on Polymarket.
- `[Attach or describe any licence or legal opinion you hold. See the note
  below before you send this section.]`

**7. In-App Purchase**

None. Pulse sells nothing. Users fund trading by sending pUSD to their
own wallet on the Polygon network, outside the app.

---

## Before you reply (checklist)

1. **Let me deploy the relay.** It has the new account-deletion endpoint
   and the merged redemption rules. My deployment was blocked by a
   permission check, so it's waiting on you.
2. **Add the Privy app secret to the relay.** Rotate it first, because the
   old one was pasted in chat. Cloudflare → Workers & Pages → pulse-relay →
   Settings → Variables and Secrets → add `PRIVY_APP_SECRET` (type
   Secret). Until it's there, Delete account says "email support" instead
   of deleting, and Apple will treat that as no deletion.
3. **Turn on Privy's test account.** In the Privy dashboard, enable test
   accounts for the `pulseapp` app. Put its email and code in the reply
   and in App Review Information → Sign-in information.
4. **Install the new TestFlight build** with these changes on your iPhone
   (iOS 26), and record the flow above with Control Center → Screen
   Recording.
5. **Optional, recommended:** in App Store Connect → Pricing and
   Availability, remove the countries where Polymarket doesn't accept
   orders (the United States, the United Kingdom, France and others; see
   Polymarket's list).

## Note on item 6

This is the item most likely to decide the review. Apple's guidelines say:
- real-money gaming apps (5.3.3) must come from an operator licensed in
  each place they run;
- apps that facilitate crypto transactions (3.1.5) must be offered only
  where they hold "appropriate licensing and permissions".

Apple may treat a prediction-market front end as either. Describing Pulse
as a non-custodial interface is accurate, but it may not be enough for
Apple. If you don't hold a licence, don't claim one. If Apple pushes back,
the usual paths are:
- to ship only where no licence is needed;
- to publish under an entity that holds one;
- to get a written opinion from a lawyer on whether Pulse needs one.
