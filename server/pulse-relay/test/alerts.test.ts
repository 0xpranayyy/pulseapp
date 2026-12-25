import { afterEach, describe, expect, it, vi } from 'vitest';
import { alertBody, alertDaily, fileReport, fingerprint, MAX_REPORTS_A_DAY, parseReport, SERVICES, watchServices } from '../src/alerts';
import worker from '../src/index';

const good = {
  kind: 'crash', version: '1.0', build: '48', os: 'iPhone OS 27.1 (24B74)', device: 'iPhone17,1',
  reason: 'SIGTRAP', frames: ['libswiftCore.dylib+1f2a', 'Pulse+a1b2c'],
};

function setup() {
  const kept = new Map<string, string>();
  const sent: string[] = [];
  vi.stubGlobal('fetch', async (_url: string, init: RequestInit) => {
    sent.push(JSON.parse(init.body as string).content);
    return new Response(null, { status: 204 });
  });
  const env = {
    ALERT_WEBHOOK: 'https://discord.com/api/webhooks/1/x',
    WALLETS: {
      get: async (key: string) => kept.get(key) ?? null,
      put: async (key: string, value: string) => { kept.set(key, value); },
    },
  };
  return { env, sent, kept };
}

afterEach(() => vi.unstubAllGlobals());

describe('reports', () => {
  it('takes a well-formed one and refuses anything extra', () => {
    expect(parseReport(JSON.stringify(good))).toMatchObject({ device: 'iPhone17,1' });
    for (const bad of [
      'nope', '[]', 'null',
      JSON.stringify({ ...good, wallet: '0xabc' }),
      JSON.stringify({ ...good, kind: 'other' }),
      JSON.stringify({ ...good, reason: '@everyone <script>' }),
      JSON.stringify({ ...good, reason: 'x'.repeat(81) }),
      JSON.stringify({ ...good, frames: ['no offset'] }),
      JSON.stringify({ ...good, frames: Array(41).fill('Pulse+1') }),
      JSON.stringify({ ...good, build: undefined }),
    ]) expect(typeof parseReport(bad), bad.slice(0, 60)).toBe('string');
  });

  it('groups the same fault, whatever phone it happened on', async () => {
    const a = await fingerprint(good as never);
    expect(await fingerprint({ ...good, device: 'iPhone14,5' } as never)).toBe(a);
    expect(await fingerprint({ ...good, frames: ['Pulse+ffff'] } as never)).not.toBe(a);
  });

  it('alerts for a new fault, then at ten, and stays quiet in between', async () => {
    const { env, sent } = setup();
    for (let i = 0; i < 12; i++) await fileReport(good as never, env);
    expect(sent).toHaveLength(2);
    expect(sent[0]).toContain('New: Crash in Pulse 1.0 (48)');
    expect(sent[1]).toContain('10 times today');
  });

  it('stops storing at the daily limit', async () => {
    const { env, kept } = setup();
    for (let i = 0; i < MAX_REPORTS_A_DAY; i++) await fileReport(good as never, env);
    expect(await fileReport(good as never, env)).toBe('full');
    const day = [...kept].find(([key]) => key.startsWith('reports:'))![1];
    expect(JSON.parse(day).total).toBe(MAX_REPORTS_A_DAY);
  });

  it('answers over HTTP without a sign-in, within its limits', async () => {
    const { env } = setup();
    const send = (body: string, extra = {}) => worker.fetch(
      new Request('https://r/reports', { method: 'POST', body }), { ...env, ...extra } as never);
    expect((await send(JSON.stringify(good))).status).toBe(202);
    expect((await send('{}')).status).toBe(400);
    expect((await send('x'.repeat(9000))).status).toBe(413);
    expect((await send(JSON.stringify(good), { REPORTS: { limit: async () => ({ success: false }) } })).status).toBe(429);
    expect((await worker.fetch(new Request('https://r/reports'), env as never)).status).toBe(405);
  });
});

describe('outages', () => {
  const quick = async () => undefined;

  it('says once that a service is down, and once that it is back', async () => {
    const { env, sent } = setup();
    let up = false;
    const probe = async (url: string) => up || url !== SERVICES[1].url;
    await watchServices(env, probe, quick);
    await watchServices(env, probe, quick);
    expect(sent).toEqual(['Down: Polymarket trading. This stops live prices and orders.']);
    up = true;
    await watchServices(env, probe, quick);
    await watchServices(env, probe, quick);
    expect(sent.at(-1)).toBe('Back: Polymarket trading.');
    expect(sent).toHaveLength(2);
  });

  it('ignores a single dropped request', async () => {
    const { env, sent } = setup();
    let calls = 0;
    await watchServices(env, async () => ++calls > 1, quick);
    expect(sent).toEqual([]);
  });

  it('repeats a daily alert only the next day', async () => {
    const { env, sent } = setup();
    await alertDaily('x', 'limit', env, new Date('2026-12-25T10:00:00Z'));
    await alertDaily('x', 'limit', env, new Date('2026-12-25T20:00:00Z'));
    await alertDaily('x', 'limit', env, new Date('2026-12-26T01:00:00Z'));
    expect(sent).toHaveLength(2);
  });

  it('never pings a whole channel, and works without a webhook', async () => {
    expect(JSON.parse(alertBody('https://discord.com/api/webhooks/1/x', '@everyone')).allowed_mentions).toEqual({ parse: [] });
    expect(JSON.parse(alertBody('https://hooks.slack.com/services/x', 'hi'))).toEqual({ text: 'hi' });
    const { env, sent } = setup();
    await watchServices({ WALLETS: env.WALLETS }, async () => false, quick);
    expect(sent).toEqual([]);
  });
});
