// A market's own price history. The line runs into the cut on the right edge,
// which is the Pulse mark used as an axis: filled as high as the price is now.
import { json, percent, type Market } from "./markets";
import snapshot from "../data/markets.json";

export type Range = "1d" | "1w" | "1m" | "max";
type Point = { t: number; p: number };
const BUCKET: Record<Range, number> = { "1d": 300, "1w": 3600, "1m": 14400, max: 43200 };
const N = 180, NS = "http://www.w3.org/2000/svg";
const still = matchMedia("(prefers-reduced-motion: reduce)");
const cache = new Map<string, { at: number; points: Point[] }>();

async function history(m: Market, range: Range): Promise<Point[]> {
  const key = `${m.token}:${range}`, hit = cache.get(key);
  if (hit && Date.now() - hit.at < 120000) return hit.points;
  const out = await json(`https://data-api.polymarket.com/v2/prices-history?token_id=${m.token}&interval=${range}&bucket_seconds=${BUCKET[range]}&limit=1000`);
  const points = (out.data ?? []).map((d: any) => ({ t: Number(d.timestamp) * 1000, p: Number(d.price) }))
    .filter((d: Point) => d.t && d.p >= 0 && d.p <= 1).sort((a: Point, b: Point) => a.t - b.t);
  cache.set(key, { at: Date.now(), points });
  return points;
}
const saved = (m: Market): Point[] =>
  ((snapshot.markets as any[]).find((s) => s.id === m.id)?.history ?? []).map(([t, p]: number[]) => ({ t: t * 1000, p }));

type Look = { ys: number[]; lo: number; hi: number; t0: number; t1: number };

function look(points: Point[], now: number): Look {
  const end = Date.now(), all = [...points.filter((d) => d.t < end), { t: end, p: now }];
  if (all.length === 1) all.unshift({ t: end - 864e5, p: now });
  const t0 = all[0].t, ys: number[] = [];
  for (let i = 0, k = 0; i < N; i++) {
    const t = t0 + ((end - t0) * i) / (N - 1);
    while (k < all.length - 2 && all[k + 1].t < t) k++;
    const a = all[k], b = all[k + 1];
    ys.push(b.t === a.t ? b.p : a.p + (b.p - a.p) * Math.min(1, Math.max(0, (t - a.t) / (b.t - a.t))));
  }
  let lo = Math.min(...ys), hi = Math.max(...ys);
  // A quiet market shouldn't look wild: never less than twelve points tall.
  const room = Math.max(0.12, (hi - lo) * 1.3), mid = (lo + hi) / 2;
  lo = Math.max(0, Math.min(mid - room / 2, 1 - room)); hi = Math.min(1, lo + room);
  return { ys, lo, hi, t0, t1: end };
}

export class Chart {
  private svg: SVGSVGElement;
  private shown: Look | null = null;
  private running = 0;
  private asked = 0;
  private hover: number | null = null;
  private range: Range = "1w";
  private market!: Market;

  constructor(private box: HTMLElement, private figure: (p: number, at: number | null) => void, private facts: (lo: number, hi: number) => void) {
    this.svg = document.createElementNS(NS, "svg");
    this.svg.setAttribute("aria-hidden", "true");
    box.append(this.svg);
    new ResizeObserver(() => this.draw()).observe(box);
    const at = (e: PointerEvent) => {
      const r = box.getBoundingClientRect(), w = this.plot().w;
      this.point(Math.min(1, Math.max(0, (e.clientX - r.left) / w)));
    };
    box.addEventListener("pointermove", at);
    box.addEventListener("pointerdown", at);
    for (const type of ["pointerleave", "pointercancel", "blur"]) box.addEventListener(type, () => this.point(null));
    box.addEventListener("keydown", (e) => {
      const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
      if (!step) return;
      e.preventDefault();
      this.point(Math.min(1, Math.max(0, (this.hover ?? 1) + step * 0.03)));
    });
  }

  private plot() { return { w: Math.max(10, this.box.clientWidth - 78), h: Math.max(10, this.box.clientHeight - 30) }; }
  private point(x: number | null) {
    this.hover = x;
    if (!this.shown) return;
    const s = this.shown, i = x === null ? N - 1 : Math.round(x * (N - 1));
    this.figure(s.ys[i], x === null ? null : s.t0 + ((s.t1 - s.t0) * i) / (N - 1));
    this.draw();
  }

  async show(m: Market, range = this.range) {
    const isNew = this.market?.id !== m.id || this.range !== range;
    this.market = m; this.range = range;
    const turn = ++this.asked;
    if (isNew && !this.shown) this.set(look(saved(m), m.price));
    let points: Point[] = [];
    try { points = await history(m, range); } catch {
      // Only a week is saved with the page, so never label it as anything else.
      points = saved(m);
      if (range === "1d") points = points.filter((d) => d.t > Date.now() - 864e5);
      else range = "1w";
    }
    if (turn !== this.asked) return;
    if (range !== this.range) { this.range = range; this.box.dispatchEvent(new CustomEvent("range", { detail: range })); }
    this.box.classList.toggle("empty", !points.length);
    this.set(look(points, m.price));
    if (!points.length) {
      this.facts(NaN, NaN);
      this.box.setAttribute("aria-label", "No price history right now.");
    }
  }

  private set(next: Look) {
    cancelAnimationFrame(this.running);
    this.facts(Math.min(...next.ys), Math.max(...next.ys));
    this.box.setAttribute("aria-label", `Price chart. ${percent(next.ys[0])} at the start, ${percent(next.ys[N - 1])} now, between ${percent(Math.min(...next.ys))} and ${percent(Math.max(...next.ys))}.`);
    const from = this.shown;
    if (!from || still.matches) { this.shown = next; this.point(this.hover); return; }
    const began = performance.now(), mix = (a: number, b: number, k: number) => a + (b - a) * k;
    const frame = (now: number) => {
      const t = Math.min(1, (now - began) / 520), k = 1 - (1 - t) ** 4;
      this.shown = t === 1 ? next : { ys: next.ys.map((y, i) => mix(from.ys[i], y, k)), lo: mix(from.lo, next.lo, k), hi: mix(from.hi, next.hi, k), t0: next.t0, t1: next.t1 };
      this.point(this.hover);
      if (t < 1) this.running = requestAnimationFrame(frame);
    };
    this.running = requestAnimationFrame(frame);
  }

  private draw() {
    const s = this.shown;
    if (!s) return;
    const { w, h } = this.plot(), W = w + 78, H = h + 30;
    const x = (i: number) => (i / (N - 1)) * (w - 5), y = (p: number) => 6 + (h - 12) * (1 - (p - s.lo) / (s.hi - s.lo));
    const span = s.hi - s.lo, step = [0.02, 0.05, 0.1, 0.2, 0.25].find((n) => span / n <= 4.6) ?? 0.25;
    let ticks = "";
    for (let p = Math.ceil(s.lo / step - 1e-6) * step; p <= s.hi + 1e-6; p += step)
      ticks += `<path class="grid" d="M0 ${y(p).toFixed(1)}H${w}"/><text x="${w + 34}" y="${(y(p) + 5).toFixed(1)}">${Math.round(p * 100)}%</text>`;
    const long = s.t1 - s.t0 > 9 * 864e5, day = s.t1 - s.t0 < 2 * 864e5, count = w < 420 ? 3 : 4;
    let times = "";
    for (let i = 0; i < count; i++) {
      const d = new Date(s.t0 + ((s.t1 - s.t0) * i) / count);
      const name = day ? d.toLocaleTimeString([], { hour: "numeric" }) : long ? d.toLocaleDateString("en-US", { month: "short", day: "numeric" }) : d.toLocaleDateString("en-US", { weekday: "short" });
      times += `<text x="${((w * i) / count).toFixed(0)}" y="${H - 5}">${name}</text>`;
    }
    const line = s.ys.map((p, i) => `${i ? "L" : "M"}${x(i).toFixed(1)} ${y(p).toFixed(1)}`).join("");
    const end = y(s.ys[N - 1]), i = this.hover === null ? N - 1 : Math.round(this.hover * (N - 1));
    this.svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
    this.svg.innerHTML = `${ticks}${times}
      <clipPath id="cut-clip"><rect x="${w + 6}" y="0" width="16" height="${h}" rx="8"/></clipPath>
      <g clip-path="url(#cut-clip)"><rect class="cut-no" x="${w + 6}" y="0" width="16" height="${Math.max(0, end - 2.5)}"/><rect class="cut-yes" x="${w + 6}" y="${end + 2.5}" width="16" height="${Math.max(0, h - end)}"/></g>
      ${this.hover === null ? "" : `<path class="cross" d="M${x(i).toFixed(1)} 0V${h}"/>`}
      <path class="line" d="${line}"/>
      <circle class="dot" cx="${x(i).toFixed(1)}" cy="${y(s.ys[i]).toFixed(1)}" r="5.5"/>`;
  }
}
