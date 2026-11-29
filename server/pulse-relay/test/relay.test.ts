import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { builderHeaders, builderSignature } from '../src/hmac';
import { allow, isOwnerSignedBatch, isOwnerSignedRoute, routeMethod, validateSessionSigner, validateSubmit } from '../src/index';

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

  it('accepts a deploy and a batch addressed to the factory', () => {
    expect(validateSubmit(JSON.stringify({ type: 'WALLET-CREATE', from, to: factory }))).toBeUndefined();
    expect(validateSubmit(JSON.stringify({
      type: 'WALLET', from, to: factory, signature: '0x00',
      depositWalletParams: { calls: [{ target: factory, value: '0', data: '0x' }] },
    }))).toBeUndefined();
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

describe('routes open to existing Polymarket accounts', () => {
  it('opens only owner-signed session routes and their reads', () => {
    expect(isOwnerSignedRoute('/v1/session-signers/authorizations')).toBe(true);
    expect(isOwnerSignedRoute('/v1/session-signers/revocations')).toBe(true);
    expect(isOwnerSignedRoute('/v1/account/transactions/params')).toBe(true);
    expect(isOwnerSignedRoute('/v1/account/transactions/abc-123')).toBe(true);
    expect(isOwnerSignedRoute('/submit')).toBe(false);
    expect(isOwnerSignedRoute('/deployed')).toBe(false);
    expect(isOwnerSignedRoute('/transaction')).toBe(false);
  });
});

describe('owner-signed batches', () => {
  it('lets a signed WALLET batch through without a Pulse login, but not a deploy', () => {
    expect(isOwnerSignedBatch('/submit', JSON.stringify({ type: 'WALLET', signature: '0xab' }))).toBe(true);
    expect(isOwnerSignedBatch('/submit', JSON.stringify({ type: 'WALLET' }))).toBe(false);
    expect(isOwnerSignedBatch('/submit', JSON.stringify({ type: 'WALLET-CREATE', signature: '0xab' }))).toBe(false);
    expect(isOwnerSignedBatch('/deployed', JSON.stringify({ type: 'WALLET', signature: '0xab' }))).toBe(false);
    expect(isOwnerSignedBatch('/submit', 'not json')).toBe(false);
  });
});
