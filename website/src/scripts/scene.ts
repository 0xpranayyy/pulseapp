// The opening: the Pulse mark fills the screen, cut at a live price. Dragging
// the line makes your call. Scrolling folds the screen into the mark, then the
// mark opens into the app.
import { onMarkets, percent, state, type Market } from "./markets";
import { ground } from "./nav";

const $ = <T extends HTMLElement>(s: string) => document.querySelector<T>(s)!;
const live = document.documentElement.classList.contains("live");
const scene = $(".scene"), stick = $(".stick"), disc = $(".disc"), bezel = $(".bezel");
const hero = $(".hero"), grip = $(".grip"), ghost = $(".ghost");
const yesHalf = $(".half.yes"), noHalf = $(".half.no");
const oddYes = $(".odd-yes"), oddNo = $(".odd-no");
const knock = $(".knock");
const write = (s: string, text: string) =>
  document.querySelectorAll(s).forEach((el) => (el.textContent = text));
const again = $(".again"), next = $(".next");
const panels = [...document.querySelectorAll<HTMLElement>(".panel")];
const screens = [...document.querySelectorAll<HTMLElement>(".screens img")];

// The phone's four screens, by name: read where you are, or jump.
const steps = $(".steps"), stepLinks = [...steps.querySelectorAll<HTMLButtonElement>("button")];
stepLinks.forEach((b, i) => (b.onclick = () =>
  scrollTo({ top: scene.offsetTop + H * (OPENED + STEP * i + 0.1), behavior: "smooth" })));

const clamp = (x: number, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const mix = (a: number, b: number, t: number) => a + (b - a) * t;
const ease = (t: number) => (t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2);
const span = (x: number, from: number, to: number) => ease(clamp((x - from) / (to - from)));

// Scroll marks, in screens of travel.
const FOLD = 0.85, OPEN = 1.75, OPENED = 2.35, STEP = 0.9;
const LENGTH = OPENED + STEP * (screens.length - 0.35);
if (live) scene.style.height = `calc(100svh * ${1 + LENGTH})`;

let market: Market;
let index = 0;
let cut = 0.5; // where the line is, 0…1
let own: number | null = null; // the visitor's call
let W = 0, H = 0;

function measure() {
  W = stick.clientWidth;
  H = live ? stick.clientHeight : hero.offsetHeight;
}

/// Everything that moves, from the cut and the scroll position alone.
function draw() {
  const travel = live ? clamp(-scene.getBoundingClientRect().top / H, 0, LENGTH) : 0;
  const wide = W > 720;
  const fold = span(travel, 0.04, FOLD), morph = span(travel, OPEN - 0.3, OPEN + 0.3);
  const open = span(travel, OPEN + 0.12, OPENED);

  const phoneH = wide ? Math.min(H * 0.82, 800, W * 0.9) : Math.min(H * 0.58, W * 1.55);
  const phoneW = phoneH * (804 / 1748);
  const size = wide ? Math.min(H * 0.62, W * 0.4) : Math.min(W * 0.7, H * 0.42);
  const cx = wide ? W * 0.72 : W / 2;
  const cy = wide ? H * 0.52 : 84 + phoneH / 2;

  const boxW = mix(mix(W, size, fold), phoneW, morph);
  const boxH = mix(mix(H, size, fold), phoneH, morph);
  const left = mix(0, cx, fold) - mix(0, boxW / 2, fold);
  const top = mix(0, cy, fold) - mix(0, boxH / 2, fold);
  const radius = mix(mix(0, size / 2, fold), phoneW * 0.155, morph);
  disc.style.clipPath = `inset(${top}px ${W - left - boxW}px ${H - top - boxH}px ${left}px round ${radius}px)`;

  // On the page the line is the price; in the mark it's the mark's own 62%.
  const line = left + boxW * mix(cut, 0.62, fold);
  const gap = mix(wide ? 14 : 8, size * 0.05, fold) / 2;
  // Each half leaves by its own width, so they clear the phone together.
  yesHalf.style.transform = `translate3d(${line - gap - W - open * phoneW * 0.66}px,0,0)`;
  noHalf.style.transform = `translate3d(${line + gap + open * phoneW * 0.42}px,0,0)`;

  const away = clamp(travel / 0.3);
  hero.style.opacity = String(1 - away);
  hero.style.visibility = away === 1 ? "hidden" : "";
  knock.style.opacity = hero.style.opacity;
  knock.style.visibility = hero.style.visibility;
  if (away < 1) {
    knock.style.clipPath = `inset(0 ${W - line - gap}px 0 ${line - gap}px)`;
    // `translate`, not `transform`: the held grip also scales, which would move it off the line.
    grip.style.translate = `calc(${line}px - 50%) -50%`;
    const pad = wide ? 44 : 34, edge = wide ? 32 : 8;
    oddYes.style.transform = `translate3d(${Math.max(edge, line - pad - oddYes.offsetWidth)}px,0,0)`;
    oddNo.style.transform = `translate3d(${Math.min(W - edge - oddNo.offsetWidth, line + pad)}px,0,0)`;
    oddYes.style.opacity = String(clamp((line - pad - oddYes.offsetWidth - edge + 10) / 10));
    oddNo.style.opacity = String(clamp((W - edge - line - pad - oddNo.offsetWidth + 10) / 10));
  }
  const off = own !== null && market && Math.abs(own - market.price) >= 0.015;
  ghost.style.opacity = off ? String(1 - away) : "0";
  if (off) ghost.style.transform = `translate3d(${market.price * W}px,0,0)`;

  const screen = clamp(Math.floor((travel - OPENED + 0.35) / STEP), 0, screens.length - 1);
  screens.forEach((el, i) => {
    el.style.visibility = open > 0 ? "" : "hidden";
    el.classList.toggle("on", i === screen);
  });
  if (live) {
    const shots = screens[0].parentElement!;
    shots.style.cssText = `left:${cx - phoneW / 2}px;top:${cy - phoneH / 2}px;width:${phoneW}px;height:${phoneH}px`;
    bezel.style.cssText = `left:${cx - phoneW / 2}px;top:${cy - phoneH / 2}px;width:${phoneW}px;height:${phoneH}px;border-radius:${phoneW * 0.155}px;opacity:${clamp((morph - 0.8) / 0.2)}`;
    const panel = travel < FOLD - 0.2 ? -1 : travel < OPEN + 0.05 ? 0 : travel < OPENED - 0.35 ? -1 : screen + 1;
    panels.forEach((el, i) => el.classList.toggle("on", i === panel));
    steps.classList.toggle("on", panel > 0);
    stepLinks.forEach((el, i) => el.setAttribute("aria-pressed", String(i === screen)));
    stick.style.setProperty("--panel-top", `${wide ? 0 : cy + phoneH / 2 + 28}px`);
  }
  // The header reads what's behind it: paper at first, ink once the page folds.
  scene.dataset.ground = top <= 38 ? "paper" : "ink";
  ground();
}

let queued = false;
export function redraw() {
  if (queued) return;
  queued = true;
  requestAnimationFrame(() => { queued = false; draw(); });
}

function say() {
  const p = cut;
  oddYes.firstElementChild!.textContent = percent(p);
  // Whole points that always add to 100.
  oddNo.firstElementChild!.textContent = `${100 - Math.round(p * 100)}%`;
  document.documentElement.style.setProperty("--cut", `${(p * 100).toFixed(2)}%`);
  grip.setAttribute("aria-valuenow", String(Math.round(p * 100)));
  grip.setAttribute("aria-valuetext", `${percent(p)} chance of Yes`);
  redraw();
}

function verdict() {
  if (own === null) {
    write(".call", "Drag the line to make your call.");
  } else {
    const gap = Math.round(own * 100) - Math.round(market.price * 100);
    write(".call", gap === 0
      ? `You and the market agree: ${percent(own)}.`
      : `You say ${percent(own)}. The market says ${percent(market.price)}.`);
  }
  again.hidden = own === null;
}

let running = 0;
/// The line finds its price: a few quick tries, each closer, then it settles.
function settle(to: number, discover = false) {
  cancelAnimationFrame(running);
  const from = cut, began = performance.now();
  if (!live) { cut = to; say(); return; }
  const tries = [-0.2, 0.16, -0.11, 0.09, -0.06, 0.045, -0.025, 0.018, 0];
  const frame = (now: number) => {
    const t = (now - began) / 1000;
    if (discover && t < 0.95) {
      const at = Math.min(tries.length - 1, Math.floor((t / 0.95) * tries.length));
      cut += (clamp(to + tries[at], 0.05, 0.95) - cut) * 0.34;
    } else {
      const s = discover ? t - 0.95 : t;
      cut = to + (discover ? 0.012 : from - to) * Math.exp(-7 * s) * Math.cos(11 * s);
      if (s > 0.9) { cut = to; say(); return; }
    }
    say();
    running = requestAnimationFrame(frame);
  };
  running = requestAnimationFrame(frame);
}

function show(m: Market, discover = false) {
  market = m;
  own = null;
  write(".question", m.question);
  verdict();
  settle(clamp(m.price, 0.05, 0.95), discover);
}

function take(p: number) {
  cancelAnimationFrame(running);
  own = cut = clamp(p, 0.03, 0.97);
  say();
}

grip.addEventListener("pointerdown", (e) => {
  grip.setPointerCapture(e.pointerId);
  grip.classList.add("held");
  e.preventDefault();
  grip.focus({ preventScroll: true });
});
grip.addEventListener("pointermove", (e) => {
  if (grip.classList.contains("held")) take(e.clientX / W);
});
const drop = () => {
  if (!grip.classList.contains("held")) return;
  grip.classList.remove("held");
  verdict();
};
grip.addEventListener("pointerup", drop);
grip.addEventListener("pointercancel", drop);
grip.addEventListener("keydown", (e) => {
  const step = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1, PageDown: -10, PageUp: 10 }[e.key];
  if (!step) return;
  e.preventDefault();
  take(Math.round(cut * 100 + step) / 100);
  verdict();
});
again.onclick = () => { own = null; verdict(); settle(market.price); grip.focus({ preventScroll: true }); };
next.onclick = () => { index = (index + 1) % state.markets.length; show(state.markets[index], true); };

onMarkets((s) => {
  const same = market && s.markets.find((m) => m.id === market.id);
  if (same) {
    market = same;
    index = s.markets.indexOf(same);
    if (own === null) { if (Math.abs(same.price - cut) > 0.002) settle(same.price); }
    else verdict();
  } else if (own === null) {
    index = Math.max(0, s.markets.findIndex((m) => m.price > 0.3 && m.price < 0.7));
    if (!market) cut = s.markets[index].price;
    show(s.markets[index], true);
  }
  next.hidden = s.markets.length < 2;
});

measure();
draw();
document.documentElement.classList.add("ready");
addEventListener("scroll", redraw, { passive: true });
addEventListener("resize", () => { measure(); redraw(); });
document.fonts.ready.then(redraw);
