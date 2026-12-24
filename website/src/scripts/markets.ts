// Live questions from Polymarket's public API, with a dated snapshot for when
// it can't be reached. Prices are only ever shown as live when they are.
import snapshot from "../data/markets.json";

export type Market = {
  id: string;
  token: string;
  question: string;
  price: number; // chance of Yes, 0…1
  move: number; // points since yesterday, 0…1
  volume: number; // dollars in 24 hours
  ends: string;
};

const GAMMA =
  "https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false&limit=80";
const MIDS = "https://clob.polymarket.com/midpoints";

// A product page shouldn't use wars, elections or anyone's death as decoration.
const SKIP_TAGS = /politic|geopolitic|election|military|world|israel|iran|ukraine|cuba|venezuela|mentions/;
const SKIP_WORDS = /\b(war|strikes?|ceasefire|invade|killed?|dies?|death|dead|attack|nuclear|president|arrest|custody|jesus)\b/i;
const KEEP_TAGS = /^(crypto|bitcoin|ethereum|tech|ai|economy|fed|business|finance|sports|movies|music|science|space|pop-culture|culture)$/;

export function pick(events: any[]): Market[] {
  const found: Market[] = [];
  const subjects: Record<string, number> = {};
  for (const event of events) {
    const tags: string[] = (event.tags ?? []).map((t: any) => String(t.slug));
    const isFed = tags.includes("fed");
    if (!tags.some((t) => KEEP_TAGS.test(t))) continue;
    if (!isFed && tags.some((t) => SKIP_TAGS.test(t))) continue;
    const market = (event.markets ?? [])
      .filter((m: any) => {
        if (m.closed || m.sportsMarketType || m.outcomes !== '["Yes", "No"]') return false;
        const p = Number(JSON.parse(m.outcomePrices ?? "[0]")[0]);
        return p >= 0.12 && p <= 0.9 && m.question.length <= 78 && !SKIP_WORDS.test(m.question);
      })
      .sort((a: any, b: any) => (b.volume24hr ?? 0) - (a.volume24hr ?? 0))[0];
    if (!market) continue;
    // One subject shouldn't fill the page: two questions each at most.
    const subject = market.question.match(/bitcoin|ethereum|musk|the fed|rental price/i)?.[0].toLowerCase();
    if (subject) {
      if ((subjects[subject] ?? 0) >= 2) continue;
      subjects[subject] = (subjects[subject] ?? 0) + 1;
    }
    found.push({
      id: String(market.id),
      token: JSON.parse(market.clobTokenIds)[0],
      question: market.question.trim(),
      price: Number(JSON.parse(market.outcomePrices)[0]),
      move: Number(market.oneDayPriceChange ?? 0),
      volume: Number(market.volume24hr ?? 0),
      ends: market.endDate ?? event.endDate ?? "",
    });
  }
  return found.slice(0, 9);
}

type State = { markets: Market[]; at: Date; live: boolean };
export const state: State = {
  markets: snapshot.markets as Market[],
  at: new Date(snapshot.at),
  live: false,
};

const listeners = new Set<(s: State) => void>();
export function onMarkets(fn: (s: State) => void) {
  listeners.add(fn);
  fn(state);
}
const tell = () => listeners.forEach((fn) => fn(state));

async function json(url: string, init?: RequestInit) {
  const response = await fetch(url, { ...init, signal: AbortSignal.timeout(8000) });
  if (!response.ok) throw new Error(String(response.status));
  return response.json();
}

async function refreshPrices() {
  const mids = await json(MIDS, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(state.markets.map((m) => ({ token_id: m.token }))),
  });
  state.markets = state.markets.map((m) => {
    const mid = Number(mids[m.token]);
    return mid > 0 && mid < 1 ? { ...m, price: mid } : m;
  });
  state.at = new Date();
}

export async function start() {
  try {
    const markets = pick(await json(GAMMA));
    if (markets.length < 5) throw new Error("too few questions");
    state.markets = markets;
    state.at = new Date();
    state.live = true;
    await refreshPrices().catch(() => {});
    tell();
  } catch {
    return; // The snapshot stays, labelled with its own time.
  }
  setInterval(() => {
    if (document.hidden) return;
    refreshPrices().then(tell, () => {});
  }, 15000);
}

export const percent = (p: number) =>
  p > 0.99 ? ">99%" : p < 0.01 ? "<1%" : `${Math.round(p * 100)}%`;
export const cents = (p: number) => `${Number((p * 100).toFixed(1))}¢`;
export const dollars = (n: number) =>
  n.toLocaleString("en-US", { style: "currency", currency: "USD" });
export const compact = (n: number) =>
  "$" + Intl.NumberFormat("en-US", { notation: "compact", maximumFractionDigits: 1 }).format(n);
export const clock = (d: Date) =>
  d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
