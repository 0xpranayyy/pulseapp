# How Pulse handles keys

The question every user asks first: is my private key or recovery phrase
safe? This file answers it, and names the code that makes each answer true.
The in-app page (`Pulse/Features/Auth/KeySafetyView.swift`) says the same
things in plain words. If you change one, change the other.

## Recovery phrases

Pulse never asks for a recovery phrase and refuses one if it is pasted. Any
input of 12 or more words is rejected before anything is derived from it
(`SessionStore.looksLikeRecoveryPhrase`, `ImportError.recoveryPhrase`). A
recovery phrase controls every account and chain it created; no trading app
needs it.

## Where each kind of key lives

| Account | Key | Where it lives | What Pulse keeps |
|---|---|---|---|
| Pulse wallet (email, Google, Apple) | Privy embedded wallet | Privy | Nothing. Pulse asks Privy to sign (`PrivyAuth`, `PrivySigner`). |
| Existing Polymarket account, current type (Deposit Wallet) | The owner key the user pasted | Used once, in memory, then dropped | A **session key**: trade-only, CLOB scope, can't withdraw, expires after 4,315 hours (~180 days) (`SessionKeys`), sealed to the Secure Enclave. |
| Existing Polymarket account, older type (Proxy or Safe) | The owner key the user pasted | `OwnerKeyVault` | The owner key, sealed to the Secure Enclave, inside a Keychain item that needs Face ID on every read. |
| Existing account via a wallet app | Stays in the wallet app (WalletConnect) | The wallet app | Optionally a session key, as above. |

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
   backups and never migrated to another device. The legacy owner key also
   needs a passcode set and `.biometryCurrentSet`; re-enrolling Face ID locks
   it away for good, and the app explains that.
3. **Optional Face ID per trade.** "Confirm trades with Face ID" (Profile,
   off by default) requires Face ID, Touch ID or the passcode before any
   order is signed (`SessionStore.signingContext`).

## What leaves the phone

Only addresses and signatures:
- Gamma gets the owner address for the profile lookup.
- The relayer gets the session key's address and the owner's signature.
- The CLOB gets signed orders.

Private keys are never sent to anyone, including Pulse's own relay server.
`KeySafetyTests.testSessionAuthorizationNeverSendsPrivateKeys` runs a real
session-key authorization through a capturing network stub and fails if
either private key appears in any request.

The **Builder API credentials** live only in the relay worker's secrets
(`server/pulse-relay`), never in the app or the repository.

## Handling the pasted key

`ImportAccountView`:
- the field is `privacySensitive`
- the clipboard is cleared after paste
- the screen is covered in the app switcher and while it is being recorded
  or mirrored
- the field is cleared when the app goes to the background and when the
  screen closes
- Pulse shows whose account the key opens (name, avatar, wallet) before
  doing anything with it

Swift strings cannot be reliably zeroed in memory. So the defence is a short
lifetime and no copies: the key is passed once to `SessionStore` and never
stored for current accounts.

## Guards in the build

`Supporting/check_sources.py` has a "secrets in logs" check. It fails if any
`print`/`log`/`NSLog` line mentions a private key, secret, passphrase or
recovery phrase.

## Limits, stated plainly

- A compromised or jailbroken phone can't be fully trusted by any app.
- A session key can't withdraw, but it can trade. If it is stolen while
  valid, it could place bad trades. Sealing and the optional Face ID setting
  exist for that reason.
- For a Deposit Wallet connected by pasted key, Pulse can't revoke the
  session key later, because it no longer holds the owner key. Signing out
  deletes the session key from the phone, after which it can no longer sign.
  Wallet-app accounts can revoke on-chain from Profile ("Turn off").
- Pulse can't recover lost keys.

## Operator checklist

- Rotate the Privy app secret that was shared during development. It is a
  server credential and was never used by the app.
- Keep Builder API credentials only in `wrangler secret`.
- Report security issues privately to the maintainers rather than in a
  public issue.
