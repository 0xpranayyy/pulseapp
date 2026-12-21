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
  /** Cloudflare rate-limiting binding (`[[ratelimits]]` in wrangler.toml). Optional in tests. */
  WRITES?: RateLimiter;
  /** Reads (status polls) per signed-in user. */
  READS?: RateLimiter;
  /** Requests per IP before the token is checked, so floods stay cheap. */
  CALLERS?: RateLimiter;
}

type RateLimiter = { limit(options: { key: string }): Promise<{ success: boolean }> };

export const DEPOSIT_WALLET_FACTORY = '0x00000000000fb5c9adea0298d729a0cb3823cc07';

/**
 * The only contracts a relayed Deposit Wallet batch may call, and the only
 * functions on them: the approvals Pulse sets once, withdrawals of pUSD and
 * redemptions of resolved markets. Mirrors `ContractCall` in PulseCore.
 * Without this, any signed-in user could have the builder account pay gas
 * for arbitrary calls from their own wallet.
 */
export const ALLOWED_CALLS: Record<string, readonly string[]> = {
  // pUSD: approve, transfer
  '0xc011a7e12a19f7b1f670d46f03b03f3342e82dfb': ['0x095ea7b3', '0xa9059cbb'],
  // Conditional Tokens and the position manager: setApprovalForAll
  '0x4d97dcd97ec945f40cf65f87097ace5ea0476045': ['0xa22cb465'],
  '0x006f54f7f9a22e0000cc2ab60031000000ae9fef': ['0xa22cb465'],
  // Protocol V2 Router: redeem(bytes31,uint256,uint256) only.
  '0x12121212006e4cd160d18e3f00711da5c3372600': ['0xd217a3cc'],
  // Collateral adapters: redeemPositions
  '0xada100db00ca00073811820692005400218fce1f': ['0x01b7037c'],
  '0xada2005600dec949baf300f4c6120000bdb6eaab': ['0x01b7037c'],
};

/** Largest request body the relay reads. Pulse's biggest batch is about 4 KB. */
export const MAX_BODY_BYTES = 32 * 1024;
const MAX_CALLS = 24;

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

    // Per IP, before any work: a flood of junk tokens is turned away
    // without a signature check each.
    const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
    if (!(await limited(env.CALLERS, `ip:${ip}`))) return json({ error: 'too many requests' }, 429);

    // Every route needs a signed-in Pulse user (a valid Privy access token
    // for this app), so the builder key only ever pays for Pulse's own
    // users. Checked before the body is read, so anonymous callers cost
    // nothing beyond the token check.
    const user = await authenticate(request, env);
    if (!user) return json({ error: 'unauthorized' }, 401);

    let body: string | undefined;
    if (method === 'POST') {
      const declared = Number(request.headers.get('Content-Length') ?? '0');
      if (declared > MAX_BODY_BYTES) return json({ error: 'body too large' }, 413);
      body = await request.text();
      if (body.length > MAX_BODY_BYTES) return json({ error: 'body too large' }, 413);

      const problem = relayerPath === '/submit' ? validateSubmit(body) : validateSessionSigner(relayerPath, body);
      if (problem) return json({ error: problem }, 400);
      if (!(await allowWrite(user, env))) return json({ error: 'too many requests' }, 429);
    } else if (!(await limited(env.READS, user))) {
      return json({ error: 'too many requests' }, 429);
    }

    // Reads take the relayer's documented query parameters; writes take none.
    const search = method === 'GET' && url.search.length <= 512 ? url.search : '';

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

    const rawKey = request.headers.get('Idempotency-Key');
    const idempotencyKey = rawKey && /^[A-Za-z0-9_-]{1,128}$/.test(rawKey) ? rawKey : undefined;
    const upstream = await fetch(`${env.RELAYER_URL}${relayerPath}${search}`, {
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
      headers: {
        ...SECURITY_HEADERS,
        'Content-Type': upstream.headers.get('Content-Type') ?? 'application/json',
      },
    });
  },
};

// MARK: Auth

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
    // Privy signs access tokens with ES256; pinning it rules out algorithm
    // confusion whatever the key set later holds.
    const { payload } = await jwtVerify(token, jwks, {
      issuer: 'privy.io',
      audience: env.PRIVY_APP_ID,
      algorithms: ['ES256'],
    });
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
    if (params.calls.length > MAX_CALLS) return 'too many calls';
    for (const call of params.calls as unknown[]) {
      const problem = validateCall(call);
      if (problem) return problem;
    }
    if (typeof request.signature !== 'string' || !/^0x[0-9a-fA-F]+$/.test(request.signature)) {
      return 'missing owner signature';
    }
  }
  return undefined;
}

/** One call of a batch: a Pulse function on a Pulse contract, sending no POL. */
export function validateCall(call: unknown): string | undefined {
  if (typeof call !== 'object' || call === null) return 'invalid call';
  const { target, value, data } = call as Record<string, unknown>;
  if (typeof target !== 'string' || typeof data !== 'string') return 'invalid call';
  const allowed = ALLOWED_CALLS[target.toLowerCase()];
  if (!allowed) return 'call target is not allowed';
  if (!/^0x[0-9a-fA-F]{8}(?:[0-9a-fA-F]{2})*$/.test(data)) return 'invalid call data';
  if (!allowed.includes(data.slice(0, 10).toLowerCase())) return 'call is not allowed';
  if (data.slice(0, 10).toLowerCase() === '0xd217a3cc') {
    // ABI bytes31 is right-padded, binary outcome is 0 or 1, amount is positive.
    if (data.length !== 202 || data.slice(72, 74) !== '00' ||
        !/^0{63}[01]$/.test(data.slice(74, 138)) || /^0+$/.test(data.slice(138))) {
      return 'invalid redemption';
    }
  }
  if (value !== undefined && value !== '0' && value !== 0) return 'calls cannot send value';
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

/**
 * The Cloudflare rate limiter when it's bound (shared across instances in a
 * location), and the per-instance window either way.
 */
async function allowWrite(user: string, env: Env): Promise<boolean> {
  if (env.WRITES) {
    try {
      const { success } = await env.WRITES.limit({ key: user });
      if (!success) return false;
    } catch {
      // A limiter outage falls back to the in-memory window below.
    }
  }
  return allow(user);
}

/** A Cloudflare limiter when bound; open when not (tests) or on its outage. */
async function limited(limiter: RateLimiter | undefined, key: string): Promise<boolean> {
  if (!limiter) return true;
  try {
    return (await limiter.limit({ key })).success;
  } catch {
    return true;
  }
}

export function allow(user: string, now: number = Date.now()): boolean {
  const windowStart = now - 60_000;
  // Keep the per-instance map bounded: drop users idle for a minute.
  if (recent.size > 5_000) {
    for (const [key, times] of recent) {
      if (!times.some((t) => t > windowStart)) recent.delete(key);
    }
  }
  const hits = (recent.get(user) ?? []).filter((t) => t > windowStart);
  if (hits.length >= 20) {
    recent.set(user, hits);
    return false;
  }
  hits.push(now);
  recent.set(user, hits);
  return true;
}

const SECURITY_HEADERS = {
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
} as const;

function json(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...SECURITY_HEADERS, 'Content-Type': 'application/json' },
  });
}
