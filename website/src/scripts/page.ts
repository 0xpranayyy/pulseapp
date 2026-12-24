// The bar, the board, the practice trade and Pip.
import { cents, clock, compact, dollars, onMarkets, percent, start, state, type Market } from "./markets";

const $ = <T extends HTMLElement>(s: string) => document.querySelector<T>(s)!;
const $$ = <T extends HTMLElement>(s: string) => [...document.querySelectorAll<T>(s)];
const still = matchMedia("(prefers-reduced-motion: reduce)");

// MARK: Bar. Folds to the mark on the way down, opens on the way up.
const bar = $("#bar");
let last = scrollY, turn = scrollY;
addEventListener("scroll", () => {
  const y = Math.max(0, scrollY);
  if (y > last !== last > turn) turn = last;
  if (y < 80 || turn - y > 24) bar.classList.remove("folded");
  else if (y - turn > 24) bar.classList.add("folded");
  last = y;
}, { passive: true });
bar.addEventListener("focusin", () => bar.classList.remove("folded"));

// MARK: Board. Each row is cut at its own price.
const rows = $(".rows");
function board(markets: Market[]) {
  if (rows.dataset.ids !== markets.map((m) => m.id).join()) {
    rows.dataset.ids = markets.map((m) => m.id).join();
    rows.replaceChildren(...markets.map((m) => {
      const li = document.createElement("li"), row = document.createElement("button");
      row.type = "button";
      row.className = "row";
      for (const name of ["row-q", "row-move", "row-p"]) {
        const span = document.createElement("span");
        span.className = name;
        row.append(span);
      }
      row.onclick = () => { load(m.id); $("#practice").scrollIntoView({ behavior: still.matches ? "auto" : "smooth" }); };
      li.append(row);
      return li;
    }));
  }
  markets.forEach((m, i) => {
    const row = rows.children[i].firstElementChild as HTMLElement;
    const [q, move, p] = row.children;
    const points = Math.round(m.move * 100);
    row.style.setProperty("--p", `${m.price * 100}%`);
    q.textContent = m.question;
    move.textContent = points ? `${points > 0 ? "▲" : "▼"} ${Math.abs(points)}` : "";
    move.className = `row-move ${points > 0 ? "up" : "down"}`;
    p.textContent = percent(m.price);
    row.setAttribute("aria-label",
      `${m.question} ${percent(m.price)} chance of Yes${points ? `, ${points > 0 ? "up" : "down"} ${Math.abs(points)} points today` : ""}. ${compact(m.volume)} traded in 24 hours. Try it.`);
  });
}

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
  $(".ticket-q").textContent = trade.question;
  sides.forEach((b) => {
    b.setAttribute("aria-pressed", String(b.dataset.side === side));
    b.querySelector("b")!.textContent = cents(priceOf(b.dataset.side!));
  });
  $$("[data-amount]").forEach((b) => b.setAttribute("aria-pressed", String(Number(b.dataset.amount) === spend())));
  amount.style.width = `${Math.max(1, amount.value.length)}ch`;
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
  ticket();
}
sides.forEach((b) => (b.onclick = () => { side = b.dataset.side as "yes" | "no"; ticket(); }));
$$("[data-amount]").forEach((b) => (b.onclick = () => { amount.value = b.dataset.amount!; ticket(); }));
amount.oninput = () => { amount.value = amount.value.replace(/[^\d.,]/g, ""); ticket(); };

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
  paper.classList.add("printed");
  if (!still.matches) {
    // Fed a line at a time, with the small rests a printer takes.
    const lines = 16;
    paper.animate(
      Array.from({ length: lines + 1 }, (_, i) => ({ transform: `translateY(${-100 + (100 * i) / lines}%)`, easing: "cubic-bezier(.3,0,.2,1)" })),
      { duration: 1500 },
    );
    navigator.vibrate?.([12, 60, 12, 60, 24]);
  }
  if (innerWidth <= 860) $(".printer").scrollIntoView({ behavior: still.matches ? "auto" : "smooth", block: "center" });
  hold.querySelector("span")!.textContent = "Hold to buy again";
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

// MARK: Film
const film = $<HTMLDialogElement>("dialog"), video = $<HTMLVideoElement>("dialog video");
$(".film").onclick = () => { film.showModal(); video.play().catch(() => {}); };
film.onclick = (e) => { if (e.target === film || (e.target as Element).closest("button")) film.close(); };
film.onclose = () => video.pause();

onMarkets((s) => {
  board(s.markets);
  const stamp = $(".stamp");
  stamp.classList.toggle("on", s.live);
  stamp.lastElementChild!.textContent = s.live
    ? `Live from Polymarket, ${clock(s.at)}`
    : `Prices saved ${s.at.toLocaleDateString("en-US", { month: "short", day: "numeric" })}, ${clock(s.at)}`;
  const kept = trade && s.markets.find((m) => m.id === trade.id);
  trade = kept || s.markets.find((m) => m.price > 0.3 && m.price < 0.7) || s.markets[0];
  ticket();
  if (!calls.some((b) => b.getAttribute("aria-pressed") === "true")) {
    asked = s.markets.find((m) => m.id !== trade.id && m.price > 0.2 && m.price < 0.8) ?? s.markets[1];
    $(".call-q").textContent = asked.question;
  }
});
start();
