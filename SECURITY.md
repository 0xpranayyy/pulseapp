# How Pulse handles keys

The question every user asks first: is my account safe? This file answers
it, and names the code that makes each answer true. The in-app page
(`Pulse/Features/Auth/KeySafetyView.swift`) says the same things in plain
words. If you change one, change the other.

## Two ways to trade, one way in

Everyone signs in with email, Apple or Google through Privy (`PrivyAuth`).
Then either:

- **A new Pulse wallet.** Privy's embedded wallet owns a Deposit Wallet
  that Pulse sets up gas-free. There is nothing to paste, write down or
  lose: signing in again on a new phone brings the same wallet back.
- **A linked Polymarket account.** Someone who already trades on
  polymarket.com exports the account's private key there and pastes it into
  Pulse once (`LinkAccountView`, `SessionStore.inspectKey` /
  `linkAccount`). Pulse looks up the account the key owns, shows it, and
  links only after the user confirms it's theirs. The link is tied to the
  Privy user that made it (`LinkedAccountRecord.pulseUser`): signing in as
  someone else never picks it up.

- **A linked wallet-app account, by recovery phrase.** Someone whose
  Polymarket account belongs to a wallet app (MetaMask, Rainbow…) can enter
  that app's recovery phrase instead (`SessionStore.inspectPhrase` /
  `linkPhraseAccount`, `Mnemonic` in PulseCore). Pulse checks every word
  against the official BIP-39 list and the phrase's checksum, derives the
  seed (PBKDF2-HMAC-SHA512, 2048 rounds, optional passphrase) on a
  background task, walks the first ten accounts of `m/44'/60'/0'/0/n`, and
  looks up which own a Polymarket wallet. The user picks and confirms one;
  **only that account's private key is kept**, vaulted exactly like a
  pasted key. The phrase and seed are never stored, logged or sent: the
  seed and every derived key are overwritten in memory as soon as they've
  been used, the other accounts' keys are dropped, and the phrase is wiped
  from the screen the moment the lookup finishes.

There is no wallet-app connection.

## Where each key lives

| Key | What it does | Where it lives |
|---|---|---|
| Owner key | Owns the Deposit Wallet: sets it up, approves trading, authorizes and revokes the session key, signs withdrawals and redemptions | Privy's embedded wallet. Pulse never sees it; it asks Privy to sign a digest (`PrivySigner`). |
| Session key | Signs orders only: CLOB scope, can't withdraw, expires after 4,315 hours (~180 days) (`SessionKeys`) | Generated on the phone, sealed to the Secure Enclave, stored in the Keychain (`SessionStore`, `SessionKeyStore`). |
| Linked owner key | Owns a linked Polymarket account. Deposit Wallet accounts: authorizes the session key, signs withdrawals and redemptions. Older Proxy and Safe accounts: signs every order | Sealed to the Secure Enclave, then stored in a Keychain item that needs Face ID for the current enrolment on every read (`OwnerKeyVault`, `VaultKeySigner`). Deleted on unlink and sign-out. |
| Exchange API credentials | Authenticate requests to the CLOB for the session key (or the owner, as a fallback) | Keychain, device-only. |

The owner authorizes the session key during setup, without a prompt, and
authorizes a new one before the old one expires. If authorization fails,
the owner signs orders itself and the next launch tries again.

### Handling the pasted key or phrase

- The field is a `SecureField` with autocorrection off, so the keyboard
  doesn't learn it, and it's marked privacy-sensitive.
- Pasting clears the clipboard. The key is wiped from memory when the
  screen closes, after linking, and when the app goes to the background.
- The screen is covered while it's being recorded or mirrored and in the
  app switcher.
- The key is checked against the address the user confirmed before it's
  stored, and it's never sent anywhere: only its public address is looked
  up.
- Recovery phrase words are typed into a numbered grid with autocorrection
  and predictions off. Completions come from the BIP-39 list inside Pulse,
  never the keyboard, so the keyboard never learns the phrase. Words are
  masked unless their cell has focus or "Hold to show" is pressed (a
  glance, never a toggle left on). A phrase pasted or typed into the key
  field is moved to the grid instead of being treated as a key.
- Word-list and checksum checks run on the phone; a phrase with a typo is
  never turned into keys. The BIP-39 list is embedded verbatim and a test
  pins its SHA-256; derivation is tested against the official vectors and
  a known wallet-app address.

### The locks on stored keys

1. **Secure Enclave sealing** (`EnclaveSecretSealer`, `KeyEnvelope`).
   - The Enclave holds a P-256 key-agreement key that never leaves it.
   - Each stored key is encrypted to it: ephemeral ECDH, then HKDF-SHA256,
     then AES-256-GCM.
   - A copy of the Keychain alone (backup, forensic image, jailbreak dump)
     yields only ciphertext.
   - Devices without an Enclave (the Simulator) fall back to Keychain
     protection, and log it.
2. **Keychain attributes.** Everything is `…ThisDeviceOnly`: excluded from
   backups and never migrated to another device.
3. **Face ID for withdrawals, always** (`SessionStore.withdraw`), whatever
   the trade setting. For a linked account the Face ID check is the vault
   read itself (`.biometryCurrentSet`); enrolling a new face locks the key
   away for good, and the user links again.
4. **Optional Face ID per trade.** "Confirm trades with Face ID" (Profile,
   off by default) requires Face ID, Touch ID or the passcode before any
   order is signed (`SessionStore.signingContext`).

## What leaves the phone

Only addresses, signatures and the Privy access token:
- The Pulse relay gets the Privy access token (to prove the caller is a
  signed-in Pulse user), the Deposit Wallet's address, the session key's
  address and the owner's signatures.
- The CLOB gets signed orders.

Private keys are never sent to anyone, including Pulse's own relay server.
Signed requests (orders, balances, relay calls) use an ephemeral session
with no cache and no cookies (`NetworkCache.privateSession`), so an
account's private data is never written to the disk cache that market
artwork and lists use.
`KeySafetyTests.testSessionAuthorizationNeverSendsPrivateKeys` runs a real
session-key authorization through a capturing network stub and fails if
either private key appears in any request.

The **Builder API credentials** live only in the relay worker's secrets
(`server/pulse-relay`), never in the app or the repository.

## The relay

The relay pays gas on users' behalf, so it's built to pay only for Pulse's
own users doing Pulse's own actions (`server/pulse-relay/src/index.ts`):

- **Sign-in first.** Every relayer route needs a valid Privy access token
  for this app (issuer, audience and ES256 pinned). It's checked before the
  request body is read, so anonymous callers can't make it do any work.
- **Six routes,** each with one method. Anything else is a 404.
- **Bodies are capped** at 32 KB and must parse as the expected shape.
- **Batches are allowlisted** (`ALLOWED_CALLS`): every call must be one of
  pUSD `approve` or `transfer`, `setApprovalForAll` on Conditional Tokens or
  the position manager, or `redeemPositions` on a collateral adapter, with
  no POL sent, at most 24 calls. Deploys and batches must go through the
  Deposit Wallet factory.
- **Session keys** must be CLOB-scope only and expire within 181 days.
- **Rate limit:** 20 writes a minute per user, through Cloudflare's rate
  limiter and a per-instance window.
- **Write requests drop the query string,** idempotency keys are
  format-checked, and every response is `Cache-Control: no-store` and
  `nosniff`.

`server/pulse-relay/test/relay.test.ts` covers each rule.

## Security review, December 2026

Reviewed with the method of Cloudflare's security-audit skill (focused
review of the relay and the app's key, linking, Keychain and network code;
no code executed against live services). Found and fixed:

| Finding | Impact | Fix |
|---|---|---|
| Relay read the full POST body before checking sign-in, with no size limit | Anonymous callers could make the worker read and buffer large bodies | Sign-in checked first; 32 KB cap from `Content-Length` and after reading |
| Relay forwarded any calls in a Deposit Wallet batch | Any signed-in user could have the builder account pay gas for arbitrary calls from their own wallet | Target and function allowlist, no value, 24-call cap |
| Access-token algorithm not pinned | Defence in depth against algorithm confusion | `algorithms: ['ES256']` |
| Query strings forwarded on writes, idempotency key unchecked | Unvalidated input reaching the relayer under builder credentials | Writes drop the query; keys must match `[A-Za-z0-9_-]{1,128}` |
| Signed requests used the shared disk cache | Orders and balances could be written to the app's cache folder | Ephemeral, cache-free session for signed requests |

Not changed, by design: anyone with a Privy login can create one Deposit
Wallet through the relay (that's sign-up); the rate limiter bounds it.

## Guards in the build

`Supporting/check_sources.py` has a "secrets in logs" check. It fails if any
`print`/`log`/`NSLog` line mentions a private key, secret, passphrase or
recovery phrase.

## Limits, stated plainly

- A compromised or jailbroken phone can't be fully trusted by any app.
- Anyone who can sign in to the user's email, Apple or Google account can
  sign in to Pulse.
- A linked key is the account's full owner key. It's as safe as the
  phone's Secure Enclave and the user's Face ID, which is why every read
  asks for Face ID and nothing else can open it.
- A session key can't withdraw, but it can trade. If it is stolen while
  valid, it could place bad trades. Sealing, revocation on sign-out
  (`SessionStore.signOut`) and the optional Face ID setting exist for that
  reason.

## Operator checklist

- Rotate the Privy app secret that was shared during development. It is a
  server credential and was never used by the app.
- Keep Builder API credentials only in the relay's secrets.
- Report security issues privately, to support@pulseswipe.online, rather
  than in a public issue.

## Balance reads

Cash is read from Polygon with a plain `balanceOf` call to public nodes
(`polygon-bor-rpc.publicnode.com`, then `polygon.drpc.org`): no key, no
signature, nothing stored. The node sees which public wallet address is
asked about, which is already public on-chain. The exchange's own figure
is the fallback (`ChainBalances.swift`, `SessionStore.refreshBalances`).

## Audit, December 2026

Checked and fixed in this pass:

- **Secrets in logs.** A reply Pulse couldn't parse used to carry its first
  300 characters into the error, and errors are logged. If that reply was the
  CLOB credential response, its API secret and passphrase would have reached
  the device log. Errors now name only the type and the failing field
  (`HTTPClient.decodingSummary`), never a value.
- **Withdrawals to contracts.** Sending pUSD to the pUSD token, USDC, an
  exchange or any other Polymarket contract is refused: those are not wallets
  and funds sent there are lost (`PolymarketContracts.nonWallets`).
- **Relay floods.** Every request is now limited per IP *before* the Privy
  token is checked (240 a minute), reads are limited per user (120 a minute)
  alongside the existing write limit (20 a minute), and the per-instance
  counters stay bounded.

Checked and already sound: keys bound to this device and the Secure Enclave,
the linked owner key behind the current Face ID enrolment, screenshot and
stress-data hooks compiled out of Release, hot reload simulator-only, no
`print` or secret in `UserDefaults`, withdraw address checks (format,
checksum, zero address, own wallet) with a full-address review and Face ID,
the relay's route and call allowlists, ES256-pinned Privy tokens, and the
builder code required on every order.


## End-to-end review, 22 December 2026

Found and fixed:

- **Approvals to any address.** The relay allowed `approve` and
  `setApprovalForAll` on Pulse's tokens but did not check who was being
  approved, so a signed-in user could have the builder account pay gas for an
  approval to any address. Each token now accepts only the spenders and
  operators Pulse itself sets (`ALLOWED_APPROVEES` in the relay, mirroring
  `TradingApprovals.requirements`), with the address word checked for dirty
  high bytes. Deployed; covered by relay tests.
- **Error details in the device log.** Eleven log lines wrote full error
  descriptions, and two wrote wallet addresses, as public. They now keep only
  the error's type public; details and addresses are private.
- **Crash on malformed outcomes.** Screens read a market's first and second
  outcome names directly. A market with no outcome names, or one, now falls
  back to Yes and No for the missing side (`Market.outcomeLabels`, tested).

Checked and sound: all 9 live checks against Polymarket (including that the
builder code is enabled), 298 offline tests, keychain items device-only and
never synced, no deep-link handler, no plain-HTTP exceptions, withdraw address
rules, fill-and-kill market orders with a slippage cap, refresh loops tied to
their screen, and sound and haptics off the main thread.

Open, for the operator:

- **Closed the same day: wallets per account.** The relay now records each
  wallet a signed-in user acts for (the owner on a submit, the wallet on a
  session-key change) in Cloudflare KV, and refuses a seventh
  (`claimWallet`, `MAX_WALLETS_PER_USER`). A Pulse account uses two, a linked
  Polymarket account two more. Checking Privy's records instead would have
  broken linked accounts, whose owner keys Privy never sees. A KV outage lets
  writes through, so withdrawals keep working; the rate limits still apply.
- **Rotate the credentials pasted in chat:** the Builder API key, secret and
  passphrase, and the Privy app secret.
