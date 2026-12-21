import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { builderHeaders, builderSignature } from '../src/hmac';
import worker, { allow, routeMethod, validateCall, validateSessionSigner, validateSubmit } from '../src/index';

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
  const approve = `0x095ea7b3${'00'.repeat(32)}${'ff'.repeat(32)}`;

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
    expect(validateCall({ target: '0x4D97DCd97eC945f40cF65F87097ACe5EA0476045', value: '0', data: `0xa22cb465${'00'.repeat(64)}` })).toBeUndefined();
    expect(validateCall({ target: '0xAdA100Db00Ca00073811820692005400218FcE1f', value: '0', data: `0x01b7037c${'00'.repeat(32)}` })).toBeUndefined();

    // Unknown contract, unknown function, value sent, malformed data.
    expect(validateCall({ target: from, value: '0', data: approve })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '0', data: `0x23b872dd${'00'.repeat(96)}` })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '1', data: approve })).toBeDefined();
    expect(validateCall({ target: pUSD, value: '0', data: '0x095e' })).toBeDefined();
    expect(validateCall({ target: factory, value: '0', data: '0x' })).toBeDefined();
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

  it('answers health without a login', async () => {
    const response = await worker.fetch(new Request('https://relay.test/health'), env);
    expect(response.status).toBe(200);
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
