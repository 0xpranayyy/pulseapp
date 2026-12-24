// The market desk, the practice trade and Pip.
import { cents, clock, compact, dollars, onMarkets, percent, start, state, type Market } from "./markets";
import { Chart, type Range } from "./chart";

const $ = <T extends HTMLElement>(s: string) => document.querySelector<T>(s)!;
const $$ = <T extends HTMLElement>(s: string) => [...document.querySelectorAll<T>(s)];
const still = matchMedia("(prefers-reduced-motion: reduce)");

// MARK: Desk. Pick a market on the left; its chart and ticket follow.
const list = $(".list"), figure = $(".view-p"), when = $(".view-when");
const chart = new Chart($(".chart"), (p, at) => {
  figure.textContent = percent(p);
  when.textContent = at === null ? "chance of Yes" : new Date(at).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
}, (lo, hi) => { $(".fact-range").textContent = Number.isNaN(lo) ? "–" : percent(lo) === percent(hi) ? percent(lo) : `${percent(lo)} – ${percent(hi)}`; });

function desk(markets: Market[]) {
  if (list.dataset.ids !== markets.map((m) => m.id).join()) {
    list.dataset.ids = markets.map((m) => m.id).join();
    list.replaceChildren(...markets.map((m) => {
      const li = document.createElement("li"), row = document.createElement("button");
      row.type = "button";
      row.className = "row";
      for (const name of ["row-q", "row-p"]) {
        const span = document.createElement("span");
        span.className = name;
        row.append(span);
      }
      row.onclick = () => {
        load(m.id);
        if (innerWidth <= 860) $(".view").scrollIntoView({ behavior: still.matches ? "auto" : "smooth", block: "start" });
      };
      li.append(row);
      return li;
    }));
  }
  markets.forEach((m, i) => {
    const row = list.children[i].firstElementChild as HTMLElement;
    row.style.setProperty("--p", `${m.price * 100}%`);
    row.children[0].textContent = m.question;
    row.children[1].textContent = percent(m.price);
    const on = m.id === trade?.id;
    // Where the list is a strip, the chosen market is in view from the start.
    if (on && row.getAttribute("aria-pressed") !== "true" && list.scrollWidth > list.clientWidth)
      list.scrollTo({ left: (row.parentElement as HTMLElement).offsetLeft - 20, behavior: "auto" });
    row.setAttribute("aria-pressed", String(on));
  });
}
list.addEventListener("keydown", (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[(e as KeyboardEvent).key];
  if (!step) return;
  e.preventDefault();
  const rows = $$<HTMLButtonElement>(".row"), at = rows.indexOf(document.activeElement as HTMLButtonElement);
  const to = rows[Math.min(rows.length - 1, Math.max(0, at + step))];
  to.focus();
  if (innerWidth > 860) to.click();
});
function view() {
  const m = trade, points = Math.round(m.move * 100), move = $(".view-move");
  $(".view-q").textContent = m.question;
  move.textContent = points ? `${points > 0 ? "▲" : "▼"} ${Math.abs(points)} today` : "";
  move.className = `view-move ${points > 0 ? "up" : "down"}`;
  $(".fact-volume").textContent = compact(m.volume);
  $(".fact-ends").textContent = m.ends ? new Date(m.ends).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" }) : "Open";
  chart.show(m);
}
const ranges = $$<HTMLButtonElement>("[data-range]");
const mark = (range?: string) => ranges.forEach((x) => x.setAttribute("aria-pressed", String(x.dataset.range === range)));
$(".chart").addEventListener("range", (e) => mark((e as CustomEvent).detail));
ranges.forEach((b) => (b.onclick = () => {
  mark(b.dataset.range);
  chart.show(trade, b.dataset.range as Range);
}));

// MARK: Practice trade
const amount = $<HTMLInputElement>("#amount"), hold = $<HTMLButtonElement>(".hold"), nohold = $(".nohold");
const win = $(".win"), paper = $(".paper"), sides = $$<HTMLButtonElement>("[data-side]");
let trade: Market, side: "yes" | "no" = "yes";

const spend = () => Number(amount.value.replace(",", "."));
const valid = () => /^\d{1,4}([.,]\d{0,2})?$/.test(amount.value) && spend() >= 1;
// Never below a tenth of a cent, the smallest price a market can trade at.
const priceOf = (s: string) => Math.max(0.001, Math.round((s === "yes" ? trade.price : 1 - trade.price) * 1000) / 1000);

function ticket() {
  const price = priceOf(side), shares = spend() / price;
  sides.forEach((b) => {
    b.setAttribute("aria-pressed", String(b.dataset.side === side));
    b.querySelector("b")!.textContent = cents(priceOf(b.dataset.side!));
  });
  $$("[data-amount]").forEach((b) => b.setAttribute("aria-pressed", String(Number(b.dataset.amount) === spend())));
  amount.style.width = `${Math.max(1, amount.value.length)}ch`;
  amount.parentElement!.classList.toggle("long", amount.value.length > 3);
  hold.disabled = !valid();
  win.innerHTML = "";
  if (valid()) {
    win.append("Pays ", Object.assign(document.createElement("b"), { textContent: dollars(shares) }),
      ` if ${side === "yes" ? "Yes" : "No"} is right`);
  } else win.textContent = "Enter $1 to $9,999.";
}
function load(id: string) {
  trade = state.markets.find((m) => m.id === id) ?? state.markets[0];
  side = "yes";
  tear();
  ticket();
  view();
  desk(state.markets);
}
sides.forEach((b) => (b.onclick = () => { side = b.dataset.side as "yes" | "no"; ticket(); }));
$$("[data-amount]").forEach((b) => (b.onclick = () => { amount.value = b.dataset.amount!; ticket(); }));
amount.oninput = () => { amount.value = amount.value.replace(/[^\d.,]/g, ""); ticket(); };

/// The receipt comes off and the ticket is back.
const slip = $(".side");
function tear() { slip.classList.remove("printed"); paper.inert = true; $(".ticket").inert = false; }
$(".again-trade").onclick = () => { tear(); hold.focus({ preventScroll: true }); };

function print() {
  const price = priceOf(side), cost = spend(), shares = cost / price, name = side === "yes" ? "Yes" : "No";
  paper.querySelector("time")!.textContent = new Date().toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
  $(".paper-what strong").textContent = `Buy ${name}`;
  $(".paper-what em").textContent = trade.question;
  $(".paper-shares b").textContent = shares.toLocaleString("en-US", { maximumFractionDigits: 2, minimumFractionDigits: 2 });
  $(".paper dl").replaceChildren(...[
    ["Price", cents(price)], ["Cost", dollars(cost)],
    [`Pays if ${name} is right`, dollars(shares)],
    ["Profit if right", `+${dollars(shares - cost)}`],
    ["If it’s wrong", `−${dollars(cost)}`],
  ].flatMap(([k, v]) => [
    Object.assign(document.createElement("dt"), { textContent: k }),
    Object.assign(document.createElement("dd"), { textContent: v }),
  ]));
  slip.classList.add("printed");
  paper.inert = false;
  $(".ticket").inert = true;
  $(".again-trade").focus({ preventScroll: true });
  if (!still.matches) {
    // Fed a line at a time, with the small rests a printer takes.
    const lines = 16;
    paper.animate(
      Array.from({ length: lines + 1 }, (_, i) => ({ transform: `translateY(${-100 + (100 * i) / lines}%)`, easing: "cubic-bezier(.3,0,.2,1)" })),
      { duration: 1500 },
    );
    navigator.vibrate?.([12, 60, 12, 60, 24]);
  }
}

let holding = 0, pressed = false;
function press() {
  if (hold.disabled || holding) return;
  pressed = true;
  const began = performance.now();
  const fill = (now: number) => {
    const t = Math.min(1, (now - began) / 850);
    hold.style.setProperty("--fill", String(t));
    if (t < 1) { holding = requestAnimationFrame(fill); return; }
    holding = 0;
    hold.classList.add("done");
    setTimeout(() => { hold.classList.remove("done"); hold.style.setProperty("--fill", "0"); }, 420);
    print();
  };
  holding = requestAnimationFrame(fill);
}
function release() {
  if (!holding) return;
  cancelAnimationFrame(holding);
  holding = 0;
  hold.style.setProperty("--fill", "0");
  nohold.hidden = false; // A short press: offer the way that needs no hold.
}
hold.addEventListener("pointerdown", (e) => { if (e.button === 0) press(); });
for (const type of ["pointerup", "pointerleave", "pointercancel", "blur"]) hold.addEventListener(type, release);
hold.addEventListener("contextmenu", (e) => e.preventDefault());
hold.addEventListener("keydown", (e) => {
  if (e.key !== " " && e.key !== "Enter") return;
  e.preventDefault();
  if (!e.repeat) press();
});
hold.addEventListener("keyup", release);
// A click with no press behind it comes from assistive tech: just print.
hold.addEventListener("click", () => { if (!pressed && !hold.disabled) print(); pressed = false; });
nohold.onclick = print;

// MARK: Pip
const pip = $<HTMLImageElement>(".pip-body"), said = $(".call-said"), calls = $$<HTMLButtonElement>("[data-call]");
let asked: Market | undefined;
calls.forEach((b) => (b.onclick = () => {
  calls.forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
  const p = b.dataset.call === "Yes" ? asked!.price : 1 - asked!.price;
  said.textContent = `You said ${b.dataset.call}. The market gives that ${percent(p)}.`;
  pip.src = "/pip/celebrate.webp";
  if (!still.matches) pip.animate([
    { transform: "none" },
    { transform: "scale(1.08,.88)", offset: 0.18, easing: "cubic-bezier(.2,.7,.3,1)" },
    { transform: "translateY(-26%) scale(.96,1.05)", offset: 0.48, easing: "cubic-bezier(.6,0,.8,.4)" },
    { transform: "scale(1.06,.92)", offset: 0.8 },
    { transform: "none" },
  ], { duration: 620 });
}));

let top = 1;
$$(".sticker").forEach((el) => {
  let x = 0, y = 0, sx = 0, sy = 0, held = false;
  el.addEventListener("pointerdown", (e) => {
    held = true; sx = e.clientX - x; sy = e.clientY - y;
    el.setPointerCapture(e.pointerId);
    el.style.zIndex = String(++top + 2);
    el.classList.add("held");
  });
  el.addEventListener("pointermove", (e) => {
    if (!held) return;
    x = e.clientX - sx; y = e.clientY - sy;
    el.style.translate = `${x}px ${y}px`;
  });
  for (const type of ["pointerup", "pointercancel"]) el.addEventListener(type, () => { held = false; el.classList.remove("held"); });
});

onMarkets((s) => {
  const stamp = $(".stamp");
  stamp.classList.toggle("on", s.live);
  stamp.lastElementChild!.textContent = s.live
    ? `Live from Polymarket, ${clock(s.at)}`
    : `Prices saved ${s.at.toLocaleDateString("en-US", { month: "short", day: "numeric" })}, ${clock(s.at)}`;
  const kept = trade && s.markets.find((m) => m.id === trade.id);
  trade = kept || s.markets.find((m) => m.price > 0.3 && m.price < 0.7) || s.markets[0];
  desk(s.markets);
  view();
  ticket();
  if (!calls.some((b) => b.getAttribute("aria-pressed") === "true")) {
    asked = s.markets.find((m) => m.id !== trade.id && m.price > 0.2 && m.price < 0.8) ?? s.markets[1];
    $(".call-q").textContent = asked.question;
  }
});
paper.inert = true;
start();
