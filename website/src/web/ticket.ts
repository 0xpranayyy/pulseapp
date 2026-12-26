// Buying and selling. The price explains itself: your money is the filled side
// of the cut, and what you'd win is the rest.
import { html, nothing, type TemplateResult } from "lit-html";
import { live as bound } from "lit-html/directives/live.js";
import { account, refresh, TRADING } from "./account";
import type { Event, Market, Rates, Side } from "./api";
import * as api from "./api";
import { chance, closeSheet, market, s, sideBook, update } from "./app";
import { cents, count, usd } from "./format";
import { mark } from "./icons";
import { buy, down, fees, fits, onTick, sell } from "./quote";
import { signIn } from "./signin";

type Receipt = { act: "buy" | "sell"; name: string; about: string; shares: number; cash: number; fee: number | null; average: number; at: number; resting: boolean; asked: number };
let rates: Rates | null = null;
api.builderRates().then((r) => { rates = r; update(); }, () => {});

export const ticketState = {
  act: "buy" as "buy" | "sell",
  kind: "market" as "market" | "limit",
  side: 0 as Side,
  amount: "25",
  limit: 0,
  want: null as Side | null,
  sending: false,
  problem: "",
  receipt: null as Receipt | null,
  setSide(side: Side) { if (this.sending) return; if (side !== this.side) this.limit = this.kind === "limit" ? first(side) : 0; this.side = side; this.problem = ""; update(); },
  setLimit(p: number, m: Market) { if (this.sending) return; this.limit = onTick(p, m.tick); this.problem = ""; update(); },
};
const t = ticketState;
export function resetTicket(fresh: boolean) {
  if (t.want !== null) t.side = t.want;
  else if (fresh) t.side = 0;
  t.want = null; t.problem = ""; t.receipt = null; t.limit = 0;
  if (fresh) t.kind = "market";
  if (t.act === "sell") { t.act = "buy"; t.amount = "25"; }
}
/** Where a limit starts: the best price already waiting on your side. */
const first = (side: Side) => {
  const m = market();
  if (!m) return 0;
  const p = side ? 1 - chance() : chance(), b = side ? api.flip(s.book) : s.book;
  return onTick((t.act === "buy" ? b.bids[0]?.p : b.asks[0]?.p) ?? p, m.tick);
};

/** What this ticket would do right now, or why it can't. */
export function plan(m: Market) {
  const book = sideBook(), n = Number(t.amount) || 0, buying = t.act === "buy", limit = t.kind === "limit";
  const held = account.positions?.find((h) => h.token === m.tokens[t.side])?.size ?? 0;
  const best = buying ? book.asks[0]?.p : book.bids[0]?.p;
  const p = limit ? t.limit : best ?? 0;
  const takes = !limit || (best !== undefined && p > 0 && (buying ? p >= best - 1e-9 : p <= best + 1e-9));
  const q = limit ? { shares: buying ? (p ? n / p : 0) : n, cash: buying ? n : n * p, average: p, worst: p, full: true } : buying ? buy(n, book) : sell(n, book);
  const shares = down(q.shares), fee = fees(q.cash, q.average, m, rates, takes);
  let stop = "";
  if (!m.open) stop = "This market has closed";
  else if (!s.booked && !limit) stop = "Getting the live price";
  else if (!(n > 0)) stop = buying ? "Enter an amount" : "Enter how many shares";
  else if (!limit && best === undefined) stop = buying ? "Nobody is selling right now" : "Nobody is buying right now";
  else if (limit && !p) stop = "Choose a price";
  else if (!q.full) stop = buying ? `Only ${usd(down(q.cash))} is for sale right now` : `Buyers want ${count(down(q.shares))} shares right now`;
  else if (limit && shares < m.min) stop = `Limit orders start at ${m.min} shares`;
  else if (!limit && buying && n < 1) stop = "The smallest order is $1";
  else if (account.mine && !buying && n > held + 1e-6) stop = `You have ${count(down(held))} shares`;
  else if (account.mine && buying && account.cash !== null && n + (fee ?? 0) > account.cash + 1e-6) stop = account.cash < 1 ? "Add money in the Pulse app first" : `You have ${usd(account.cash)}`;
  return { ...q, shares, fee, takes, stop, held, p, best };
}

let going = 0;
function set(amount: string) {
  if (t.sending) return;
  t.amount = amount.replace(",", ".").replace(/[^\d.]/g, "").replace(/(\..*)\./g, "$1").replace(/(\.\d\d).+/, "$1").slice(0, 9);
  t.problem = "";
  update();
}
const switchTo = (act: "buy" | "sell") => {
  if (t.sending || act === t.act) return;
  t.act = act; t.problem = ""; t.limit = t.kind === "limit" ? first(t.side) : 0;
  const m = market(), held = m && account.mine ? account.positions?.find((h) => h.token === m.tokens[t.side])?.size : 0;
  t.amount = act === "buy" ? "25" : held ? String(down(held)) : "";
  update();
};

async function send() {
  const m = market(), e = s.event;
  if (!m || !e || t.sending || !account.place) return;
  const q = plan(m);
  if (q.stop) return;
  t.sending = true; t.problem = "";
  update();
  const act = t.act, side = t.side, name = m.names[side], limit = t.kind === "limit";
  try {
    const done = await account.place({
      token: m.tokens[side], act, kind: t.kind, tick: m.tick,
      // The worst price on the ticket is the worst it can fill at.
      price: limit ? t.limit : onTick(act === "buy" ? Math.ceil(q.worst / m.tick - 1e-9) * m.tick : Math.floor(q.worst / m.tick + 1e-9) * m.tick, m.tick),
      cash: down(Number(t.amount)), shares: act === "sell" ? down(Number(t.amount)) : q.shares,
    });
    t.receipt = {
      act, name, about: e.markets.length > 1 ? `${m.label}: ${e.title}` : e.title, shares: done.shares, cash: done.cash,
      average: done.shares ? done.cash / done.shares : t.limit, fee: fees(done.cash, done.shares ? done.cash / done.shares : 0, m, rates, true),
      at: Date.now(), resting: done.resting, asked: act === "sell" ? Number(t.amount) : q.shares,
    };
    refresh();
  } catch (error) {
    t.problem = (error as Error).message;
  }
  t.sending = false;
  update();
}

/** Held, not tapped: a slip of the mouse never spends money. */
function hold(down: boolean) {
  clearTimeout(going);
  const el = document.querySelector<HTMLElement>("#hold");
  el?.classList.toggle("held", down);
  if (down) going = window.setTimeout(() => { el?.classList.remove("held"); send(); }, 700);
}
let armed = 0;
const button = (label: string, stop: string) => html`<button id="hold" class="hold" ?disabled=${!!stop || t.sending} aria-describedby="hold-note"
  @pointerdown=${(e: PointerEvent) => { if (e.button === 0) hold(true); }} @pointerup=${() => hold(false)} @pointerleave=${() => hold(false)} @pointercancel=${() => hold(false)} @contextmenu=${(e: MouseEvent) => e.preventDefault()}
  @keydown=${(e: KeyboardEvent) => { if ((e.key === "Enter" || e.key === " ") && !e.repeat) { e.preventDefault(); hold(true); } else if (e.repeat) e.preventDefault(); }} @keyup=${() => hold(false)} @blur=${() => hold(false)}
  @click=${(e: PointerEvent) => {
    // A screen reader can't hold: it presses twice instead.
    if (e.detail !== 0 || e.pointerType) return;
    if (Date.now() - armed < 6000) { armed = 0; send(); } else { armed = Date.now(); t.problem = "Press again to confirm."; update(); }
  }}><i></i><span>${stop || (t.sending ? "Sending" : label)}</span></button>`;

export function ticket(e: Event, m: Market) {
  if (t.receipt) return receipt(m);
  const yn = m.names[0] === "Yes", buying = t.act === "buy", limit = t.kind === "limit", q = plan(m), name = m.names[t.side], b = s.book;
  const ask = [b.asks[0]?.p ?? m.ask, b.bids[0] ? 1 - b.bids[0].p : m.bid ? 1 - m.bid : undefined], bid = [b.bids[0]?.p ?? m.bid, b.asks[0] ? 1 - b.asks[0].p : m.ask ? 1 - m.ask : undefined];
  const price = (i: number) => (buying ? ask : bid)[i];
  const cost = q.cash, win = q.shares - cost, fill = Math.min(0.86, Math.max(0.14, q.average || q.p || 0.5)), n = t.amount.length || 1;
  const chips = buying ? [5, 10, 25, 100] : [];
  const all = buying ? (account.mine && account.cash ? down(fits(account.cash, q.average || q.p || 1, m, rates)) : 0) : down(q.held);
  return html`<aside class="panel ticket ${t.side ? "nay" : ""} ${s.sheet ? "up-now" : ""}" aria-label="Trade"><button class="grab" aria-label="Close" @click=${closeSheet}></button>
    <div class="tabs"><div role="group" aria-label="Buy or sell"><button aria-pressed=${buying} @click=${() => switchTo("buy")}>Buy</button><button aria-pressed=${!buying} @click=${() => switchTo("sell")}>Sell</button></div>
      <div role="group" aria-label="Order type"><button aria-pressed=${!limit} @click=${() => { t.kind = "market"; t.limit = 0; t.problem = ""; update(); }}>Market</button><button aria-pressed=${limit} @click=${() => { t.kind = "limit"; t.limit = first(t.side); t.problem = ""; update(); }}>Limit</button></div></div>
    ${e.markets.length > 1 ? html`<p class="which">${m.label}</p>` : nothing}
    <div class="seg" role="group" aria-label="Side">${([0, 1] as Side[]).map((i) => html`<button aria-pressed=${t.side === i} @click=${() => t.setSide(i)}><span>${m.names[i]}</span> <b>${price(i) ? cents(price(i)!) : "–"}</b>${yn ? html`<kbd>${i ? "N" : "Y"}</kbd>` : nothing}</button>`)}</div>
    <label class="amt" style="--n:${n}">${buying ? html`<span>$</span>` : nothing}<input inputmode="decimal" autocomplete="off" aria-label=${buying ? "Amount in dollars" : "Shares to sell"} placeholder="0" .value=${bound(t.amount)} @input=${(ev: any) => { set(ev.target.value); if (ev.target.value !== t.amount) ev.target.value = t.amount; }} />${buying ? nothing : html`<em>${Number(t.amount) === 1 ? "share" : "shares"}</em>`}</label>
    <div class="chips">${chips.map((c) => html`<button aria-pressed=${t.amount === String(c)} @click=${() => set(String(c))}>$${c}</button>`)}${all > 0 ? html`<button aria-pressed=${t.amount === String(all)} @click=${() => set(String(all))}>${buying ? "Max" : `All ${count(all)}`}</button>` : nothing}</div>
    ${limit ? html`<div class="step"><span>Your price</span><button aria-label="Lower price" @click=${() => t.setLimit(t.limit - m.tick, m)}>−</button><b>${cents(t.limit)}</b><button aria-label="Higher price" @click=${() => t.setLimit(t.limit + m.tick, m)}>+</button></div>` : nothing}
    ${buying ? html`<p class="pl">Pays <b>${usd(q.shares)}</b> if ${name} is right</p>
      <div class="pay"><div style="flex:${fill}"><span>You pay</span><b>${cost >= 1000 ? usd(cost).slice(0, -3) : usd(cost)}</b></div><div style="flex:${1 - fill}"><span>You win</span><b>+${win >= 1000 ? usd(win).slice(0, -3) : usd(Math.max(0, win))}</b></div></div>`
      : html`<p class="pl">You get about <b>${usd(Math.max(0, cost - (q.fee ?? 0)))}</b></p>`}
    <dl>${limit ? nothing : html`<dt>Average price</dt><dd>${q.average ? cents(q.average) : "–"}</dd>`}<dt>Fees, about</dt><dd>${q.fee === null ? "–" : usd(q.fee)}</dd>${buying ? html`<dt>Most you can lose</dt><dd>${usd(cost + (q.fee ?? 0))}</dd>` : nothing}</dl>
    ${!TRADING ? html`<p class="soon">Prices, fees and payouts here are live. Trading on the web opens soon.</p>`
      : account.blocked ? html`<p class="soon">Polymarket doesn’t take orders from ${account.blocked}. You can still watch every market.</p>`
      : !account.mine ? html`<button class="hold plain" @click=${signIn}>Sign in to ${buying ? "buy" : "sell"}</button><p class="note">Prices are live. Nothing is sent until you hold to confirm.</p>`
      : html`${button(limit ? `Hold to ${t.act} at ${cents(t.limit)}` : `Hold to ${t.act} ${name}`, q.stop)}
        <p class="note ${t.problem ? "err" : ""}" id="hold-note" role=${t.problem ? "alert" : nothing}>${t.problem || (t.sending ? account.waiting : limit && !q.takes ? "Your order waits until someone takes it." : buying ? `${account.cash === null ? "–" : usd(account.cash)} available` : `You have ${count(down(q.held))} shares`)}</p>`}
  </aside>`;
}

function receipt(m: Market): TemplateResult {
  const r = t.receipt!, bought = r.act === "buy", part = !r.resting && r.shares < r.asked * 0.98;
  const head = r.resting && !r.shares ? "Order waiting" : part ? "Partly filled" : "Order filled";
  return html`<aside class="panel done ${s.sheet ? "up-now" : ""}" aria-label="Receipt" aria-live="polite"><button class="grab" aria-label="Close" @click=${closeSheet}></button><div class="slot"></div><div class="paper"><div class="in">
    <header>${mark(22, 62)}<b>Pulse</b><time>${new Date(r.at).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}</time></header>
    <div class="what"><strong>${head}</strong><em>${r.name}, ${r.about}</em></div>
    <span class="q">${r.resting && !r.shares ? "Shares asked for" : "Shares"}</span><div class="n">${count(r.resting && !r.shares ? r.asked : r.shares)}</div>
    <dl>${r.shares ? html`<dt>Average price</dt><dd>${cents(r.average)}</dd><dt>${bought ? "Cost" : "You sold for"}</dt><dd>${usd(r.cash)}</dd><dt>Fees, about</dt><dd>${r.fee === null ? "–" : usd(r.fee)}</dd>` : html`<dt>Your price</dt><dd>${cents(r.average)}</dd>`}
      ${bought && r.shares ? html`<dt>Pays if ${r.name} is right</dt><dd>${usd(r.shares)}</dd><dt>If it’s wrong</dt><dd>−${usd(r.cash + (r.fee ?? 0))}</dd>` : nothing}</dl>
  </div></div>
  ${r.shares ? html`<img class="cheer" src="/pip/celebrate.webp" alt="" />` : nothing}
  <div class="after"><button class="hold plain" @click=${() => { t.receipt = null; t.act = "buy"; t.amount = "25"; update(); }}>Trade again</button><a class="ghost" href="/trade?view=portfolio">Portfolio</a></div></aside>`;
}
