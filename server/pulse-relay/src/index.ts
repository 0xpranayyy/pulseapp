/**
 * Pulse relay.
 *
 * Polymarket's relayer deploys Deposit Wallets and executes their approval
 * batches gas-free, but only for requests signed with Builder API
 * credentials. Those credentials are a server secret, so the Pulse app sends
 * these calls here instead: this worker checks the caller is a signed-in
 * Pulse user (a valid Privy access token), allows only the few operations the
 * app needs, adds the builder headers and forwards to the relayer.
 *
 * It never holds user keys and cannot move funds: a `WALLET` batch only
 * executes with the wallet owner's own signature, which the app produces on
 * the device.
 */
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { builderHeaders } from './hmac';

export interface Env {
  POLYMARKET_BUILDER_API_KEY: string;
  POLYMARKET_BUILDER_SECRET: string;
  POLYMARKET_BUILDER_PASSPHRASE: string;
  PRIVY_APP_ID: string;
  RELAYER_URL: string;
}

export const DEPOSIT_WALLET_FACTORY = '0x00000000000fb5c9adea0298d729a0cb3823cc07';

/** Relayer paths the app may call, and how. */
const ROUTES: Record<string, 'GET' | 'POST'> = {
  '/deployed': 'GET',
  '/v1/account/transactions/params': 'GET',
  '/transaction': 'GET',
  '/submit': 'POST',
  '/v1/session-signers/authorizations': 'POST',
  '/v1/session-signers/revocations': 'POST',
};

/** `/v1/account/transactions/{id}`, polled after session-key operations. */
const TRANSACTION_STATUS = /^\/v1\/account\/transactions\/[A-Za-z0-9-]{1,80}$/;

export function routeMethod(path: string): 'GET' | 'POST' | undefined {
  if (path !== '/v1/account/transactions/params' && TRANSACTION_STATUS.test(path)) return 'GET';
  return ROUTES[path];
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === '/health') return json({ ok: true });
    if (!url.pathname.startsWith('/relayer/')) return json({ error: 'not found' }, 404);

    const relayerPath = url.pathname.slice('/relayer'.length);
    const method = routeMethod(relayerPath);
    if (!method) return json({ error: 'not found' }, 404);
    if (request.method !== method) return json({ error: 'method not allowed' }, 405);

    if (!env.POLYMARKET_BUILDER_API_KEY || !env.POLYMARKET_BUILDER_SECRET || !env.POLYMARKET_BUILDER_PASSPHRASE) {
      return json({ error: 'relay is not configured' }, 503);
    }

    // Existing Polymarket users connecting their own account are not Privy
    // users, so session-key routes accept them unauthenticated: the relayer
    // only acts on a valid signature from the wallet's owner, and the body is
    // limited to the CLOB scope and the documented lifetime. Everything else
    // needs a signed-in Pulse user.
    //
    // The same holds for a `WALLET` batch (withdrawals, redemptions): it runs
    // only with the owner's signature over it. Deploying a wallet
    // (`WALLET-CREATE`) carries no owner signature, so it stays Pulse-only.
    const body = method === 'POST' ? await request.text() : undefined;
    const privyUser = await authenticate(request, env);
    if (!privyUser && !isOwnerSignedRoute(relayerPath) && !isOwnerSignedBatch(relayerPath, body)) {
      return json({ error: 'unauthorized' }, 401);
    }
    const user = privyUser ?? `ip:${request.headers.get('CF-Connecting-IP') ?? 'unknown'}`;

    if (body !== undefined) {
      const problem = relayerPath === '/submit' ? validateSubmit(body) : validateSessionSigner(relayerPath, body);
      if (problem) return json({ error: problem }, 400);
      if (!allow(user)) return json({ error: 'too many requests' }, 429);
    }

    const headers = await builderHeaders(
      {
        key: env.POLYMARKET_BUILDER_API_KEY,
        secret: env.POLYMARKET_BUILDER_SECRET,
        passphrase: env.POLYMARKET_BUILDER_PASSPHRASE,
      },
      method,
      relayerPath,
      body,
    );

    const idempotencyKey = request.headers.get('Idempotency-Key');
    const upstream = await fetch(`${env.RELAYER_URL}${relayerPath}${url.search}`, {
      method,
      headers: {
        ...headers,
        ...(body !== undefined && { 'Content-Type': 'application/json' }),
        ...(idempotencyKey && { 'Idempotency-Key': idempotencyKey }),
      },
      body,
    });

    return new Response(upstream.body, {
      status: upstream.status,
      headers: { 'Content-Type': upstream.headers.get('Content-Type') ?? 'application/json' },
    });
  },
};

// MARK: Auth

/** A `/submit` of a `WALLET` batch, which runs only with the owner's signature. */
export function isOwnerSignedBatch(path: string, body: string | undefined): boolean {
  if (path !== '/submit' || body === undefined) return false;
  try {
    const parsed = JSON.parse(body) as Record<string, unknown>;
    return parsed.type === 'WALLET' && typeof parsed.signature === 'string';
  } catch {
    return false;
  }
}

/** Routes whose effect depends on the wallet owner's own signature. */
export function isOwnerSignedRoute(path: string): boolean {
  return path === '/v1/session-signers/authorizations'
    || path === '/v1/session-signers/revocations'
    || path === '/v1/account/transactions/params'
    || (path.startsWith('/v1/account/transactions/') && TRANSACTION_STATUS.test(path));
}

let jwks: ReturnType<typeof createRemoteJWKSet> | undefined;

/** Returns the Privy user id when the bearer token is a valid access token for this app. */
async function authenticate(request: Request, env: Env): Promise<string | undefined> {
  const header = request.headers.get('Authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return undefined;

  jwks ??= createRemoteJWKSet(
    new URL(`https://auth.privy.io/api/v1/apps/${env.PRIVY_APP_ID}/jwks.json`),
  );
  try {
    const { payload } = await jwtVerify(token, jwks, { issuer: 'privy.io', audience: env.PRIVY_APP_ID });
    return typeof payload.sub === 'string' ? payload.sub : undefined;
  } catch {
    return undefined;
  }
}

// MARK: Validation

/**
 * Only Deposit Wallet deployment and Deposit Wallet batches, both addressed
 * to the Deposit Wallet factory. Anything else the builder key could sign is
 * refused, so a leaked app token cannot use this relay for other actions.
 */
export function validateSubmit(body: string): string | undefined {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return 'body must be JSON';
  }
  if (typeof parsed !== 'object' || parsed === null) return 'body must be an object';
  const request = parsed as Record<string, unknown>;

  if (request.type !== 'WALLET-CREATE' && request.type !== 'WALLET') return 'unsupported transaction type';
  if (typeof request.to !== 'string' || request.to.toLowerCase() !== DEPOSIT_WALLET_FACTORY) {
    return 'transactions must target the Deposit Wallet factory';
  }
  if (typeof request.from !== 'string' || !/^0x[0-9a-fA-F]{40}$/.test(request.from)) return 'invalid from address';
  if (request.type === 'WALLET') {
    const params = request.depositWalletParams as Record<string, unknown> | undefined;
    if (!params || !Array.isArray(params.calls) || params.calls.length === 0) return 'missing batch calls';
    if (typeof request.signature !== 'string') return 'missing owner signature';
  }
  return undefined;
}

/**
 * Session-key authorization and revocation. The owner's signature over the
 * batch is what the wallet checks; here only the shape and limits Pulse uses
 * are enforced: CLOB scope only, and the documented ~180-day lifetime.
 */
export function validateSessionSigner(path: string, body: string, now: number = Date.now()): string | undefined {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return 'body must be JSON';
  }
  if (typeof parsed !== 'object' || parsed === null) return 'body must be an object';
  const request = parsed as Record<string, unknown>;
  const isAddress = (v: unknown) => typeof v === 'string' && /^0x[0-9a-fA-F]{40}$/.test(v);

  if (!isAddress(request.walletAddress) || !isAddress(request.sessionSignerAddress)) return 'invalid addresses';
  if (typeof request.signature !== 'string' || !/^0x[0-9a-fA-F]+$/.test(request.signature)) return 'missing owner signature';
  if (typeof request.nonce !== 'string' || typeof request.deadline !== 'string') return 'missing nonce or deadline';

  if (path === '/v1/session-signers/authorizations') {
    if (!Array.isArray(request.scopes) || request.scopes.length === 0 || request.scopes.some((s) => s !== 'CLOB')) {
      return 'only the CLOB scope is allowed';
    }
    const validUntil = Number(request.validUntil);
    const maxUntil = Math.floor(now / 1000) + 181 * 24 * 60 * 60;
    if (!Number.isInteger(validUntil) || validUntil <= Math.floor(now / 1000) || validUntil > maxUntil) {
      return 'validUntil must be within 181 days';
    }
  }
  return undefined;
}

// MARK: Rate limit

/**
 * Best effort, per worker instance: at most 20 writes a minute per user.
 * Enough for wallet setup (a deploy and one approval batch); a determined
 * abuser across instances would need Cloudflare's rate-limiting rules.
 */
const recent = new Map<string, number[]>();

export function allow(user: string, now: number = Date.now()): boolean {
  const windowStart = now - 60_000;
  const hits = (recent.get(user) ?? []).filter((t) => t > windowStart);
  if (hits.length >= 20) {
    recent.set(user, hits);
    return false;
  }
  hits.push(now);
  recent.set(user, hits);
  return true;
}

function json(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), { status, headers: { 'Content-Type': 'application/json' } });
}
