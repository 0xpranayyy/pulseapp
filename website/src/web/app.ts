// Pulse on the web: Home, Live, a market, Portfolio, search and the ticket.
import { html, nothing, render, svg } from "lit-html";
import { live as bound } from "lit-html/directives/live.js";
import { repeat } from "lit-html/directives/repeat.js";
import { tones } from "../scripts/tones";
import * as api from "./api";
import type { Book, Event, Market, Point, Range, Side } from "./api";
import { account, onAccount, openLast, signOut, start as startAccount, TRADING, watchWallet } from "./account";
import "./axis";
import { ago, big, cents, clock, count, day, pair, pct, signed, usd, when } from "./format";
import { icon, mark } from "./icons";
import { signIn, signInDialog } from "./signin";
import { ticket, ticketState as tk, resetTicket } from "./ticket";

type View = "home" | "live" | "portfolio" | "market";
type Load = "loading" | "ready" | "failed";
const TOPICS: [string, string][] = [["", "All"], ["sports", "Sports"], ["crypto", "Crypto"], ["economy", "Economy"], ["tech", "Tech"], ["pop-culture", "Culture"], ["politics", "Politics"], ["world", "World"]];
const RANGES: [Range, string][] = [["1h", "1H"], ["1d", "1D"], ["1w", "1W"], ["1m", "1M"], ["max", "All"]];

export const s = {
  view: "home" as View,
  topic: "",
  lists: new Map<string, { at: number; state: Load; rows: Event[] }>(),
  live: { state: "loading" as Load, rows: [] as Event[], next: [] as Event[] },
  slug: "",
  state: "loading" as Load,
  event: null as Event | null,
  more: [] as Event[],
  id: "",
  range: "1d" as Range,
  points: [] as Point[],
  book: { bids: [], asks: [] } as Book,
  booked: false,
  look: null as { p: number; t: number } | null,
  allRules: false,
  open: new Set<string>(),
  sheet: false,
  tab: "positions" as "positions" | "orders" | "history",
  find: null as null | { q: string; rows: Event[]; state: Load; on: number },
  sparks: new Map<string, number[]>(),
  offline: !navigator.onLine,
};
export const market = (): Market | null => s.event?.markets.find((m) => m.id === s.id) ?? null;
export const sideBook = (): Book => (tk.side ? api.flip(s.book) : s.book);
/** The chance right now: the middle of a live book, or the last list price. */
export const chance = (): number => {
  const m = market(), bid = s.book.bids[0]?.p, ask = s.book.asks[0]?.p;
  return bid && ask && ask - bid <= 0.1 ? (bid + ask) / 2 : (m?.p ?? 0.5);
};

// ── Saved markets, on this device only ─────────────────────────────────────
type Saved = { slug: string; id: string; name: string; token: string; p: number };
const read = (): Saved[] => {
  try {
    const out = JSON.parse(localStorage.getItem("pulse.watch") ?? "[]");
    return Array.isArray(out) ? out.filter((w) => w && typeof w.slug === "string" && typeof w.token === "string" && typeof w.name === "string").slice(0, 40) : [];
  } catch { return []; }
};
let saved = read();
const keep = () => { try { localStorage.setItem("pulse.watch", JSON.stringify(saved)); } catch { /* private window */ } };
const isSaved = (id: string) => saved.some((w) => w.id === id);
function toggleSaved(e: Event, m: Market) {
  saved = isSaved(m.id) ? saved.filter((w) => w.id !== m.id) : [{ slug: e.slug, id: m.id, name: e.markets.length > 1 ? `${m.label}: ${e.title}` : e.title, token: m.tokens[0], p: m.p }, ...saved].slice(0, 40);
  keep();
  update();
}

// ── Going places ───────────────────────────────────────────────────────────
const link = (to: Record<string, string>) => {
  const q = new URLSearchParams(Object.entries(to).filter(([, v]) => v)).toString();
  return `/trade${q ? `?${q}` : ""}`;
};
const toMarket = (slug: string, id = "") => link({ market: slug, option: id });
let stop: (() => void) | null = null;

function route() {
  const q = new URLSearchParams(location.search), slug = q.get("market") ?? "", view = q.get("view") ?? "";
  const next: View = slug ? "market" : view === "live" || view === "portfolio" ? view : "home";
  const moved = next !== s.view || slug !== s.slug;
  s.view = next;
  s.topic = TOPICS.some(([t]) => t === q.get("topic")) ? q.get("topic")! : "";
  s.look = null;
  s.sheet = false;
  if (next === "market") {
    if (slug !== s.slug) openEvent(slug, q.get("option") ?? "");
    else if (s.event) choose(q.get("option") ?? "", false);
  } else {
    stop?.(); stop = null;
    s.slug = ""; s.event = null;
  }
  if (next === "home") loadList(s.topic);
  if (next === "live") loadLive();
  if (next === "portfolio") openLast();
  document.title = `${{ home: "Markets", live: "Live", portfolio: "Portfolio", market: s.event?.title ?? "Market" }[next]} | Pulse`;
  if (moved) scrollTo({ top: 0, behavior: "instant" });
  update();
}
export function go(url: string) {
  if (s.find) closeFind();
  if (url !== location.pathname + location.search) history.pushState(null, "", url);
  route();
}
addEventListener("popstate", route);
document.addEventListener("click", (e) => {
  const a = (e.target as Element).closest?.("a");
  if (!a || e.defaultPrevented || e.button || e.metaKey || e.ctrlKey || e.shiftKey || a.target || a.origin !== location.origin || a.pathname !== "/trade") return;
  e.preventDefault();
  go(a.pathname + a.search);
});

// ── Loading ────────────────────────────────────────────────────────────────
async function loadList(topic: string) {
  const hit = s.lists.get(topic);
  if (hit?.state === "loading" || (hit?.state === "ready" && Date.now() - hit.at < 60000)) return;
  if (!hit || hit.state === "failed") s.lists.set(topic, { at: 0, state: "loading", rows: hit?.rows ?? [] });
  update();
  try {
    const rows = await api.trending(topic);
    s.lists.set(topic, { at: Date.now(), state: "ready", rows });
    if (!topic) sparks(rows);
    else if (s.topic === topic) sparks(rows);
  } catch {
    s.lists.set(topic, { at: 0, state: hit?.rows.length ? "ready" : "failed", rows: hit?.rows ?? [] });
  }
  update();
}
async function loadLive() {
  const [on, next] = await Promise.allSettled([api.liveNow(), api.upNext()]);
  if (on.status === "fulfilled") {
    // Games keep their places, so nothing moves under a pointer.
    const was = new Map(s.live.rows.map((e, i) => [e.id, i]));
    s.live.rows = on.value.sort((a, b) => (was.get(a.id) ?? 1e3) - (was.get(b.id) ?? 1e3) || b.vol - a.vol);
  }
  if (next.status === "fulfilled") s.live.next = next.value;
  s.live.state = on.status === "fulfilled" || s.live.rows.length ? "ready" : "failed";
  update();
}
/** Four at a time, only for rows people can see first. */
async function sparks(rows: Event[]) {
  const todo = rows.filter((e) => !isGame(e)).slice(0, 24).map((e) => main(e)).filter((m) => !s.sparks.has(m.tokens[0]));
  await Promise.all([0, 1, 2, 3].map(async () => {
    for (let m = todo.shift(); m; m = todo.shift()) {
      try { s.sparks.set(m.tokens[0], (await api.history(m.tokens[0], "1w")).map((d) => d.p)); update(); } catch { /* the row does without */ }
    }
  }));
}

async function openEvent(slug: string, id: string) {
  stop?.(); stop = null;
  Object.assign(s, { slug, state: "loading", event: null, more: [], id: "", points: [], book: { bids: [], asks: [] }, booked: false, allRules: false });
  s.open.clear();
  // Shown at once when a list already has it; the full page follows.
  const known = [...s.lists.values()].flatMap((l) => l.rows).concat(s.live.rows, s.live.next).find((e) => e.slug === slug);
  if (known) { s.event = known; s.state = "ready"; choose(id, true); }
  update();
  try {
    const e = await api.event(slug);
    if (s.slug !== slug) return;
    if (!e) throw new Error("gone");
    s.event = e;
    s.state = "ready";
    document.title = `${e.title} | Pulse`;
    if (!s.id || !e.markets.some((m) => m.id === s.id)) choose(id, true);
  } catch {
    if (s.slug === slug && !s.event) s.state = "failed";
  }
  update();
}
function choose(id: string, first: boolean) {
  const e = s.event;
  if (!e) return;
  const next = e.markets.find((m) => m.id === id) ?? main(e);
  if (next.id === s.id) return;
  s.id = next.id;
  s.book = { bids: [], asks: [] };
  s.booked = false;
  s.points = [];
  s.look = null;
  resetTicket(first);
  stop?.();
  const token = next.tokens[0];
  stop = api.watchBook(token, (b) => { if (market()?.tokens[0] === token) { s.book = b; s.booked = true; update(); } });
  loadPoints();
}
async function loadPoints() {
  const m = market(), range = s.range;
  if (!m) return;
  try {
    const points = await api.history(m.tokens[0], range);
    if (market()?.id === m.id && s.range === range) { s.points = points; update(); }
  } catch { /* the chart keeps what it has */ }
}

// Prices in lists follow the exchange, one request for all of them.
let turn = 0;
setInterval(async () => {
  if (document.hidden || s.offline) return;
  turn++;
  if (s.view === "live" || s.view === "home") { if (turn % 2 === 0) loadLive(); }
  if (s.view === "home" && turn % 6 === 0) loadList(s.topic);
  if (s.view === "market" && s.event && isGame(s.event) && turn % 2 === 0) {
    const slug = s.slug;
    api.event(slug).then((e) => { if (e && s.slug === slug) { s.event = e; update(); } }, () => {});
  }
  const shown = s.view === "home" ? (s.lists.get(s.topic)?.rows ?? []).slice(0, 40).map(main) : s.view === "market" && s.event ? s.event.markets.slice(0, 120) : [];
  const tokens = [...new Set([...shown.map((m) => m.tokens[0]), ...saved.map((w) => w.token)])];
  if (!tokens.length) return;
  try {
    const mids = await api.mids(tokens);
    for (const m of shown) m.p = mids.get(m.tokens[0]) ?? m.p;
    for (const w of saved) w.p = mids.get(w.token) ?? w.p;
    keep();
    update();
  } catch { /* next time */ }
}, 7000);
addEventListener("online", () => { s.offline = false; route(); });
addEventListener("offline", () => { s.offline = true; update(); });

// ── Reading an event ───────────────────────────────────────────────────────
export const isGame = (e: Event) => e.teams.length === 2;
const winners = (e: Event) => {
  const lines = e.markets.filter((m) => m.kind === "moneyline");
  return lines.length ? lines : [];
};
/** The market an event is about: a game's winner, else its leading answer. */
export function main(e: Event): Market {
  const w = winners(e);
  if (w.length) return w.reduce((a, b) => (b.p > a.p ? b : a));
  const open = e.markets.filter((m) => m.open && m.p > 0.005 && m.p < 0.995);
  return (open.length ? open : e.markets).reduce((a, b) => (e.markets.length > 1 && /by|hit|above|reach/i.test(e.title) ? (b.vol > a.vol ? b : a) : b.p > a.p ? b : a));
}
/** Both teams' chances, whichever way Polymarket wrote the market. */
function odds(e: Event): { a: number; b: number; draw?: number } | null {
  const w = winners(e), same = (x: string, y: string) => !!x && !!y && (x.toLowerCase().includes(y.toLowerCase()) || y.toLowerCase().includes(x.toLowerCase()));
  if (!w.length) return null;
  const [one, two] = e.teams.map((t) => t.name);
  if (w.length === 1) {
    const away = same(w[0].names[0], two) && !same(w[0].names[0], one);
    return { a: away ? 1 - w[0].p : w[0].p, b: away ? w[0].p : 1 - w[0].p };
  }
  const tie = w.find((m) => /^draw/i.test(m.label)), rest = w.filter((m) => m !== tie);
  const a = rest.find((m) => same(m.label, one)) ?? rest[0], b = rest.find((m) => m !== a);
  return a && b ? { a: a.p, b: b.p, draw: tie?.p } : null;
}
function moment(e: Event) {
  if (!e.live) return { head: e.start ? clock(e.start) : "Soon", note: e.start ? when(e.start) : "" };
  const part = e.score.includes("|") ? e.score.split("|")[1] : e.score.split(",").pop()!.trim(), map = e.period.match(/^(\d)\/(\d)$/), set = e.period.match(/^S(\d)$/);
  return {
    head: /^\d+-\d+$/.test(part) ? part.replace("-", "–") : "Live",
    note: map ? `Map ${map[1]} of ${map[2]}` : set ? `Set ${set[1]}` : e.period === "HT" ? "Half time" : /^sus/i.test(e.period) ? "Paused" : e.tags.includes("soccer") && e.elapsed ? `${e.elapsed}′` : [e.period, e.elapsed].filter(Boolean).join(" · ") || "In play",
  };
}
const KINDS: Record<string, string> = { moneyline: "Winner", spreads: "Spread", totals: "Total", team_totals: "Team totals", first_half_moneyline: "First half winner", first_half_spreads: "First half spread", first_half_totals: "First half total", both_teams_to_score: "Both teams to score" };
const kind = (k: string) => KINDS[k] ?? (k ? k.replace(/^(nba|nfl|nhl|mlb|cfb|cbb|soccer)_/, "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase()) : "Markets");
function groups(e: Event): [string, Market[]][] {
  const out = new Map<string, Market[]>();
  for (const m of e.markets) out.set(kind(m.kind), [...(out.get(kind(m.kind)) ?? []), m]);
  const order = ["Winner", "Spread", "Total", "Markets"];
  return [...out].sort((a, b) => ((order.indexOf(a[0]) + 1 || 9) - (order.indexOf(b[0]) + 1 || 9)) || b[1].reduce((n, m) => n + m.vol, 0) - a[1].reduce((n, m) => n + m.vol, 0));
}

// ── Pieces ─────────────────────────────────────────────────────────────────
const art = (url: string, size = "") => (url ? html`<img class="art ${size}" src=${url} alt="" loading="lazy" decoding="async" @error=${(e: any) => e.target.classList.add("gone")} />` : html`<span class="art ${size} none">${mark(18, 62)}</span>`);
const points = (n: number) => { const v = Math.round(n * 100); return v ? html`<span class=${v > 0 ? "up" : "down"}>${v > 0 ? "▲" : "▼"} ${Math.abs(v)}</span>` : html`<span class="flat">0</span>`; };
const spark = (m: Market) => {
  const v = s.sparks.get(m.tokens[0]);
  if (!v || v.length < 8) return html`<i class="spark"></i>`;
  const lo = Math.min(...v), hi = Math.max(...v), r = Math.max(hi - lo, 0.04), mid = (hi + lo) / 2, at = v.map((y, i) => `${((i / (v.length - 1)) * 106 + 2).toFixed(1)},${(15 - ((y - mid) / r) * 24).toFixed(1)}`);
  const [x, y] = at[at.length - 1].split(",");
  return svg`<svg class="spark" viewBox="0 0 112 30" aria-hidden="true"><polyline points=${at.join(" ")} /><circle cx=${x} cy=${y} r="2.6" /></svg>`;
};
const say = (title: string, note: string, again?: () => void, pip = "sleeping") => html`<div class="say">
  <img src="/pip/sticker-${pip}.webp" alt="" width="132" height="132" /><h2>${title}</h2><p>${note}</p>
  ${again ? html`<button class="solid" @click=${again}>Try again</button>` : nothing}</div>`;
const wrong = (again: () => void) => (s.offline ? say("You’re offline.", "Pulse will carry on when your connection is back.") : say("That didn’t load.", "Polymarket didn’t answer. It’s usually back in a moment.", again));

function match(e: Event, size = "") {
  const o = odds(e), m = moment(e), c = tones(e.teams[0].color, e.teams[1].color);
  if (!o) return nothing;
  const total = o.a + o.b + (o.draw ?? 0), [pa, pb] = o.draw === undefined ? pair(o.a) : [pct(o.a), pct(o.b)];
  const said = `${e.teams[0].name} ${pa}, ${e.teams[1].name} ${pb}${o.draw === undefined ? "" : `, draw ${pct(o.draw)}`}. ${e.live ? `Live, ${m.head}` : `${m.note}, ${m.head}`}`;
  // Drawn once in each colour and cut at the odds, so words change colour where the cut crosses them.
  const face = (k: string) => html`<span class="tone tone-${k}" aria-hidden="true"><span class="m-top">${e.live ? html`<i class="on"></i>Live` : m.note}<em>${e.sport}</em></span>
    <span class="m-side">${e.teams[0].logo ? html`<img src=${e.teams[0].logo} alt="" loading="lazy" />` : nothing}<span>${e.teams[0].name}</span><b>${pa}</b></span>
    <span class="m-mid"><b>${m.head}</b>${e.live ? html`<span>${m.note}</span>` : nothing}${o.draw === undefined ? nothing : html`<span>Draw ${pct(o.draw)}</span>`}</span>
    <span class="m-side">${e.teams[1].logo ? html`<img src=${e.teams[1].logo} alt="" loading="lazy" />` : nothing}<span>${e.teams[1].name}</span><b>${pb}</b></span></span>`;
  return html`<a class="match ${size}" href=${toMarket(e.slug)} aria-label=${said} style="--a:${c[0].bg};--ai:${c[0].ink};--b:${c[1].bg};--bi:${c[1].ink};--pa:${(o.a / total) * 100}%;--pb:${(o.b / total) * 100}%">${face("a")}${face("b")}${o.draw === undefined ? nothing : face("d")}</a>`;
}

const NOT_LEAD = /\b(war|strikes?|ceasefire|invade|killed?|dies?|death|dead|attack|nuclear|arrest|custody)\b/i;
function home() {
  const l = s.lists.get(s.topic), rows = l?.rows ?? [];
  const games = (s.topic === "" || s.topic === "sports" ? s.live.rows : []).filter((e) => odds(e)).slice(0, 3);
  const plain = rows.filter((e) => !isGame(e));
  const lead = plain.find((e) => { const m = main(e); return m.p > 0.2 && m.p < 0.8 && m.names[0] === "Yes" && !NOT_LEAD.test(e.title) && m.question.length < 84; });
  const rest = (s.topic === "sports" ? rows : plain).filter((e) => e !== lead).slice(0, 40);
  return html`<main class="home" id="main">
    <div class="top"><h1>${s.topic ? TOPICS.find(([t]) => t === s.topic)![1] : "Moving now"}</h1>
      <nav class="cats" aria-label="Topics">${TOPICS.map(([t, n]) => html`<a href=${link({ topic: t })} aria-current=${t === s.topic ? "page" : nothing}>${n}</a>`)}</nav></div>
    ${!l || (l.state === "loading" && !rows.length) ? skeleton() : l.state === "failed" ? wrong(() => loadList(s.topic)) : !rows.length ? say("Nothing here right now.", "Try another topic, or search for something.") : html`
      ${lead ? leadCard(lead) : nothing}
      ${games.length ? html`<section class="strip"><h2>Live now <a href=${link({ view: "live" })}>See all ${s.live.rows.length}</a></h2><div>${repeat(games, (e) => e.id, (e) => match(e))}</div></section>` : nothing}
      <section class="table" role="table" aria-label="Trending markets">
        <div class="th" role="row"><span role="columnheader">Trending</span><span role="columnheader">Week</span><span role="columnheader">Today</span><span role="columnheader">Traded today</span><span role="columnheader">Chance</span></div>
        ${repeat(rest, (e) => e.id, row)}
      </section>`}
  </main>${aside(rows)}`;
}
function row(e: Event) {
  const m = main(e), many = e.markets.length > 1, yes = m.names[0] === "Yes";
  return html`<div class="tr" role="row">
    ${art(e.image)}
    <a class="tq" role="cell" href=${toMarket(e.slug, m.id)}><span>${e.title}</span>${many || !yes ? html`<em>${yes ? m.label : m.names[m.p >= 0.5 ? 0 : 1]}</em>` : nothing}</a>
    <span role="cell" class="week">${spark(m)}</span><span role="cell" class="day">${points(m.day)}</span><span role="cell" class="vol">${big(e.vol)}</span>
    <span class="quick"><a href=${toMarket(e.slug, m.id)} @click=${() => { tk.want = 0; }}>${yes ? "Yes" : m.names[0]} ${cents(m.ask ?? m.p)}</a><a href=${toMarket(e.slug, m.id)} @click=${() => { tk.want = 1; }}>${yes ? "No" : m.names[1]} ${cents(1 - (m.bid ?? m.p))}</a></span>
    <b role="cell">${pct(yes ? m.p : Math.max(m.p, 1 - m.p))}</b></div>`;
}
/** One market leads, as the mark itself: its words change colour at the price. */
function leadCard(e: Event) {
  const m = main(e), v = Math.round(m.day * 100), cut = Math.min(88, Math.max(12, m.p * 100));
  const face = (k: string) => html`<div class="face ${k}" aria-hidden=${k === "rest" ? "true" : nothing}><h2>${m.question}</h2><p>${v ? `${v > 0 ? "Up" : "Down"} ${Math.abs(v)} ${Math.abs(v) === 1 ? "point" : "points"} in a day, ` : ""}${big(e.vol)} traded</p><strong>${pct(m.p)}</strong></div>`;
  return html`<section class="lead" style="--c:${cut}%">${face("fill")}${face("rest")}
    <a class="cover" href=${toMarket(e.slug, m.id)} aria-label="Open: ${m.question}"></a>
    <a class="yb" href=${toMarket(e.slug, m.id)} @click=${() => { tk.want = 0; }}>Yes ${cents(m.ask ?? m.p)}</a><a class="nb" href=${toMarket(e.slug, m.id)} @click=${() => { tk.want = 1; }}>No ${cents(1 - (m.bid ?? m.p))}</a></section>`;
}
function aside(rows: Event[]) {
  const movers = rows.filter((e) => !isGame(e)).map((e) => ({ e, m: main(e) })).filter(({ m }) => Math.abs(m.day) >= 0.03 && m.p > 0.02 && m.p < 0.98).sort((a, b) => Math.abs(b.m.day) - Math.abs(a.m.day)).slice(0, 5);
  return html`<aside class="panel">
    ${account.wallet ? html`<h2 class="lab">${account.mine ? "Your money" : `Viewing ${account.name}`}</h2><p class="amt small">${account.value === null ? "–" : usd(account.value)}</p>
      ${account.positions?.length ? html`<p class=${account.gain >= 0 ? "up" : "down"}>${signed(account.gain)} on open positions</p><div class="held">${account.positions.slice(0, 4).map((h) => html`<a href=${toMarket(h.event)}>${art(h.image)}<span>${h.title}</span><b>${usd(h.value)}</b><em class=${h.gain >= 0 ? "up" : "down"}>${signed(h.gain)}</em></a>`)}</div>` : html`<p class="quiet">No open positions yet.</p>`}`
      : html`<div class="hello"><img src="/pip/hello.webp" alt="" width="200" height="200" /><h2>${TRADING ? "Trade from here, too." : "Your positions, on a big screen."}</h2><p>${TRADING ? "Sign in with the account you use in the app." : "Paste your Polymarket address to see them. It’s read only."}</p>
        ${TRADING ? html`<button class="solid" @click=${signIn}>Sign in</button>` : html`<a class="solid" href=${link({ view: "portfolio" })}>See a portfolio</a>`}</div>`}
    ${movers.length ? html`<section class="movers"><h2 class="lab">Moved most today</h2>${movers.map(({ e, m }) => html`<a href=${toMarket(e.slug, m.id)}><span><span>${e.title}</span>${e.markets.length > 1 ? html`<em>${m.label}</em>` : nothing}</span>${points(m.day)}<b>${pct(m.p)}</b></a>`)}</section>` : nothing}
  </aside>`;
}

function livePage() {
  const { rows, next, state } = s.live, on = rows.filter((e) => odds(e)), soon = next.filter((e) => odds(e)).slice(0, 18);
  return html`<main class="livep" id="main"><div class="top"><h1>Live</h1><p class="quiet">${on.length ? `${on.length} ${on.length === 1 ? "game" : "games"} on now` : ""}</p></div>
    ${state === "loading" ? html`<div class="grid">${[1, 2, 3, 4, 5, 6].map(() => html`<i class="sk match"></i>`)}</div>` : state === "failed" ? wrong(loadLive) : html`
      ${on.length ? html`<div class="grid">${repeat(on, (e) => e.id, (e) => match(e))}</div>` : say("Nothing live right now.", soon.length ? "These start next." : "Games appear here as they begin.", undefined, "watching")}
      ${soon.length ? html`<h2 class="mid">Up next</h2><div class="grid">${repeat(soon, (e) => e.id, (e) => match(e))}</div>` : nothing}`}
  </main>`;
}

function marketPage() {
  const e = s.event, m = market();
  if (s.state === "failed") return html`<main class="mk" id="main">${s.offline ? wrong(() => {}) : say("We couldn’t find that market.", "It may have closed. Closed markets stay in your history.", () => openEvent(s.slug, ""))}</main>`;
  if (!e || !m) return html`<main class="mk" id="main"><i class="sk title"></i><i class="sk figure"></i><i class="sk chart"></i></main><aside class="panel"><i class="sk seg"></i><i class="sk figure"></i><i class="sk chart"></i></aside>`;
  const game = isGame(e), yn = m.names[0] === "Yes", p = tk.side ? 1 - chance() : chance(), seen = s.look ? (tk.side ? 1 - s.look.p : s.look.p) : p;
  const base = s.points[0]?.p, now = chance(), change = base === undefined ? null : Math.round((tk.side ? base - now : now - base) * 100);
  const span = { "1h": "in an hour", "1d": "in a day", "1w": "in a week", "1m": "in a month", max: "since it opened" }[s.range];
  const name = yn ? m.names[tk.side] : m.names[tk.side], gs = groups(e);
  return html`<main class="mk" id="main">
    ${game ? match(e, "wide") : html`<header class="mh">${art(m.image || e.image, "large")}<div><h1>${e.title}</h1><p class="quiet">${big(e.vol)} traded today${m.ends ? `, ends ${day(m.ends)}` : ""}</p></div></header>`}
    <div class="fig"><strong>${pct(seen)}</strong><p><span>${s.look ? new Date(s.look.t).toLocaleString([], { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : html`chance of ${name}${e.markets.length > 1 ? html`<em>${m.label}</em>` : nothing}`}</span>
      ${!s.look && change !== null ? html`<span class=${change > 0 ? "up" : change < 0 ? "down" : "quiet"}>${change ? `${change > 0 ? "up" : "down"} ${Math.abs(change)} ${Math.abs(change) === 1 ? "point" : "points"} ${span}` : `level ${span}`}</span>` : nothing}</p>
      <div class="tools"><button aria-pressed=${isSaved(m.id)} aria-label="Save to watchlist" @click=${() => toggleSaved(e, m)}>${icon("star", 21)}</button><button aria-label="Copy link" @click=${share}>${icon("link", 21)}</button></div>
      <div class="ranges" role="group" aria-label="Chart range">${RANGES.map(([r, n]) => html`<button aria-pressed=${r === s.range} @click=${() => { s.range = r; loadPoints(); update(); }}>${n}</button>`)}</div></div>
    <pulse-axis .range=${s.range} .now=${now} .points=${s.points} .book=${s.book} .side=${tk.side} .verb=${tk.act === "buy" ? "Buy" : "Sell"} .limit=${tk.kind === "limit" && tk.limit ? (tk.side ? 1 - tk.limit : tk.limit) : null}
      @look=${(ev: CustomEvent) => { s.look = ev.detail; update(); }} @limit=${(ev: CustomEvent) => { tk.setLimit(tk.side ? 1 - ev.detail : ev.detail, m); }}></pulse-axis>
    <div class="under">
      <section class="lines">${e.markets.length === 1 ? nothing : gs.map(([g, ms]) => group(e, g, ms, gs.length))}</section>
      <section class="rules"><h2>How it resolves</h2><p class=${s.allRules ? "" : "short"}>${m.rules || "Polymarket hasn’t published rules for this market."}</p>${m.rules.length > 260 ? html`<button class="more" @click=${() => { s.allRules = !s.allRules; update(); }}>${s.allRules ? "Show less" : "Read the full rules"}</button>` : nothing}</section>
    </div>
  </main>${ticket(e, m)}
  <div class="reach">${([0, 1] as Side[]).map((i) => { const at = i ? (s.book.bids[0] ? 1 - s.book.bids[0].p : 1 - (m.bid ?? m.p)) : (s.book.asks[0]?.p ?? m.ask ?? m.p); return html`<button @click=${() => { tk.setSide(i); s.sheet = true; update(); }}><span>${m.names[i]}</span><b>${cents(at)}</b></button>`; })}</div>
  <button class="veil" aria-label="Close the ticket" tabindex="-1" ?hidden=${!s.sheet} @click=${closeSheet}></button>`;
}
function group(e: Event, name: string, ms: Market[], of: number) {
  const open = s.open.has(name), few = of === 1 ? 8 : name === "Winner" ? 4 : 3;
  const sorted = [...ms].sort((a, b) => (ms.some((m) => m.kind) && ms[0].kind !== "moneyline" ? b.vol - a.vol : b.p - a.p)), at = sorted.findIndex((m) => m.id === s.id);
  const shown = open ? sorted : sorted.slice(0, Math.max(few, at + 1 > few + 6 ? few : at + 1));
  return html`<div class="group">${of > 1 || name !== "Markets" ? html`<h2>${name}</h2>` : nothing}
    ${shown.map((m) => { const yes = m.names[0] === "Yes"; return html`<div class="line" aria-current=${m.id === s.id ? "true" : nothing}>
      <a href=${toMarket(e.slug, m.id)} data-stay><span>${m.label}</span></a>
      <button @click=${() => pick(e, m, 0)}>${yes ? "Yes" : m.names[0]}<b>${cents(m.ask ?? m.p)}</b></button><button @click=${() => pick(e, m, 1)}>${yes ? "No" : m.names[1]}<b>${cents(1 - (m.bid ?? m.p))}</b></button>
      <b class="ch">${pct(m.p)}</b></div>`; })}
    ${ms.length > shown.length || open ? html`<button class="more" @click=${() => { open ? s.open.delete(name) : s.open.add(name); update(); }}>${open ? "Show less" : `${ms.length - shown.length} more`}</button>` : nothing}</div>`;
}
function pick(e: Event, m: Market, side: Side) {
  tk.want = side;
  if (innerWidth <= 860) queueMicrotask(() => { s.sheet = true; update(); });
  if (m.id === s.id) tk.setSide(side); else history.replaceState(null, "", toMarket(e.slug, m.id)), route();
}
export const closeSheet = () => { s.sheet = false; tk.receipt = null; update(); };
let shared = 0;
async function share(ev: globalThis.Event) {
  const b = ev.currentTarget as HTMLElement;
  try { await navigator.clipboard.writeText(location.href); toast("Link copied"); } catch { toast("Copy the address from your browser"); }
  b.blur();
}
let words = "";
export function toast(text: string) {
  words = text;
  clearTimeout(shared);
  shared = window.setTimeout(() => { words = ""; update(); }, 2600);
  update();
}

function portfolio() {
  if (!account.wallet) return html`<main class="pf door" id="main"><div><img src="/pip/sticker-reading.webp" alt="" width="150" height="150" /><h1>See any portfolio.</h1><p>Paste a Polymarket address to see its cash, positions and history. It’s read only: nothing can be traded or moved.</p>
    <form @submit=${(ev: SubmitEvent) => { ev.preventDefault(); watchWallet(String(new FormData(ev.target as HTMLFormElement).get("address") ?? "")); }}><input name="address" placeholder="0x…" aria-label="Polymarket address" autocomplete="off" autocapitalize="off" spellcheck="false" /><button class="solid">View</button></form>
    <p class="err" role="alert">${account.error}</p>${TRADING ? html`<p class="quiet">Have a Pulse account? <button class="more" @click=${signIn}>Sign in</button></p>` : html`<p class="quiet">On polymarket.com, open your profile menu to copy yours.</p>`}</div></main>`;
  const held = account.positions, tint = ["#a797ff", "#bcb0ff", "#d1c9ff", "#e6e2ff"], top = (held ?? []).slice(0, 4), others = (held ?? []).slice(4).reduce((n, h) => n + h.value, 0);
  const wide = (v: number) => Math.max(v / Math.max(1, account.value ?? 1), 0.04);
  return html`<main class="pf" id="main">
    <header><div><p class="quiet">${account.mine ? "Portfolio" : html`${account.name}, read only`} <button class="more" @click=${signOut}>${account.mine ? "Sign out" : "Change"}</button></p><p class="amt">${account.value === null ? "–" : usd(account.value)}</p>
      ${held?.length ? html`<p class=${account.gain >= 0 ? "up" : "down"}>${signed(account.gain)} on open positions</p>` : nothing}</div></header>
    ${account.state === "failed" ? wrong(() => watchWallet(account.wallet)) : held === null ? html`<i class="sk split"></i>` : html`
      ${account.value ? html`<div class="split">${top.map((h, i) => html`<a href=${toMarket(h.event)} style="flex:${wide(h.value)};background:${tint[i]}"><span>${h.title}</span><b>${usd(h.value)}</b></a>`)}${others > 0 ? html`<div style="flex:${wide(others)};background:#f4f3ff"><span>${held.length - 4} more</span><b>${usd(others)}</b></div>` : nothing}<div class="cash" style="flex:${wide(account.cash ?? 0)}"><span>Cash</span><b>${account.cash === null ? "–" : usd(account.cash)}</b></div></div>` : nothing}
      <div class="tabs" role="group" aria-label="Portfolio">${(["positions", ...(account.mine ? ["orders"] : []), "history"] as (typeof s.tab)[]).map((t) => html`<button aria-pressed=${t === s.tab} @click=${() => { s.tab = t; update(); }}>${{ positions: "Positions", orders: "Open orders", history: "History" }[t]}</button>`)}</div>
      ${s.tab === "positions" ? positions(held) : s.tab === "orders" ? account.orders() : past()}`}
  </main>`;
}
function positions(held: api.Position[]) {
  if (!held.length) return say("No open positions.", account.mine ? "What you buy shows up here." : "This account isn’t holding anything right now.");
  return html`<div class="ph"><span>Market</span><span>What was paid, and now</span><span>Value</span><span>Profit</span><span>Pays if right</span></div>
    ${held.slice(0, 200).map((h) => { const a = Math.min(h.paid, h.now) * 100, b = Math.abs(h.now - h.paid) * 100; return html`<a class="pr" href=${toMarket(h.event)}>${art(h.image)}<span class="nm"><b>${h.title}</b><em>${count(h.size)} shares of ${h.outcome}</em></span>
      <span class="gh"><span class="bar"><i style="width:${a}%"></i><u class=${h.gain < 0 ? "loss" : ""} style="left:${a}%;width:${b}%"></u></span><span>${cents(h.paid)}<em class=${h.gain >= 0 ? "up" : "down"}>${cents(h.now)}</em></span></span>
      <b data-l="Value">${usd(h.value)}</b><b data-l="Profit" class=${h.gain >= 0 ? "up" : "down"}>${signed(h.gain)}</b><b data-l="Pays if right">${h.redeemable ? "Settled" : usd(h.size)}</b></a>`; })}
    ${held.length > 200 ? html`<p class="quiet foot">Showing the 200 largest of ${held.length.toLocaleString("en-US")}.</p>` : nothing}`;
}
const DID: Record<string, string> = { REDEEM: "Collected", SPLIT: "Split", MERGE: "Merged", REWARD: "Reward", CONVERSION: "Converted", MAKER_REBATE: "Rebate" };
function past() {
  const rows = account.history;
  if (rows === null) return html`<i class="sk split"></i>`;
  if (!rows.length) return say("No history yet.", "Trades show up here once they’re made.");
  return html`<div class="hist">${rows.map((t) => html`<a href=${t.event ? toMarket(t.event) : "/trade?view=portfolio"}>${art(t.image)}<span class="nm"><b>${t.title}</b><em>${t.type === "TRADE" ? `${t.side === "SELL" ? "Sold" : "Bought"} ${count(t.size)} ${t.outcome} at ${cents(t.price)}` : (DID[t.type] ?? "Transfer")}</em></span><time>${ago(t.at)}</time><b>${t.type === "TRADE" && t.side === "BUY" ? "−" : "+"}${usd(t.cash)}</b></a>`)}</div>`;
}

// ── Search ─────────────────────────────────────────────────────────────────
const box = document.querySelector<HTMLDialogElement>("#find")!;
let asking = 0;
export function openFind() {
  s.find = { q: "", rows: (s.lists.get("")?.rows ?? []).slice(0, 7), state: "ready", on: 0 };
  render(finder(), box); // now, so there is a field to type in
  box.showModal();
  box.querySelector("input")?.focus();
}
function closeFind() { s.find = null; if (box.open) box.close(); update(); }
box.addEventListener("close", () => { if (s.find) { s.find = null; update(); } });
box.addEventListener("click", (e) => { if (e.target === box) closeFind(); });
function type(q: string) {
  if (!s.find) return;
  s.find = { ...s.find, q, on: 0, state: q.trim() ? "loading" : "ready", rows: q.trim() ? s.find.rows : (s.lists.get("")?.rows ?? []).slice(0, 7) };
  update();
  clearTimeout(asking);
  if (!q.trim()) return;
  asking = window.setTimeout(async () => {
    try {
      const rows = (await api.search(q.trim())).slice(0, 10);
      if (s.find?.q === q) s.find = { ...s.find, rows, state: "ready" };
    } catch { if (s.find?.q === q) s.find = { ...s.find, rows: [], state: "failed" }; }
    update();
  }, 180);
}
function finder() {
  const f = s.find;
  if (!f) return nothing;
  const key = (e: KeyboardEvent) => {
    const n = f.rows.length;
    if ((e.key === "ArrowDown" || e.key === "ArrowUp") && n) { e.preventDefault(); s.find = { ...f, on: (f.on + (e.key === "ArrowDown" ? 1 : n - 1)) % n }; update(); }
    if (e.key === "Enter" && f.rows[f.on]) { e.preventDefault(); go(toMarket(f.rows[f.on].slug, main(f.rows[f.on]).id)); }
  };
  return html`<label class="asking">${icon("search", 24)}<input .value=${bound(f.q)} placeholder="Search markets" aria-label="Search markets" autocomplete="off" spellcheck="false" @input=${(e: any) => type(e.target.value)} @keydown=${key} /><button class="esc" @click=${closeFind}>Esc</button></label>
    <div class="found" aria-live="polite">${f.state === "failed" ? html`<p class="quiet">Search didn’t answer. Try again in a moment.</p>` : !f.rows.length && f.state === "ready" ? html`<p class="quiet">No open markets for “${f.q}”.</p>` : f.rows.map((e, i) => { const m = main(e), yes = m.names[0] === "Yes"; return html`<a href=${toMarket(e.slug, m.id)} class=${i === f.on ? "on" : ""} @pointermove=${() => { if (s.find && s.find.on !== i) { s.find = { ...s.find, on: i }; update(); } }}>${art(e.image)}<span>${e.title}${e.markets.length > 1 ? html`<em>${yes ? m.label : m.names[m.p >= 0.5 ? 0 : 1]}</em>` : nothing}</span><b>${pct(yes ? m.p : Math.max(m.p, 1 - m.p))}</b></a>`; })}</div>`;
}

// ── The frame ──────────────────────────────────────────────────────────────
const PLACES: [View, string, "home" | "live" | "bag"][] = [["home", "Home", "home"], ["live", "Live", "live"], ["portfolio", "Portfolio", "bag"]];
const rail = () => html`<header class="rail">
  <a class="brand" href="/" aria-label="Pulse website">${mark(28, 62)}<span>Pulse</span></a>
  <button class="find" @click=${openFind}>${icon("search", 19)}<span>Search</span><kbd>/</kbd></button>
  <nav aria-label="Pulse">${PLACES.map(([v, n, i]) => html`<a href=${link(v === "home" ? {} : { view: v })} aria-current=${v === s.view ? "page" : nothing}>${icon(i, 21)}<span>${n}</span></a>`)}<button class="tabfind" @click=${openFind}>${icon("search", 21)}<span>Search</span></button></nav>
  ${saved.length ? html`<div class="watch"><h2 class="lab">Watchlist</h2>${saved.map((w) => html`<a href=${toMarket(w.slug, w.id)} aria-current=${w.id === s.id && s.view === "market" ? "page" : nothing}>${mark(18, Math.min(88, Math.max(12, 100 - w.p * 100)))}<span>${w.name}</span><b>${pct(w.p)}</b></a>`)}</div>` : html`<p class="nudge">Star a market to keep it here.</p>`}
  <div class="me">${account.wallet ? html`<a href=${link({ view: "portfolio" })}><img src="/pip/hello.webp" alt="" width="44" height="44" /><span><b>${account.name}</b><em>${account.mine ? `${account.cash === null ? "–" : usd(account.cash)} cash` : "Read only"}</em></span></a>` : TRADING ? html`<button class="solid" @click=${signIn}>Sign in</button>` : nothing}
    <p><a href="/">About</a><a href="/terms">Terms</a><a href="/risk">Risks</a></p></div>
</header>`;
const skeleton = () => html`<i class="sk leadsk"></i>${[1, 2, 3, 4, 5, 6].map(() => html`<i class="sk rowsk"></i>`)}`;

const root = document.querySelector<HTMLElement>("#app")!, tips = document.querySelector<HTMLElement>("#toast")!, dialog = document.querySelector<HTMLDialogElement>("#sign")!;
let asked = false;
export function update() {
  if (asked) return;
  asked = true;
  queueMicrotask(() => {
    asked = false;
    render(html`${rail()}${s.view === "market" ? marketPage() : s.view === "live" ? livePage() : s.view === "portfolio" ? portfolio() : home()}`, root);
    render(finder(), box);
    render(signInDialog(), dialog);
    render(words ? html`<p>${words}</p>` : nothing, tips);
    root.dataset.view = s.view;
  });
}

addEventListener("keydown", (e) => {
  const typing = (e.target as Element).closest?.("input, textarea, [contenteditable]");
  if ((e.key === "/" && !typing) || (e.key.toLowerCase() === "k" && (e.metaKey || e.ctrlKey))) { e.preventDefault(); if (!s.find && !dialog.open) openFind(); return; }
  if (e.key === "Escape" && s.sheet) return closeSheet();
  if (typing || s.find || dialog.open || e.metaKey || e.ctrlKey || e.altKey || s.view !== "market") return;
  const side = { y: 0, n: 1 }[e.key.toLowerCase()];
  if (side !== undefined) { tk.setSide(side as Side); }
});

onAccount(update);
startAccount();
loadLive();
route();
