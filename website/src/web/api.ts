// Everything the web version reads from Polymarket's public APIs, in Pulse's
// own shapes. Nothing here needs an account.
const GAMMA = "https://gamma-api.polymarket.com";
const CLOB = "https://clob.polymarket.com";
const DATA = "https://data-api.polymarket.com/v2";
export const BUILDER = "0xbf6c25151535c7ab13e362497953bb4dbd848abe07222e53bb075c936c179377";

export type Side = 0 | 1;
export type Market = {
  id: string;
  cond: string;
  question: string;
  label: string;
  names: [string, string];
  tokens: [string, string];
  p: number; // chance of the first side, 0…1
  bid?: number;
  ask?: number;
  day: number;
  vol: number;
  ends: string;
  tick: number;
  min: number;
  fee: { rate: number; exponent: number };
  kind: string;
  rules: string;
  image: string;
  open: boolean;
};
export type Team = { name: string; color?: string; logo?: string };
export type Event = {
  id: string;
  slug: string;
  title: string;
  image: string;
  ends: string;
  vol: number;
  live: boolean;
  score: string;
  period: string;
  elapsed: string;
  start: number;
  sport: string;
  tags: string[];
  teams: Team[];
  markets: Market[];
  parent?: string;
};
export type Level = { p: number; s: number };
export type Book = { bids: Level[]; asks: Level[] };
export type Point = { t: number; p: number };
export type Range = "1h" | "1d" | "1w" | "1m" | "max";

export async function json(url: string, init?: RequestInit) {
  const response = await fetch(url, { ...init, signal: AbortSignal.timeout(12000) });
  if (!response.ok) throw new Error(String(response.status));
  return response.json();
}

const list = (text: unknown): string[] => {
  if (Array.isArray(text)) return text.map(String);
  try {
    const out = JSON.parse(String(text ?? "[]"));
    return Array.isArray(out) ? out.map(String) : [];
  } catch {
    return [];
  }
};
const price = (x: unknown) => {
  const n = Number(x);
  return Number.isFinite(n) && n > 0 && n < 1 ? n : undefined;
};
/** Only Polymarket's own picture host: the page's policy blocks every other. */
const picture = (x: unknown) => {
  const url = String(x ?? "");
  return url.startsWith("https://polymarket-upload.s3.us-east-2.amazonaws.com/") ? url : "";
};

export function readMarket(m: any): Market | null {
  const tokens = list(m.clobTokenIds), names = list(m.outcomes), prices = list(m.outcomePrices).map(Number);
  if (tokens.length !== 2 || names.length !== 2 || !m.conditionId) return null;
  const bid = price(m.bestBid), ask = price(m.bestAsk);
  // The middle of a tight book is the chance; a wide one says nothing.
  const p = bid && ask && ask - bid <= 0.1 ? (bid + ask) / 2 : Number.isFinite(prices[0]) ? prices[0] : 0;
  return {
    id: String(m.id),
    cond: String(m.conditionId),
    question: String(m.question ?? "").trim(),
    label: String(m.groupItemTitle || m.question || "").trim().replace(/^Draw \(.*\)$/, "Draw"),
    names: names as [string, string],
    tokens: tokens as [string, string],
    p, bid, ask,
    day: Number(m.oneDayPriceChange) || 0,
    vol: Number(m.volume24hr) || 0,
    ends: String(m.endDate ?? ""),
    tick: Number(m.orderPriceMinTickSize) || 0.01,
    min: Number(m.orderMinSize) || 5,
    fee: { rate: m.feesEnabled ? Number(m.feeSchedule?.rate) || 0 : 0, exponent: Number(m.feeSchedule?.exponent) || 1 },
    kind: String(m.sportsMarketType ?? ""),
    rules: String(m.description ?? "").trim(),
    image: picture(m.icon || m.image),
    open: !m.closed && m.acceptingOrders !== false && m.active !== false,
  };
}

const LEAGUES: Record<string, string> = {
  nfl: "NFL", cfb: "College football", nba: "NBA", wnba: "WNBA", cbb: "College basketball", nhl: "NHL", mlb: "MLB",
  ufc: "UFC", boxing: "Boxing", tennis: "Tennis", cricket: "Cricket", "counter-strike-2": "CS2", cs2: "CS2", "dota-2": "Dota 2",
  "league-of-legends": "LoL", valorant: "Valorant", "premier-league": "Premier League", "la-liga": "LaLiga", "serie-a": "Serie A",
  bundesliga: "Bundesliga", soccer: "Soccer", basketball: "Basketball", hockey: "Hockey", esports: "Esports",
};

export function readEvent(e: any): Event | null {
  const markets = (e.markets ?? []).filter((m: any) => !m.closed).map(readMarket).filter(Boolean) as Market[];
  if (!markets.length) return null;
  const tags = (e.tags ?? []).map((t: any) => String(t.slug).toLowerCase());
  const league = Object.keys(LEAGUES).find((k) => tags.includes(k));
  return {
    id: String(e.id),
    slug: String(e.slug),
    title: String(e.title ?? "").trim(),
    image: picture(e.icon || e.image),
    ends: String(e.endDate ?? ""),
    vol: Number(e.volume24hr) || 0,
    live: !!e.live && !e.ended,
    score: String(e.score ?? ""),
    period: String(e.period ?? ""),
    elapsed: String(e.elapsed ?? ""),
    start: Date.parse(e.startTime ?? "") || 0,
    sport: league ? LEAGUES[league] : tags.includes("sports") ? "Sports" : "",
    tags,
    teams: (e.teams ?? []).slice(0, 2).map((t: any) => ({ name: String(t.alias || t.name), color: t.color, logo: picture(t.logo) })),
    markets,
    parent: e.parentEventId ? String(e.parentEventId) : undefined,
  };
}
const events = (rows: any): Event[] => (Array.isArray(rows) ? rows : []).map(readEvent).filter(Boolean) as Event[];

const LIST = `${GAMMA}/events?active=true&closed=false&order=volume24hr&ascending=false`;
/** The biggest events today. A game's extra lines live on the game's page. */
export const trending = async (tag = "") =>
  events(await json(`${LIST}&limit=${tag ? 40 : 80}${tag ? `&tag_slug=${tag}` : ""}`)).filter((e) => !e.parent);
export const liveNow = async () => events(await json(`${LIST}&live=true&limit=60`)).filter((e) => e.live && e.teams.length === 2 && !e.parent);
export const upNext = async () => {
  const at = (ms: number) => new Date(Math.floor(ms / 3e5) * 3e5).toISOString().slice(0, 19) + "Z";
  const rows = await json(`${LIST}&tag_slug=games&limit=40&start_time_min=${at(Date.now())}&start_time_max=${at(Date.now() + 36 * 36e5)}`);
  return events(rows).filter((e) => !e.live && !e.parent && e.teams.length === 2 && e.start > Date.now()).sort((a, b) => a.start - b.start);
};
export const event = async (slug: string) => events(await json(`${GAMMA}/events?slug=${encodeURIComponent(slug)}`))[0] ?? null;
export const search = async (q: string) =>
  events((await json(`${GAMMA}/public-search?q=${encodeURIComponent(q)}&limit_per_type=12&events_status=active&search_profiles=false&search_tags=false`)).events);

export async function mids(tokens: string[]): Promise<Map<string, number>> {
  const out = new Map<string, number>();
  if (!tokens.length) return out;
  const rows = await json(`${CLOB}/midpoints`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(tokens.slice(0, 200).map((token_id) => ({ token_id }))),
  });
  for (const [token, mid] of Object.entries(rows)) {
    const p = price(mid);
    if (p) out.set(token, p);
  }
  return out;
}

const levels = (rows: any, down: boolean): Level[] =>
  (rows ?? [])
    .map((r: any) => ({ p: Number(r.price), s: Number(r.size) }))
    .filter((r: Level) => r.p > 0 && r.p < 1 && r.s > 0)
    .sort((a: Level, b: Level) => (down ? b.p - a.p : a.p - b.p));
export const readBook = (b: any): Book => ({ bids: levels(b.bids, true), asks: levels(b.asks, false) });
export const book = async (token: string) => readBook(await json(`${CLOB}/book?token_id=${token}`));
/** The other side of the same book: buying No is selling Yes. */
export const flip = (b: Book): Book => ({
  bids: b.asks.map((l) => ({ p: +(1 - l.p).toFixed(6), s: l.s })),
  asks: b.bids.map((l) => ({ p: +(1 - l.p).toFixed(6), s: l.s })),
});

const BUCKET: Record<Range, number> = { "1h": 60, "1d": 300, "1w": 3600, "1m": 14400, max: 43200 };
const past = new Map<string, { at: number; points: Point[] }>();
export async function history(token: string, range: Range): Promise<Point[]> {
  const key = `${token}:${range}`, hit = past.get(key);
  if (hit && Date.now() - hit.at < 60000) return hit.points;
  const out = await json(`${DATA}/prices-history?token_id=${token}&interval=${range}&bucket_seconds=${BUCKET[range]}&limit=1000`);
  const points = (out.data ?? [])
    .map((d: any) => ({ t: Number(d.timestamp) * 1000, p: Number(d.price) }))
    .filter((d: Point) => d.t && d.p >= 0 && d.p <= 1)
    .sort((a: Point, b: Point) => a.t - b.t);
  if (past.size > 300) past.clear();
  past.set(key, { at: Date.now(), points });
  return points;
}

export type Rates = { maker: number; taker: number };
let rates: Rates | null = null;
/** What Pulse charges, as Polymarket has it on record. */
export async function builderRates(): Promise<Rates> {
  if (rates) return rates;
  const r = await json(`${CLOB}/fees/builder-fees/${BUILDER}`);
  return (rates = { maker: r.enabled ? r.builder_maker_fee_rate_bps / 1e4 : 0, taker: r.enabled ? r.builder_taker_fee_rate_bps / 1e4 : 0 });
}

export type Position = {
  token: string; cond: string; size: number; paid: number; now: number; value: number; gain: number;
  title: string; outcome: string; index: Side; image: string; event: string; redeemable: boolean;
};
export type Trade = { at: number; type: string; side: string; size: number; cash: number; price: number; title: string; outcome: string; image: string; event: string; hash: string };

/** Every page, so a big account isn't cut short; a hundred a page, ten pages. */
async function pages(path: string, most = 10) {
  const out: any[] = [];
  let cursor = "";
  for (let i = 0; i < most; i++) {
    const page = await json(`${DATA}/${path}&limit=100${cursor && `&cursor=${encodeURIComponent(cursor)}`}`);
    out.push(...(page.data ?? []));
    cursor = page.pagination?.has_more ? (page.pagination.next_cursor ?? "") : "";
    if (!cursor) break;
  }
  return out;
}
export const positions = async (user: string): Promise<Position[]> =>
  (await pages(`positions?user=${user}&status=OPEN`))
    .map((d: any) => ({
      token: String(d.token_id), cond: String(d.condition_id), size: +d.current_size || 0, paid: +d.avg_price || 0, now: +d.current_price || 0,
      value: +d.current_value || 0, gain: +d.unrealized_pnl || 0, title: String(d.title ?? ""), outcome: String(d.outcome ?? ""),
      index: (d.outcome_index === 1 ? 1 : 0) as Side, image: picture(d.icon), event: String(d.event_slug ?? ""), redeemable: !!d.redeemable,
    }))
    .filter((d) => d.size > 0.005)
    .sort((a, b) => b.value - a.value);
export const activity = async (user: string): Promise<Trade[]> =>
  (await pages(`activity?user=${user}`, 1)).map((d: any) => ({
    at: Number(d.timestamp) * 1000, type: String(d.type ?? ""), side: String(d.side ?? ""), size: +d.size || 0, cash: +d.usdc_size || 0, price: +d.price || 0,
    title: String(d.title ?? ""), outcome: String(d.outcome ?? ""), image: picture(d.icon), event: String(d.event_slug ?? ""), hash: String(d.transaction_hash ?? ""),
  }));
export const profile = async (user: string): Promise<string> => {
  const p = await json(`${GAMMA}/public-profile?address=${user}`);
  const name = String(p.name || "");
  return /^0x[0-9a-f]{40}/i.test(name) ? "" : name;
};

const RPC = "https://polygon-bor-rpc.publicnode.com", PUSD = "0xC011a7E12a19f7B1f670d46F03B03f3342E82DFB";
/** Cash in the wallet, read from the chain itself. */
export async function cash(user: string): Promise<number> {
  const data = "0x70a08231" + user.slice(2).toLowerCase().padStart(64, "0");
  const out = await json(RPC, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "eth_call", params: [{ to: PUSD, data }, "latest"] }),
  });
  if (typeof out.result !== "string" || !/^0x[0-9a-f]+$/i.test(out.result)) throw new Error("balance");
  return Number(BigInt(out.result)) / 1e6;
}

/** Whether Polymarket takes orders from here, by its own check. */
export async function region(): Promise<{ blocked: boolean; country: string }> {
  const r = await json("https://polymarket.com/api/geoblock");
  return { blocked: !!r.blocked, country: String(r.country ?? "") };
}

/**
 * One market's book, live. The socket sends the whole book, then changes; if
 * it drops, it reconnects and asks for the book again.
 */
export function watchBook(token: string, tell: (b: Book) => void): () => void {
  let socket: WebSocket | null = null, over = false, wait = 1000, beat = 0, queued = false;
  const bids = new Map<number, number>(), asks = new Map<number, number>();
  const flush = () => {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => {
      queued = false;
      if (over) return;
      const rows = (m: Map<number, number>, down: boolean) => [...m].map(([p, s]) => ({ p, s })).sort((a, b) => (down ? b.p - a.p : a.p - b.p));
      tell({ bids: rows(bids, true), asks: rows(asks, false) });
    });
  };
  const whole = (b: Book) => {
    bids.clear(); asks.clear();
    b.bids.forEach((l) => bids.set(l.p, l.s));
    b.asks.forEach((l) => asks.set(l.p, l.s));
    flush();
  };
  const take = (m: any) => {
    if (m.event_type === "book" && m.asset_id === token) return whole(readBook(m));
    if (m.event_type !== "price_change") return;
    for (const c of m.price_changes ?? []) {
      if (c.asset_id !== token) continue;
      const side = c.side === "BUY" ? bids : asks, p = Number(c.price), s = Number(c.size);
      if (s > 0) side.set(p, s); else side.delete(p);
    }
    flush();
  };
  const open = () => {
    if (over) return;
    book(token).then((b) => { if (!over && !bids.size && !asks.size) whole(b); }, () => {});
    socket = new WebSocket("wss://ws-subscriptions-clob.polymarket.com/ws/market");
    socket.onopen = () => {
      wait = 1000;
      socket!.send(JSON.stringify({ assets_ids: [token], type: "market" }));
      beat = window.setInterval(() => socket?.readyState === 1 && socket.send("PING"), 10000);
    };
    socket.onmessage = (e) => {
      if (e.data === "PONG") return;
      try {
        const out = JSON.parse(e.data);
        (Array.isArray(out) ? out : [out]).forEach(take);
      } catch { /* not for us */ }
    };
    socket.onclose = () => {
      clearInterval(beat);
      if (over) return;
      bids.clear(); asks.clear();
      setTimeout(open, wait);
      wait = Math.min(wait * 2, 20000);
    };
  };
  open();
  return () => { over = true; clearInterval(beat); socket?.close(); };
}
