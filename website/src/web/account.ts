// Whose money is on screen: a signed-in account that can trade, or any public
// address, read only. Keys never pass through here.
import { html, type TemplateResult } from "lit-html";
import * as api from "./api";
import type { Position, Trade } from "./api";
import { cents, count, usd } from "./format";
import type { Provider, Session, Ticket, Filled, Waiting } from "./trading";

/** Off until the relay lets this site set up wallets. */
export const TRADING = import.meta.env.PUBLIC_TRADING === "1";

let tell = () => {};
export const onAccount = (f: () => void) => { tell = f; };

export const account = {
  wallet: "",
  name: "",
  mine: false,
  cash: null as number | null,
  value: null as number | null,
  gain: 0,
  positions: null as Position[] | null,
  history: null as Trade[] | null,
  waitingOrders: null as Waiting[] | null,
  state: "ready" as "ready" | "loading" | "failed",
  error: "",
  blocked: "",
  waiting: "Sending your order",
  place: null as null | ((t: Ticket) => Promise<Filled>),
  orders,
};
let session: Session | null = null;
const short = (a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`;
const remember = (wallet: string) => { try { wallet ? localStorage.setItem("pulse.view", wallet) : localStorage.removeItem("pulse.view"); } catch { /* private window */ } };

async function show(wallet: string, mine: boolean) {
  Object.assign(account, { wallet, mine, name: short(wallet), cash: null, value: null, gain: 0, positions: null, history: null, waitingOrders: null, state: "loading", error: "" });
  tell();
  api.profile(wallet).then((name) => { if (name && account.wallet === wallet) { account.name = name.slice(0, 40); tell(); } }, () => {});
  await refresh();
}
let turn = 0;
/** Money, positions and orders, together: one never shows without the others. */
export async function refresh() {
  const wallet = account.wallet, now = ++turn;
  if (!wallet) return;
  const [held, cash, past, waits] = await Promise.allSettled([api.positions(wallet), api.cash(wallet), api.activity(wallet), session?.orders() ?? Promise.resolve(null)]);
  if (now !== turn || account.wallet !== wallet) return;
  if (held.status === "fulfilled") { account.positions = held.value; account.gain = held.value.reduce((n, h) => n + h.gain, 0); }
  if (cash.status === "fulfilled") account.cash = cash.value;
  if (past.status === "fulfilled") account.history = past.value;
  if (waits.status === "fulfilled") account.waitingOrders = waits.value;
  account.state = account.positions === null ? "failed" : "ready";
  // A total with a part missing would be wrong, so there isn't one.
  account.value = account.positions && account.cash !== null ? account.positions.reduce((n, h) => n + h.value, 0) + account.cash : null;
  tell();
}
setInterval(() => { if (account.wallet && !document.hidden) refresh(); }, 20000);

export async function watchWallet(text: string) {
  const wallet = text.trim().match(/0x[0-9a-fA-F]{40}(?![0-9a-fA-F])/)?.[0] ?? "";
  if (!wallet) { account.error = "That isn’t an address. It starts with 0x and has 42 characters."; tell(); return; }
  remember(wallet.toLowerCase());
  await show(wallet.toLowerCase(), false);
}
/** The address someone looked at last, on this device only. */
export function openLast() {
  if (account.wallet || session) return;
  let last = "";
  try { last = localStorage.getItem("pulse.view") ?? ""; } catch { /* private window */ }
  if (/^0x[0-9a-f]{40}$/.test(last)) show(last, false);
}

export async function signedIn(s: Session) {
  session = s;
  account.place = async (t) => {
    if (account.blocked) throw new Error(`Polymarket doesn’t take orders from ${account.blocked}.`);
    account.waiting = s.asks ? "Confirm in your wallet" : "Sending your order";
    return s.place(t);
  };
  remember("");
  await show(s.wallet, true);
}
export async function signOut() {
  const s = session;
  session = null;
  turn++;
  Object.assign(account, { wallet: "", mine: false, name: "", cash: null, value: null, gain: 0, positions: null, history: null, waitingOrders: null, place: null, state: "ready", error: "" });
  remember("");
  tell();
  await s?.signOut();
}

/** Comes back from Google or Apple, or picks up where you left off. */
export async function start() {
  if (!TRADING) return openLast();
  api.region().then((r) => { if (r.blocked) { account.blocked = new Intl.DisplayNames(["en"], { type: "region" }).of(r.country) ?? "here"; tell(); } }, () => {});
  const q = new URLSearchParams(location.search), back = q.has("privy_oauth_code");
  let was = false;
  try { was = localStorage.getItem("pulse.in") === "1"; } catch { /* private window */ }
  if (!back && !was) return openLast();
  const { resume } = await import("./trading");
  try {
    const s = await resume(back ? { code: q.get("privy_oauth_code") ?? "", state: q.get("privy_oauth_state") ?? "", provider: (q.get("privy_oauth_provider") ?? "") as Provider } : null);
    if (s) await signedIn(s); else openLast();
  } catch (error) {
    account.error = (error as Error).message;
    tell();
  } finally {
    if (back) {
      for (const k of [...q.keys()]) if (k.startsWith("privy_oauth")) q.delete(k);
      history.replaceState(null, "", `${location.pathname}${q.size ? `?${q}` : ""}`);
    }
  }
}

let ending = "", trouble = "";
function orders(): TemplateResult {
  const rows = account.waitingOrders;
  if (rows === null) return html`<div class="say"><h2>Your orders didn’t load.</h2><p>They’re safe on Polymarket.</p><button class="solid" @click=${refresh}>Try again</button></div>`;
  if (!rows.length) return html`<div class="say"><img src="/pip/sticker-watching.webp" alt="" width="132" height="132" /><h2>No open orders.</h2><p>Limit orders wait here until someone takes them.</p></div>`;
  return html`<div class="hist">${rows.map((o) => html`<div><span class="art none"></span><span class="nm"><b>${o.act === "buy" ? "Buy" : "Sell"} ${o.outcome} at ${cents(o.price)}</b><em>${count(o.filled)} of ${count(o.size)} shares filled</em></span><time>${usd(o.price * (o.size - o.filled))}</time><button class="sell" ?disabled=${!!ending} @click=${async () => {
    ending = o.id; trouble = ""; tell();
    try { await session?.cancel(o.id); await refresh(); } catch { trouble = "That order couldn’t be cancelled. Check it again in a moment."; }
    ending = ""; tell();
  }}>${ending === o.id ? "Cancelling" : "Cancel"}</button></div>`)}</div><p class="err" role="alert">${trouble}</p>`;
}
