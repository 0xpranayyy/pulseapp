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
import { alertDaily, fileReport, MAX_REPORT_BYTES, parseReport, watchServices } from './alerts';
import { builderHeaders } from './hmac';
import { findPlays, parseQuery } from './plays';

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
  /** Live plays per IP that aren't already cached. */
  PLAYS?: RateLimiter;
  /** Crash reports per IP. */
  REPORTS?: RateLimiter;
  /** Where alerts go: a Discord, Slack or Telegram webhook. A Cloudflare secret. */
  ALERT_WEBHOOK?: string;
  /** Wallets each user has used (`[[kv_namespaces]]`). Optional in tests. */
  WALLETS?: WalletStore;
  /** Privy app secret, for deleting a user's account. A Cloudflare secret. */
  PRIVY_APP_SECRET?: string;
}

/** The KV calls the relay uses. */
export type WalletStore = {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
  delete?(key: string): Promise<void>;
};

/**
 * How many wallet addresses one signed-in user may have the relay pay for.
 * A Pulse account uses two (the owner and its Deposit Wallet); a linked
 * Polymarket account two more; the rest is headroom for a re-created or
 * second linked account.
 */
export const MAX_WALLETS_PER_USER = 6;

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
  // Perps: deposit(token,amount,to), to the owner's own perps account only.
  '0xdca4af75705dbb50f62437045aff9921947917d2': ['0xf45346dc'],
};

/**
 * Who an approval may name, per token: exactly the spenders and operators
 * Pulse sets (`TradingApprovals.requirements` in PulseCore). Without this a
 * signed-in user could have the relay pay for an approval to any address.
 */
const PUSD = '0xc011a7e12a19f7b1f670d46f03b03f3342e82dfb';
const CONDITIONAL_TOKENS = '0x4d97dcd97ec945f40cf65f87097ace5ea0476045';
const POSITION_MANAGER = '0x006f54f7f9a22e0000cc2ab60031000000ae9fef';
const STANDARD_EXCHANGE = '0xe111180000d2663c0091e4f400237545b87b996b';
const NEG_RISK_EXCHANGE = '0xe2222d279d744050d28e00520010520000310f59';
const EXCHANGE_V3 = '0xe3333700ca9d93003f00f0f71f8515005f6c00aa';
const COLLATERAL_ADAPTER = '0xada100db00ca00073811820692005400218fce1f';
const NEG_RISK_COLLATERAL_ADAPTER = '0xada2005600dec949baf300f4c6120000bdb6eaab';
const PROTOCOL_V2_ROUTER = '0x12121212006e4cd160d18e3f00711da5c3372600';
const BINARY_MODULE = '0x1000008dd9001b968442c1000017eae6e0da00ba';
const NEG_RISK_MODULE = '0x200000900045e3b6259600682756002200028933';
const PERPS_DEPOSIT = '0xdca4af75705dbb50f62437045aff9921947917d2';
const AUTO_REDEEM_OPERATOR = '0xa1200000d0002264c9a1698e001292d00e1b00af';

export const ALLOWED_APPROVEES: Record<string, readonly string[]> = {
  [PUSD]: [
    STANDARD_EXCHANGE, NEG_RISK_EXCHANGE, COLLATERAL_ADAPTER,
    NEG_RISK_COLLATERAL_ADAPTER, PROTOCOL_V2_ROUTER, EXCHANGE_V3, PERPS_DEPOSIT,
  ],
  [CONDITIONAL_TOKENS]: [
    STANDARD_EXCHANGE, NEG_RISK_EXCHANGE, COLLATERAL_ADAPTER, NEG_RISK_COLLATERAL_ADAPTER,
    AUTO_REDEEM_OPERATOR, BINARY_MODULE, NEG_RISK_MODULE,
  ],
  [POSITION_MANAGER]: [PROTOCOL_V2_ROUTER, EXCHANGE_V3, AUTO_REDEEM_OPERATOR],
};

const APPROVE = '0x095ea7b3';
const SET_APPROVAL_FOR_ALL = '0xa22cb465';
const PERPS_DEPOSIT_CALL = '0xf45346dc';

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

/**
 * The websites whose pages may read the relay's answers. A browser on any
 * other site refuses them. This is on top of the sign-in every call needs.
 */
export const WEB_ORIGINS: readonly string[] = ['https://www.pulseswipe.online', 'https://pulseswipe.online'];

/** What lets a page on Pulse's own site call `/relayer/…`, or nothing. */
export function crossOrigin(request: Request): Record<string, string> | undefined {
  const origin = request.headers.get('Origin');
  if (!origin || !WEB_ORIGINS.includes(origin) || !new URL(request.url).pathname.startsWith('/relayer/')) return undefined;
  return { 'Access-Control-Allow-Origin': origin, 'Access-Control-Expose-Headers': 'Retry-After', Vary: 'Origin' };
}

/** `/v1/account/transactions/{id}`, polled after session-key operations. */
const TRANSACTION_STATUS = /^\/v1\/account\/transactions\/[A-Za-z0-9-]{1,80}$/;

export function routeMethod(path: string): 'GET' | 'POST' | undefined {
  if (path !== '/v1/account/transactions/params' && TRANSACTION_STATUS.test(path)) return 'GET';
  return ROUTES[path];
}

/** What a request's log line adds about the service behind the relay. */
type Trace = { upstream?: number; upstreamMs?: number; reason?: 'timeout' | 'unreachable' | 'exception' };

/**
 * How long each kind of call may take. The app gives up after 25 seconds, so
 * a write answers before that and the app hears "timed out" from the relay.
 */
export const TIMEOUTS = { read: 10_000, write: 20_000, plays: 6_000 } as const;

/**
 * A fetch that ends. When it doesn't answer in time the result is a 504, and
 * a 502 when it can't be reached: after a write either one means "unknown",
 * and the app says so instead of calling it a failure.
 */
export async function upstreamFetch(url: string, init: RequestInit, ms: number, trace: Trace): Promise<Response> {
  const started = Date.now();
  try {
    const response = await fetch(url, { ...init, signal: AbortSignal.timeout(ms) });
    trace.upstream = response.status;
    return response;
  } catch (error) {
    const timedOut = (error as { name?: string } | undefined)?.name === 'TimeoutError';
    trace.reason = timedOut ? 'timeout' : 'unreachable';
    return json({ error: timedOut ? 'upstream timed out' : 'upstream unreachable' }, timedOut ? 504 : 502);
  } finally {
    trace.upstreamMs = Date.now() - started;
  }
}

/** The route's name for logs: never an id, an address or a stranger's path. */
export function routeName(path: string): string {
  if (path === '/account/delete' || path === '/sports/plays' || path === '/reports') return path;
  if (!path.startsWith('/relayer/')) return 'unknown';
  const relayerPath = path.slice('/relayer'.length);
  if (ROUTES[relayerPath]) return path;
  return TRANSACTION_STATUS.test(relayerPath) ? '/relayer/v1/account/transactions/:id' : 'unknown';
}

/**
 * One line of JSON per request: what was asked, how it ended and how long it
 * took. No account, wallet, address, token or body is ever in it.
 */
export default {
  async fetch(request: Request, env: Env, context?: Context): Promise<Response> {
    const path = new URL(request.url).pathname;
    if (path === '/health') return json({ ok: true });
    const web = crossOrigin(request);
    // A browser asks before it calls. Nothing is done and nobody is signed in yet.
    if (web && request.method === 'OPTIONS') {
      const known = routeMethod(path.slice('/relayer'.length));
      return new Response(null, {
        status: known ? 204 : 404,
        headers: known ? {
          ...SECURITY_HEADERS, ...web,
          'Access-Control-Allow-Methods': known,
          'Access-Control-Allow-Headers': 'authorization, content-type, idempotency-key',
          'Access-Control-Max-Age': '7200',
        } : { ...SECURITY_HEADERS },
      });
    }
    const started = Date.now();
    const trace: Trace = {};
    let response: Response;
    try {
      response = await handle(request, env, trace);
    } catch {
      trace.reason = 'exception';
      response = json({ error: 'something went wrong' }, 500);
    }
    if (web) for (const [name, value] of Object.entries(web)) response.headers.set(name, value);
    const line = JSON.stringify({
      route: routeName(path), method: request.method, status: response.status, ms: Date.now() - started, ...trace,
    });
    if (response.status >= 500) console.error(line);
    else console.log(line);
    // Polymarket's daily limit on wallet actions, or a fault of our own:
    // people can't set up or withdraw, so someone should hear today.
    const urgent = trace.upstream === 429
      ? alertDaily('relayer-limit', 'Polymarket is refusing wallet actions: the daily limit may be used up. New accounts and withdrawals are stopping.', env)
      : trace.reason === 'exception'
        ? alertDaily('exception', `The relay hit an error of its own on ${routeName(path)}.`, env)
        : undefined;
    if (urgent) context ? context.waitUntil(urgent) : await urgent;
    return response;
  },

  /** Every five minutes: is everything Pulse relies on answering? */
  async scheduled(_event: unknown, env: Env): Promise<void> {
    await watchServices(env);
  },
};

type Context = { waitUntil(work: Promise<unknown>): void };

async function handle(request: Request, env: Env, trace: Trace): Promise<Response> {
  const url = new URL(request.url);

  if (url.pathname === '/account/delete') return deleteAccount(request, env, trace);
  if (url.pathname === '/sports/plays') return sportsPlays(request, env);
  if (url.pathname === '/reports') return report(request, env);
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
    const wallet = walletOf(relayerPath, body);
    if (wallet && !(await claimWallet(env.WALLETS, user, wallet))) {
      return json({ error: 'this account has reached its wallet limit' }, 403);
    }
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
  const upstream = await upstreamFetch(`${env.RELAYER_URL}${relayerPath}${search}`, {
    method,
    headers: {
      ...headers,
      ...(body !== undefined && { 'Content-Type': 'application/json' }),
      ...(idempotencyKey && { 'Idempotency-Key': idempotencyKey }),
    },
    body,
  }, method === 'POST' ? TIMEOUTS.write : TIMEOUTS.read, trace);

  return new Response(upstream.body, {
    status: upstream.status,
    headers: {
      ...SECURITY_HEADERS,
      'Content-Type': upstream.headers.get('Content-Type') ?? 'application/json',
    },
  });
}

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
      const problem = validateCall(call, request.from);
      if (problem) return problem;
    }
    if (typeof request.signature !== 'string' || !/^0x[0-9a-fA-F]+$/.test(request.signature)) {
      return 'missing owner signature';
    }
  }
  return undefined;
}

/**
 * One call of a batch: a Pulse function on a Pulse contract, sending no POL.
 * `owner` is who the batch is from; only they can be credited by a deposit.
 */
export function validateCall(call: unknown, owner?: string): string | undefined {
  if (typeof call !== 'object' || call === null) return 'invalid call';
  const { target, value, data } = call as Record<string, unknown>;
  if (typeof target !== 'string' || typeof data !== 'string') return 'invalid call';
  const allowed = ALLOWED_CALLS[target.toLowerCase()];
  if (!allowed) return 'call target is not allowed';
  if (!/^0x[0-9a-fA-F]{8}(?:[0-9a-fA-F]{2})*$/.test(data)) return 'invalid call data';
  const selector = data.slice(0, 10).toLowerCase();
  if (!allowed.includes(selector)) return 'call is not allowed';
  if (selector === APPROVE || selector === SET_APPROVAL_FOR_ALL) {
    // The first argument is the spender or operator, left-padded to 32 bytes.
    if (data.length < 10 + 64) return 'invalid call data';
    const word = data.slice(10, 74).toLowerCase();
    if (!/^0{24}/.test(word)) return 'invalid call data';
    const approvee = `0x${word.slice(24)}`;
    if (!(ALLOWED_APPROVEES[target.toLowerCase()] ?? []).includes(approvee)) return 'approval is not allowed';
  }
  if (selector === PERPS_DEPOSIT_CALL) {
    const pad = (address: string) => address.slice(2).toLowerCase().padStart(64, '0');
    const words = data.slice(10).toLowerCase();
    if (owner === undefined || words.length !== 192 || words.slice(0, 64) !== pad(PUSD) ||
        /^0+$/.test(words.slice(64, 128)) || words.slice(128) !== pad(owner)) {
      return 'invalid perps deposit';
    }
  }
  if (selector === '0xd217a3cc') {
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

// MARK: Account deletion

/**
 * Deletes the signed-in user's account (App Store guideline 5.1.1(v)):
 * Privy deletes the user, their logins and the wallet it holds for them,
 * and the relay forgets the wallets it recorded. Only the user's own
 * token can delete their account; the user id comes from that token.
 */
export async function deleteAccount(request: Request, env: Env, trace: Trace = {}): Promise<Response> {
  if (request.method !== 'POST') return json({ error: 'method not allowed' }, 405);
  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  if (!(await limited(env.CALLERS, `ip:${ip}`))) return json({ error: 'too many requests' }, 429);
  const user = await authenticate(request, env);
  if (!user) return json({ error: 'unauthorized' }, 401);
  if (!env.PRIVY_APP_SECRET) return json({ error: 'account deletion is not configured' }, 503);
  if (!(await allowWrite(user, env))) return json({ error: 'too many requests' }, 429);

  const upstream = await upstreamFetch(`https://api.privy.io/v1/users/${encodeURIComponent(user)}`, {
    method: 'DELETE',
    headers: {
      Authorization: `Basic ${btoa(`${env.PRIVY_APP_ID}:${env.PRIVY_APP_SECRET}`)}`,
      'privy-app-id': env.PRIVY_APP_ID,
    },
  }, TIMEOUTS.write, trace);
  // 404: already gone, which is what was asked for.
  if (upstream.status !== 200 && upstream.status !== 204 && upstream.status !== 404) {
    return json({ error: 'could not delete the account' }, 502);
  }
  try {
    await env.WALLETS?.delete?.(`user:${user}`);
  } catch {
    // The record holds addresses only, and expires with the account.
  }
  return json({ deleted: true });
}

/** A crash report someone chose to send. Anonymous: it needs no sign-in and is tied to no one. */
export async function report(request: Request, env: Env): Promise<Response> {
  if (request.method !== 'POST') return json({ error: 'method not allowed' }, 405);
  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  if (!(await limited(env.REPORTS, `ip:${ip}`))) return json({ error: 'too many requests' }, 429);
  if (Number(request.headers.get('Content-Length') ?? '0') > MAX_REPORT_BYTES) return json({ error: 'body too large' }, 413);
  const body = await request.text();
  if (body.length > MAX_REPORT_BYTES) return json({ error: 'body too large' }, 413);
  const parsed = parseReport(body);
  if (typeof parsed === 'string') return json({ error: parsed }, 400);
  await fileReport(parsed, env);
  return json({ ok: true }, 202);
}

// MARK: Wallet binding

/** The wallet a write acts for: the owner for submits, the wallet for session-key changes. */
export function walletOf(path: string, body: string): string | undefined {
  try {
    const request = JSON.parse(body) as Record<string, unknown>;
    const address = path === '/submit' ? request.from : request.walletAddress;
    return typeof address === 'string' ? address.toLowerCase() : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Records `wallet` against `user` the first time they use it, and refuses a
 * new one once they have `MAX_WALLETS_PER_USER`. Every batch still needs the
 * wallet owner's own signature; this bounds how many wallets one account can
 * have the builder account pay gas for. A store outage lets the write through:
 * the per-user rate limits still apply, and withdrawals must keep working.
 */
export async function claimWallet(store: WalletStore | undefined, user: string, wallet: string): Promise<boolean> {
  if (!store) return true;
  const key = `user:${user}`;
  try {
    const known: string[] = JSON.parse((await store.get(key)) ?? '[]');
    if (known.includes(wallet)) return true;
    if (known.length >= MAX_WALLETS_PER_USER) return false;
    await store.put(key, JSON.stringify([...known, wallet]));
    return true;
  } catch {
    return true;
  }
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

/**
 * Live plays for a game's scene (see plays.ts). Public and read-only: the
 * answer is the same for everyone, so it's cached at the edge for a few
 * seconds and each source sees about one request per game per window.
 */
export async function sportsPlays(request: Request, env: Env, cache: Cache | undefined = globalCache()): Promise<Response> {
  if (request.method !== 'GET') return json({ error: 'method not allowed' }, 405);
  const url = new URL(request.url);
  const query = parseQuery(url);
  if (typeof query === 'string') return json({ error: query }, 400);

  // One cache entry per game, whatever order the query came in.
  const key = new Request(
    `https://plays.cache/${query.league}/${encodeURIComponent(query.home.abbreviation + query.home.name)}/` +
      `${encodeURIComponent(query.away.abbreviation + query.away.name)}/${query.start.toISOString().slice(0, 10)}`,
  );
  const hit = await cache?.match(key);
  if (hit) return hit;

  // Only an answer that has to be fetched counts, and on a limit of its
  // own. A mobile network puts many phones behind one address, and people
  // watching a match must never use up what a withdrawal needs.
  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  if (!(await limited(env.PLAYS, `ip:${ip}`))) return json({ error: 'too many requests' }, 429);

  const get = async (source: string) => {
    // Scoreboards change slowly; a game's plays every few seconds.
    const ttl = /score(board)?[/?]/.test(source) ? 30 : 4;
    const response = await fetch(source, {
      cf: { cacheTtl: ttl, cacheEverything: true },
      signal: AbortSignal.timeout(TIMEOUTS.plays),
    } as RequestInit);
    if (!response.ok) throw new Error(`source ${response.status}`);
    return response.json();
  };
  let body: unknown;
  let status = 200;
  try {
    body = (await findPlays(query.league, query.home, query.away, query.start, get)) ?? { error: 'game not found' };
    if ((body as { error?: string }).error) status = 404;
  } catch {
    return json({ error: 'source unavailable' }, 502);
  }
  const response = new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json',
      'X-Content-Type-Options': 'nosniff',
      // A missing game is looked up again after a minute, not every poll.
      'Cache-Control': `public, max-age=${status === 200 ? 4 : 60}`,
    },
  });
  await cache?.put(key, response.clone());
  return response;
}

function globalCache(): Cache | undefined {
  return typeof caches === 'undefined' ? undefined : (caches as unknown as { default: Cache }).default;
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
