# How Pulse handles keys

The question every user asks first: is my account safe? This file answers
it, and names the code that makes each answer true. The in-app page
(`Pulse/Features/Auth/KeySafetyView.swift`) says the same things in plain
words. If you change one, change the other.

## One way in

Pulse is social login only: email, Apple or Google through Privy
(`PrivyAuth`). There is no private-key import, no wallet app connection and
no recovery phrase, so there is nothing for a user to paste, write down or
lose. Signing in again with the same account on a new phone brings the same
wallet back.

## Where each key lives

| Key | What it does | Where it lives |
|---|---|---|
| Owner key | Owns the Deposit Wallet: sets it up, approves trading, authorizes and revokes the session key, signs withdrawals and redemptions | Privy's embedded wallet. Pulse never sees it; it asks Privy to sign a digest (`PrivySigner`). |
| Session key | Signs orders only: CLOB scope, can't withdraw, expires after 4,315 hours (~180 days) (`SessionKeys`) | Generated on the phone, sealed to the Secure Enclave, stored in the Keychain (`SessionStore`, `SessionKeyStore`). |
| Exchange API credentials | Authenticate requests to the CLOB for the session key (or the owner, as a fallback) | Keychain, device-only. |

The owner authorizes the session key during setup, without a prompt, and
authorizes a new one before the old one expires. If authorization fails,
the owner signs orders itself and the next launch tries again.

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
   the trade setting.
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
`KeySafetyTests.testSessionAuthorizationNeverSendsPrivateKeys` runs a real
session-key authorization through a capturing network stub and fails if
either private key appears in any request.

The **Builder API credentials** live only in the relay worker's secrets
(`server/pulse-relay`), never in the app or the repository. The relay
refuses every request without a valid Privy access token for this app.

## Guards in the build

`Supporting/check_sources.py` has a "secrets in logs" check. It fails if any
`print`/`log`/`NSLog` line mentions a private key, secret, passphrase or
recovery phrase.

## Limits, stated plainly

- A compromised or jailbroken phone can't be fully trusted by any app.
- Anyone who can sign in to the user's email, Apple or Google account can
  sign in to Pulse.
- A session key can't withdraw, but it can trade. If it is stolen while
  valid, it could place bad trades. Sealing, revocation on sign-out
  (`SessionStore.signOut`) and the optional Face ID setting exist for that
  reason.

## Operator checklist

- Rotate the Privy app secret that was shared during development. It is a
  server credential and was never used by the app.
- Keep Builder API credentials only in the relay's secrets.
- Report security issues privately to the maintainers rather than in a
  public issue.
