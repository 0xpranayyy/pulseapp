/**
 * Crash reports and outage alerts.
 *
 * The app sends a report only when its owner says so. A report says where the
 * app stopped and on which kind of phone: no name, account, wallet or market.
 * Anything else in the body is refused, not stored.
 *
 * Alerts go to `ALERT_WEBHOOK`, a Cloudflare secret holding a Discord, Slack
 * or Telegram address. Without it everything still works and is only logged.
 */

export interface AlertStore {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
}

export interface AlertEnv {
  WALLETS?: AlertStore;
  ALERT_WEBHOOK?: string;
}

export const KINDS = ['crash', 'hang', 'memory'] as const;

export interface Report {
  kind: (typeof KINDS)[number];
  version: string;
  build: string;
  os: string;
  device: string;
  reason: string;
  /** "Pulse+1a2b": a binary and how far into it, innermost first. */
  frames: string[];
}

export const MAX_REPORT_BYTES = 8 * 1024;
const MAX_FRAMES = 40;
const DAY = 86_400;
/** What one day may store. The same store records wallets, and has a daily limit of its own. */
export const MAX_REPORTS_A_DAY = 300;

const SHAPES: Record<'version' | 'build' | 'os' | 'device' | 'reason', RegExp> = {
  version: /^[0-9.]{1,12}$/,
  build: /^[0-9.]{1,12}$/,
  os: /^[A-Za-z0-9 .()]{1,40}$/,
  device: /^[A-Za-z0-9,]{1,24}$/,
  reason: /^[A-Za-z0-9 _.,:()-]{0,80}$/,
};
const FRAME = /^[A-Za-z0-9 _.+-]{1,60}\+[0-9a-f]{1,16}$/;

/** The report, or what's wrong with it. */
export function parseReport(body: string): Report | string {
  let value: unknown;
  try {
    value = JSON.parse(body);
  } catch {
    return 'not json';
  }
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return 'not a report';
  const raw = value as Record<string, unknown>;
  const known = new Set(['kind', 'version', 'build', 'os', 'device', 'reason', 'frames']);
  if (Object.keys(raw).some((key) => !known.has(key))) return 'unknown field';
  if (!KINDS.includes(raw.kind as Report['kind'])) return 'unknown kind';
  for (const [key, shape] of Object.entries(SHAPES)) {
    if (typeof raw[key] !== 'string' || !shape.test(raw[key] as string)) return `bad ${key}`;
  }
  if (!Array.isArray(raw.frames) || raw.frames.length > MAX_FRAMES) return 'bad frames';
  if (!raw.frames.every((frame) => typeof frame === 'string' && FRAME.test(frame))) return 'bad frames';
  return raw as unknown as Report;
}

/** Reports of the same fault share this: the build, the reason and the innermost lines. */
export async function fingerprint(report: Report): Promise<string> {
  const own = report.frames.filter((frame) => frame.startsWith('Pulse'));
  const top = (own.length ? own : report.frames).slice(0, 4);
  const text = [report.kind, report.build, report.reason, ...top].join('|');
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(hash)].slice(0, 6).map((b) => b.toString(16).padStart(2, '0')).join('');
}

type Day = { total: number; groups: Record<string, { count: number; report: Report }> };

/** Files a report, and says so the first time a fault is seen and when it keeps happening. */
export async function fileReport(report: Report, env: AlertEnv, now: Date = new Date()): Promise<'new' | 'known' | 'full'> {
  const id = await fingerprint(report);
  console.log(JSON.stringify({ report: id, ...report }));
  if (!env.WALLETS) return 'known';
  const key = `reports:${now.toISOString().slice(0, 10)}`;
  const day: Day = JSON.parse((await env.WALLETS.get(key)) ?? '{"total":0,"groups":{}}');
  if (day.total >= MAX_REPORTS_A_DAY) return 'full';

  const group = (day.groups[id] ??= { count: 0, report });
  group.count += 1;
  day.total += 1;
  await env.WALLETS.put(key, JSON.stringify(day), { expirationTtl: 90 * DAY });

  const seen = `fault:${id}`;
  const isNew = group.count === 1 && (await env.WALLETS.get(seen)) === null;
  if (isNew) await env.WALLETS.put(seen, '1', { expirationTtl: 90 * DAY });
  if (isNew || group.count === 10 || group.count === 50) {
    const what = { crash: 'Crash', hang: 'Freeze', memory: 'Closed for using too much memory' }[report.kind];
    await alert(
      `${isNew ? 'New: ' : `${group.count} times today: `}${what} in Pulse ${report.version} (${report.build})\n` +
        `${report.device}, ${report.os}${report.reason ? `, ${report.reason}` : ''}\n` +
        `${report.frames.slice(0, 5).join('\n')}\nReport ${id}`,
      env,
    );
  }
  return isNew ? 'new' : 'known';
}

// MARK: Outages

/** What Pulse can't work without, and what stops when it's gone. */
export const SERVICES = [
  { name: 'Polymarket markets', stops: 'Home and search', url: 'https://gamma-api.polymarket.com/events?limit=1' },
  { name: 'Polymarket trading', stops: 'live prices and orders', url: 'https://clob.polymarket.com/time' },
  { name: 'Polymarket accounts', stops: 'Portfolio and Activity', url: 'https://data-api.polymarket.com/v2/trades?limit=1' },
  { name: 'Polymarket Perps', stops: 'Perps', url: 'https://api.perpetuals.polymarket.com/v1/info/instruments' },
  { name: 'Pulse website', stops: 'the privacy and support pages', url: 'https://www.pulseswipe.online/' },
] as const;

type Probe = (url: string) => Promise<boolean>;

const reach: Probe = async (url) => {
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(10_000), headers: { 'User-Agent': 'Mozilla/5.0' } });
    await response.body?.cancel();
    return response.status < 500 && response.status !== 404 && response.status !== 410;
  } catch {
    return false;
  }
};

/**
 * Tries every service, and again after a pause for any that failed, so one
 * dropped request wakes nobody. Speaks only when something changes.
 */
export async function watchServices(
  env: AlertEnv,
  probe: Probe = reach,
  pause: () => Promise<void> = () => new Promise((resolve) => setTimeout(resolve, 15_000)),
): Promise<string[]> {
  let failed = await failing(SERVICES, probe);
  if (failed.length) {
    await pause();
    failed = await failing(failed, probe);
  }
  const down: string[] = failed.map((service) => service.name).sort();
  const before: string[] = JSON.parse((await env.WALLETS?.get('outage')) ?? '[]');
  const gone = failed.filter((service) => !before.includes(service.name));
  const back = before.filter((name) => !down.includes(name));
  if (!gone.length && !back.length) return down;

  await env.WALLETS?.put('outage', JSON.stringify(down));
  const lines = [
    ...gone.map((service) => `Down: ${service.name}. This stops ${service.stops}.`),
    ...back.map((name) => `Back: ${name}.`),
  ];
  await alert(lines.join('\n'), env);
  return down;
}

async function failing<T extends { url: string }>(services: readonly T[], probe: Probe): Promise<T[]> {
  const up = await Promise.all(services.map((service) => probe(service.url)));
  return services.filter((_, i) => !up[i]);
}

/** Says something once a day at most, however often it happens. */
export async function alertDaily(name: string, text: string, env: AlertEnv, now: Date = new Date()): Promise<void> {
  const key = `alert:${name}:${now.toISOString().slice(0, 10)}`;
  try {
    if ((await env.WALLETS?.get(key)) != null) return;
    await env.WALLETS?.put(key, '1', { expirationTtl: 2 * DAY });
  } catch {
    // Better said twice than not at all.
  }
  await alert(text, env);
}

// MARK: Sending

/** The body each service expects. Mentions are switched off: report text comes from outside. */
export function alertBody(webhook: string, text: string): string {
  const host = new URL(webhook).hostname;
  if (host === 'discord.com' || host === 'discordapp.com') {
    return JSON.stringify({ content: text.slice(0, 1900), allowed_mentions: { parse: [] } });
  }
  return JSON.stringify({ text: text.slice(0, 3000) });
}

export async function alert(text: string, env: AlertEnv): Promise<void> {
  console.warn(JSON.stringify({ alert: text }));
  if (!env.ALERT_WEBHOOK) return;
  try {
    const response = await fetch(env.ALERT_WEBHOOK, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: alertBody(env.ALERT_WEBHOOK, text),
      signal: AbortSignal.timeout(8_000),
    });
    if (!response.ok) console.error(JSON.stringify({ alertFailed: response.status }));
  } catch {
    // Never the error itself: it can hold the webhook's address.
    console.error(JSON.stringify({ alertFailed: 'unreachable' }));
  }
}
