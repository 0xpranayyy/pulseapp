import { createHmac } from 'node:crypto';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { builderHeaders, builderSignature } from '../src/hmac';
import worker, { allow, claimWallet, MAX_WALLETS_PER_USER, routeMethod, routeName, upstreamFetch, validateCall, validateSessionSigner, validateSubmit, walletOf } from '../src/index';

// A made-up secret in the URL-safe base64 alphabet Polymarket issues.
const secret = 'c2VjcmV0LWZvci10ZXN0cy1vbmx5LW5vdC1yZWFs_-A=';

function reference(timestamp: number, method: string, path: string, body?: string): string {
  const key = Buffer.from(secret.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  return createHmac('sha256', key)
    .update(`${timestamp}${method}${path}${body ?? ''}`)
    .digest('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

describe('builder signature', () => {
  it('matches an independent HMAC-SHA256 over timestamp + method + path + body', async () => {
    const body = '{"type":"WALLET-CREATE","from":"0x7e5f4552091a69125d5dfcb7b8c2659029395bdf"}';
    expect(await builderSignature(secret, 1_700_000_000, 'POST', '/submit', body))
      .toBe(reference(1_700_000_000, 'POST', '/submit', body));
    expect(await builderSignature(secret, 1_700_000_000, 'GET', '/deployed'))
      .toBe(reference(1_700_000_000, 'GET', '/deployed'));
  });

  it('builds the four headers with a seconds timestamp', async () => {
    const headers = await builderHeaders({ key: 'k', secret, passphrase: 'p' }, 'GET', '/transaction', undefined, () => 1_700_000_123_456);
    expect(headers.POLY_BUILDER_TIMESTAMP).toBe('1700000123');
    expect(headers.POLY_BUILDER_API_KEY).toBe('k');
    expect(headers.POLY_BUILDER_PASSPHRASE).toBe('p');
    expect(headers.POLY_BUILDER_SIGNATURE).toBe(reference(1_700_000_123, 'GET', '/transaction'));
  });
});

describe('submit validation', () => {
  const factory = '0x00000000000Fb5C9ADea0298D729A0CB3823Cc07';
  const from = '0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf';
  const pUSD = '0xC011a7E12a19f7B1f670d46F03B03f3342E82DFB';
  const word = (address: string) => `${'00'.repeat(12)}${address.slice(2).toLowerCase()}`;
  const exchange = '0xE111180000d2663C0091e4f400237545B87B996B';
  const approve = `0x095ea7b3${word(exchange)}${'ff'.repeat(32)}`;

  it('accepts a deploy and a batch addressed to the factory', () => {
    expect(validateSubmit(JSON.stringify({ type: 'WALLET-CREATE', from, to: factory }))).toBeUndefined();
    expect(validateSubmit(JSON.stringify({
      type: 'WALLET', from, to: factory, signature: '0x00',
      depositWalletParams: { calls: [{ target: pUSD, value: '0', data: approve }] },
    }))).toBeUndefined();
  });

  it('allows only Pulse functions on Pulse contracts in a batch', () => {
    expect(validateCall({ target: pUSD, value: '0', data: approve })).toBeUndefined();
    expect(validateCall({ target: pUSD.toLowerCase(), value: '0', data: `0xa9059cbb${'00'.repeat(64)}` })).toBeUndefined();
    expect(validateCall({ target: '0x4D97DCd97eC945f40cF65F87097ACe5EA0476045', value: '0', data: `0xa22cb465${word(exchange)}${'00'.repeat(31)}01` })).toBeUndefined();
    expect(validateCall({ target: '0xAdA100Db00Ca00073811820692005400218FcE1f', value: '0', data: `0x01b7037c${'00'.repeat(32)}` })).toBeUndefined();

    // Unknown contract, unknown function, value sent, malformed data.
    expect(validateCall({ target: from, value: '0', data: approve })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '0', data: `0x23b872dd${'00'.repeat(96)}` })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '1', data: approve })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '0', data: '0x095e' })).toBeDefined();
    expect(validateCall({ target: factory, value: '0', data: '0x' })).toBeDefined();
  });

  it('allows approvals only to the spenders and operators Pulse sets', () => {
    const stranger = '0x1111111111111111111111111111111111111111';
    expect(validateCall({ target: pUSD, value: '0', data: `0x095ea7b3${word(stranger)}${'ff'.repeat(32)}` })).toBe('approval is not allowed');
    expect(validateCall({ target: '0x4D97DCd97eC945f40cF65F87097ACe5EA0476045', value: '0', data: `0xa22cb465${word(stranger)}${'00'.repeat(31)}01` })).toBe('approval is not allowed');
    // The position manager takes only its own three operators.
    expect(validateCall({ target: '0x006F54F7f9A22e0000CC2AB60031000000ae9fEF', value: '0', data: `0xa22cb465${word(exchange)}${'00'.repeat(31)}01` })).toBe('approval is not allowed');
    expect(validateCall({ target: '0x006F54F7f9A22e0000CC2AB60031000000ae9fEF', value: '0', data: `0xa22cb465${word('0xe3333700cA9d93003F00f0F71f8515005F6c00Aa')}${'00'.repeat(31)}01` })).toBeUndefined();
    // Dirty high bytes in the address word.
    expect(validateCall({ target: pUSD, value: '0', data: `0x095ea7b3ff${word(exchange).slice(2)}${'ff'.repeat(32)}` })).toBeDefined();
    // Too short to name anyone.
    expect(validateCall({ target: pUSD, value: '0', data: '0x095ea7b3' })).toBeDefined();
  });

  it('takes perps deposits of pUSD into the sender\'s own account only', () => {
    const perps = '0xDCa4af75705dbB50f62437045afF9921947917d2';
    const amount = '989680'.padStart(64, '0');
    const deposit = (token: string, to: string, value = amount) => ({ target: perps, value: '0', data: `0xf45346dc${word(token)}${value}${word(to)}` });
    const batch = (calls: unknown[]) => validateSubmit(JSON.stringify({ type: 'WALLET', from, to: factory, signature: '0x00', depositWalletParams: { calls } }));
    const approvePerps = { target: pUSD, value: '0', data: `0x095ea7b3${word(perps)}${amount}` };

    expect(batch([approvePerps, deposit(pUSD, from)])).toBeUndefined();
    expect(batch([deposit(pUSD, exchange)])).toBe('invalid perps deposit');
    expect(batch([deposit(exchange, from)])).toBe('invalid perps deposit');
    expect(batch([deposit(pUSD, from, '0'.repeat(64))])).toBe('invalid perps deposit');
    expect(batch([{ ...deposit(pUSD, from), data: `${deposit(pUSD, from).data}00` }])).toBe('invalid perps deposit');
    expect(validateCall(deposit(pUSD, from))).toBe('invalid perps deposit');
    expect(batch([{ target: perps, value: '0', data: `0xa9059cbb${'00'.repeat(64)}` }])).toBe('call is not allowed');
  });

  it('refuses oversized batches', () => {
    const calls = Array.from({ length: 25 }, () => ({ target: pUSD, value: '0', data: approve }));
    expect(validateSubmit(JSON.stringify({ type: 'WALLET', from, to: factory, signature: '0x00', depositWalletParams: { calls } }))).toBeDefined();
  });

  it('refuses anything else', () => {
    expect(validateSubmit('nope')).toBeDefined();
    expect(validateSubmit(JSON.stringify({ type: 'SAFE', from, to: factory }))).toBeDefined();
    expect(validateSubmit(JSON.stringify({ type: 'WALLET-CREATE', from, to: from }))).toBeDefined();
    expect(validateSubmit(JSON.stringify({ type: 'WALLET', from, to: factory, depositWalletParams: { calls: [] } }))).toBeDefined();
  });
});

describe('rate limit', () => {
  it('allows 20 writes a minute per user', () => {
    const now = 10_000_000;
    for (let i = 0; i < 20; i += 1) expect(allow('did:privy:test', now + i)).toBe(true);
    expect(allow('did:privy:test', now + 21)).toBe(false);
    expect(allow('did:privy:other', now + 21)).toBe(true);
    expect(allow('did:privy:test', now + 61_000)).toBe(true);
  });
});

describe('session signer routes', () => {
  const now = 1_760_000_000_000;
  const base = {
    walletAddress: '0x6f908b3b67b9f9c40413775fff48b286aef9a081',
    sessionSignerAddress: '0x2B5AD5c4795c026514f8317c7a215E218DcCD6cF',
    nonce: '3', deadline: '1760000600', signature: '0xabcdef',
  };

  it('routes the session and transaction-status paths only', () => {
    expect(routeMethod('/v1/session-signers/authorizations')).toBe('POST');
    expect(routeMethod('/v1/session-signers/revocations')).toBe('POST');
    expect(routeMethod('/v1/account/transactions/0190b317-a1d3-7bec')).toBe('GET');
    expect(routeMethod('/v1/account/transactions/params')).toBe('GET');
    expect(routeMethod('/v1/account/transactions/../../x')).toBeUndefined();
    expect(routeMethod('/v1/session-signers/anything')).toBeUndefined();
  });

  it('accepts a CLOB-only authorization within 180 days', () => {
    const body = JSON.stringify({ ...base, scopes: ['CLOB'], validUntil: `${now / 1000 + 4315 * 3600}` });
    expect(validateSessionSigner('/v1/session-signers/authorizations', body, now)).toBeUndefined();
  });

  it('refuses wider scopes, long expiries and missing signatures', () => {
    const path = '/v1/session-signers/authorizations';
    const ok = { ...base, scopes: ['CLOB'], validUntil: `${now / 1000 + 3600}` };
    expect(validateSessionSigner(path, JSON.stringify({ ...ok, scopes: ['ALL'] }), now)).toBeDefined();
    expect(validateSessionSigner(path, JSON.stringify({ ...ok, validUntil: `${now / 1000 + 400 * 86400}` }), now)).toBeDefined();
    expect(validateSessionSigner(path, JSON.stringify({ ...ok, signature: undefined }), now)).toBeDefined();
  });

  it('accepts a revocation', () => {
    expect(validateSessionSigner('/v1/session-signers/revocations', JSON.stringify(base), now)).toBeUndefined();
  });
});

describe('authentication', () => {
  const env = {
    POLYMARKET_BUILDER_API_KEY: 'k',
    POLYMARKET_BUILDER_SECRET: 'c2VjcmV0',
    POLYMARKET_BUILDER_PASSPHRASE: 'p',
    PRIVY_APP_ID: 'app',
    RELAYER_URL: 'https://relayer.invalid',
  } as Parameters<typeof worker.fetch>[1];

  it('refuses every relayer route without a Pulse login', async () => {
    const routes: [string, string][] = [
      ['GET', '/relayer/deployed?address=0x0&type=WALLET'],
      ['GET', '/relayer/v1/account/transactions/params?address=0x0&type=WALLET'],
      ['POST', '/relayer/submit'],
      ['POST', '/relayer/v1/session-signers/authorizations'],
      ['POST', '/relayer/v1/session-signers/revocations'],
    ];
    for (const [method, path] of routes) {
      const response = await worker.fetch(
        new Request(`https://relay.test${path}`, {
          method,
          body: method === 'POST' ? JSON.stringify({ type: 'WALLET', signature: '0xab' }) : undefined,
        }),
        env,
      );
      expect(response.status, `${method} ${path}`).toBe(401);
    }
  });

  it('refuses a huge body before reading it', async () => {
    const response = await worker.fetch(
      new Request('https://relay.test/relayer/submit', {
        method: 'POST',
        headers: { 'Content-Length': String(10 * 1024 * 1024) },
        body: 'x',
      }),
      env,
    );
    // Without a login it never gets as far as the size check.
    expect(response.status).toBe(401);
    expect(response.headers.get('Cache-Control')).toBe('no-store');
  });

  it('turns away a flooding IP before checking any token', async () => {
    let checked = 0;
    const flooded = {
      ...env,
      CALLERS: { limit: async () => { checked += 1; return { success: false }; } },
    } as Parameters<typeof worker.fetch>[1];
    const response = await worker.fetch(
      new Request('https://relay.test/relayer/deployed?address=0x0&type=WALLET', {
        headers: { 'CF-Connecting-IP': '203.0.113.9', Authorization: 'Bearer junk' },
      }),
      flooded,
    );
    expect(response.status).toBe(429);
    expect(checked).toBe(1);
  });

  it('refuses account deletion without a login or with the wrong method', async () => {
    const post = await worker.fetch(new Request('https://relay.test/account/delete', { method: 'POST' }), env);
    expect(post.status).toBe(401);
    const get = await worker.fetch(new Request('https://relay.test/account/delete'), env);
    expect(get.status).toBe(405);
  });

  it('answers health without a login', async () => {
    const response = await worker.fetch(new Request('https://relay.test/health'), env);
    expect(response.status).toBe(200);
  });
});

describe('wallet binding', () => {
  const memory = () => {
    const data = new Map<string, string>();
    return { get: async (k: string) => data.get(k) ?? null, put: async (k: string, v: string) => { data.set(k, v); } };
  };
  const address = (n: number) => `0x${n.toString(16).padStart(40, '0')}`;

  it('reads the owner from a submit and the wallet from a session-key change', () => {
    expect(walletOf('/submit', JSON.stringify({ from: '0xABC' }))).toBe('0xabc');
    expect(walletOf('/v1/session-signers/authorizations', JSON.stringify({ walletAddress: '0xDEF' }))).toBe('0xdef');
    expect(walletOf('/submit', 'not json')).toBeUndefined();
  });

  it('lets a user keep using their wallets and caps new ones', async () => {
    const store = memory();
    for (let n = 1; n <= MAX_WALLETS_PER_USER; n++) expect(await claimWallet(store, 'did:a', address(n))).toBe(true);
    expect(await claimWallet(store, 'did:a', address(1))).toBe(true);
    expect(await claimWallet(store, 'did:a', address(99))).toBe(false);
    // Another user has their own allowance, and may use the same wallet.
    expect(await claimWallet(store, 'did:b', address(99))).toBe(true);
    expect(await claimWallet(store, 'did:b', address(1))).toBe(true);
  });

  it('lets writes through when no store is bound or it fails', async () => {
    expect(await claimWallet(undefined, 'did:a', address(1))).toBe(true);
    const broken = { get: async () => { throw new Error('down'); }, put: async () => {} };
    expect(await claimWallet(broken, 'did:a', address(1))).toBe(true);
  });
});

it('allows only well-formed binary redemptions on the V2 router', () => {
  const target = '0x12121212006e4CD160D18e3f00711DA5c3372600';
  const data = '0xd217a3cc' + 'ab'.repeat(31) + '00' + '0'.repeat(63) + '1' + '0'.repeat(63) + '9';
  expect(validateCall({ target, data })).toBeUndefined();
  for (const bad of [data.slice(0, -2), data.slice(0, -1) + '0',
    data.slice(0, 137) + '2' + data.slice(138), data.replace('d217a3cc', '095ea7b3')]) {
    expect(validateCall({ target, data: bad })).toBeDefined();
  }
});

describe('timeouts and logs', () => {
  afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks(); });

  it('answers 504 when the service behind it never does', async () => {
    vi.stubGlobal('fetch', (_: string, init: RequestInit) => new Promise((_, reject) => {
      init.signal?.addEventListener('abort', () => reject(init.signal?.reason));
    }));
    const trace: Record<string, unknown> = {};
    const response = await upstreamFetch('https://relayer.test/submit', { method: 'POST' }, 20, trace);
    expect(response.status).toBe(504);
    expect(trace.reason).toBe('timeout');
  });

  it('answers 502 when it cannot be reached', async () => {
    vi.stubGlobal('fetch', async () => { throw new TypeError('connection refused'); });
    const trace: Record<string, unknown> = {};
    expect((await upstreamFetch('https://relayer.test', {}, 1000, trace)).status).toBe(502);
    expect(trace.reason).toBe('unreachable');
  });

  it('names routes without ids, addresses or whatever a stranger typed', () => {
    expect(routeName('/relayer/submit')).toBe('/relayer/submit');
    expect(routeName('/relayer/v1/account/transactions/0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b')).toBe('/relayer/v1/account/transactions/:id');
    expect(routeName('/relayer/0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf')).toBe('unknown');
    expect(routeName('/wp-admin.php')).toBe('unknown');
  });

  it('writes one line per request with nothing that identifies anyone', async () => {
    const lines: string[] = [];
    vi.spyOn(console, 'log').mockImplementation((line: string) => { lines.push(line); });
    vi.spyOn(console, 'error').mockImplementation((line: string) => { lines.push(line); });
    const wallet = '0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf';
    await worker.fetch(new Request(`https://relay.test/relayer/deployed?address=${wallet}`, {
      headers: { Authorization: 'Bearer secret-token', 'CF-Connecting-IP': '203.0.113.9' },
    }), { PRIVY_APP_ID: 'app', RELAYER_URL: 'https://relayer.test' } as never);
    await worker.fetch(new Request('https://relay.test/health'), {} as never);
    expect(lines).toHaveLength(1);
    expect(Object.keys(JSON.parse(lines[0])).sort()).toEqual(['method', 'ms', 'route', 'status']);
    expect(lines[0]).not.toMatch(/0x7e5f|secret-token|203\.0/i);
  });
});

describe('calls from the website', () => {
  const env = { PRIVY_APP_ID: 'app', RELAYER_URL: 'https://relayer.test', POLYMARKET_BUILDER_API_KEY: 'k', POLYMARKET_BUILDER_SECRET: 'cw==', POLYMARKET_BUILDER_PASSPHRASE: 'p' } as Parameters<typeof worker.fetch>[1];
  const site = 'https://www.pulseswipe.online';
  const ask = (path: string, method: string, origin?: string) => worker.fetch(new Request(`https://relay.test${path}`, { method, headers: origin ? { Origin: origin } : {} }), env);

  it('tells a browser on Pulse\'s site what it may send', async () => {
    const response = await ask('/relayer/submit', 'OPTIONS', site);
    expect(response.status).toBe(204);
    expect(response.headers.get('Access-Control-Allow-Origin')).toBe(site);
    expect(response.headers.get('Access-Control-Allow-Methods')).toBe('POST');
    expect(response.headers.get('Access-Control-Allow-Headers')).toBe('authorization, content-type, idempotency-key');
    expect(response.headers.get('Access-Control-Allow-Credentials')).toBeNull();
  });

  it('gives every other site nothing', async () => {
    for (const origin of ['https://evil.example', 'https://pulseswipe.online.evil.example', 'http://www.pulseswipe.online', 'null']) {
      const response = await ask('/relayer/submit', 'OPTIONS', origin);
      expect(response.status).toBe(405);
      expect(response.headers.get('Access-Control-Allow-Origin')).toBeNull();
    }
  });

  it('opens only the wallet routes, and still asks who is calling', async () => {
    expect((await ask('/account/delete', 'OPTIONS', site)).headers.get('Access-Control-Allow-Origin')).toBeNull();
    expect((await ask('/relayer/anything', 'OPTIONS', site)).status).toBe(404);
    const refused = await ask('/relayer/deployed?address=0x', 'GET', site);
    expect(refused.status).toBe(401);
    // The page can read why it was refused.
    expect(refused.headers.get('Access-Control-Allow-Origin')).toBe(site);
    expect((await ask('/relayer/deployed?address=0x', 'GET')).headers.get('Access-Control-Allow-Origin')).toBeNull();
  });
});
