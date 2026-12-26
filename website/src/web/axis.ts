// The chart is the Pulse mark drawn through time: one side below the price, the
// other above, and a gap where the price was. Its right edge is now, and the
// live order book hangs off that edge at the same prices.
import type { Book, Point, Range, Side } from "./api";
import { cents, pct } from "./format";

const N = 200;
const still = matchMedia("(prefers-reduced-motion: reduce)");
type Look = { ys: number[]; lo: number; hi: number; t0: number };

export class Axis extends HTMLElement {
  #points: Point[] = [];
  #now = 0.5;
  #book: Book = { bids: [], asks: [] };
  #side: Side = 0;
  #range: Range = "1d";
  #limit: number | null = null;
  #verb = "Buy";
  #shown: Look | null = null;
  #hover: number | null = null;
  #drag = false;
  #asked = 0;
  #tween = 0;
  #size = new ResizeObserver(() => this.#ask());

  set points(v: Point[]) { if (v !== this.#points) { this.#points = v; this.#go(true); } }
  set now(v: number) { if (v !== this.#now) { this.#now = v; this.#go(false); } }
  set book(v: Book) { if (v !== this.#book) { this.#book = v; this.#ask(); } }
  set side(v: Side) { if (v !== this.#side) { this.#side = v; this.#ask(); } }
  set range(v: Range) { this.#range = v; }
  set verb(v: string) { if (v !== this.#verb) { this.#verb = v; this.#ask(); } }
  set limit(v: number | null) { if (v !== this.#limit) { this.#limit = v; if (!this.#drag) this.#go(false); else this.#ask(); } }

  connectedCallback() {
    this.tabIndex = 0;
    this.setAttribute("role", "img");
    this.#size.observe(this);
    this.addEventListener("pointermove", (e) => this.#move(e));
    this.addEventListener("pointerdown", (e) => {
      if (!(e.target as Element).closest(".ax-pill")) return this.#move(e);
      e.preventDefault();
      this.#drag = true;
      this.setPointerCapture(e.pointerId);
    });
    const end = () => { if (this.#drag) { this.#drag = false; this.#go(false); } };
    this.addEventListener("pointerup", end);
    this.addEventListener("pointercancel", end);
    this.addEventListener("pointerleave", () => this.#look(null));
    this.addEventListener("blur", () => this.#look(null));
    this.addEventListener("keydown", (e) => {
      const step = { ArrowLeft: -4, ArrowRight: 4 }[e.key];
      if (!step) return;
      e.preventDefault();
      this.#look(Math.min(N - 1, Math.max(0, (this.#hover ?? N - 1) + step)));
    });
  }
  disconnectedCallback() { this.#size.disconnect(); cancelAnimationFrame(this.#tween); }

  #box() {
    const w = this.clientWidth, h = this.clientHeight, wide = w > 620;
    const left = wide ? 44 : 38, right = w - (wide ? 150 : 76), base = h - 28;
    return { w, h, left, right, base, wide };
  }
  #y(p: number) { const s = this.#shown!; return ((s.hi - p) / (s.hi - s.lo)) * this.#box().base; }

  #move(e: PointerEvent) {
    const r = this.getBoundingClientRect(), b = this.#box(), s = this.#shown;
    if (!s) return;
    if (this.#drag) {
      const p = s.hi - ((e.clientY - r.top) / b.base) * (s.hi - s.lo);
      this.dispatchEvent(new CustomEvent("limit", { detail: Math.min(0.999, Math.max(0.001, p)) }));
      return;
    }
    const x = (e.clientX - r.left - b.left) / (b.right - b.left);
    this.#look(x < 0 || x > 1.02 ? null : Math.round(Math.min(1, x) * (N - 1)));
  }
  #look(i: number | null) {
    if (i === this.#hover) return;
    this.#hover = i;
    const s = this.#shown;
    this.dispatchEvent(new CustomEvent("look", { detail: i === null || !s ? null : { p: s.ys[i], t: s.t0 + ((Date.now() - s.t0) * i) / (N - 1) } }));
    this.#ask();
  }

  #aim(): Look {
    const end = Date.now(), now = this.#now;
    const all = [...this.#points.filter((d) => d.t < end), { t: end, p: now }];
    if (all.length === 1) all.unshift({ t: end - 864e5, p: now });
    const t0 = all[0].t, ys: number[] = [];
    for (let i = 0, k = 0; i < N; i++) {
      const t = t0 + ((end - t0) * i) / (N - 1);
      while (k < all.length - 2 && all[k + 1].t < t) k++;
      const a = all[k], b = all[k + 1];
      ys.push(b.t === a.t ? b.p : a.p + (b.p - a.p) * Math.min(1, Math.max(0, (t - a.t) / (b.t - a.t))));
    }
    const seen = this.#limit === null ? ys : [...ys, this.#limit];
    let lo = Math.min(...seen), hi = Math.max(...seen);
    // A quiet market shouldn't look wild: never less than sixteen points tall.
    const room = Math.max(0.16, (hi - lo) * 1.32), mid = (lo + hi) / 2;
    lo = Math.max(0, Math.min(mid - room / 2, 1 - room));
    hi = Math.min(1, lo + room);
    return { ys, lo, hi, t0 };
  }
  #go(slow: boolean) {
    const to = this.#aim(), from = this.#shown;
    cancelAnimationFrame(this.#tween);
    this.setAttribute("aria-label", `Price chart: ${pct(to.ys[0])} at the start, ${pct(this.#now)} now, between ${pct(Math.min(...to.ys))} and ${pct(Math.max(...to.ys))}.`);
    if (!from || still.matches || document.hidden) { this.#shown = to; this.#ask(); return; }
    const began = performance.now(), length = slow ? 520 : 260, mix = (a: number, b: number, k: number) => a + (b - a) * k;
    const frame = (t: number) => {
      const x = Math.min(1, Math.max(0, (t - began) / length)), k = 1 - (1 - x) ** 4;
      this.#shown = x === 1 ? to : { ys: to.ys.map((y, i) => mix(from.ys[i], y, k)), lo: mix(from.lo, to.lo, k), hi: mix(from.hi, to.hi, k), t0: to.t0 };
      this.#draw();
      if (x < 1) this.#tween = requestAnimationFrame(frame);
    };
    this.#tween = requestAnimationFrame(frame);
  }
  #ask() {
    if (this.#asked) return;
    this.#asked = requestAnimationFrame(() => { this.#asked = 0; this.#draw(); });
  }

  // Only numbers and fixed words go into this markup.
  #draw() {
    const s = this.#shown, { w, h, left, right, base, wide } = this.#box();
    if (!s || w < 100) return;
    const x = (i: number) => left + (i / (N - 1)) * (right - left), y = (p: number) => this.#y(p), f = (n: number) => n.toFixed(1);
    const line = s.ys.map((p, i) => `${f(x(i))},${f(y(p))}`).join(" "), end = y(s.ys[N - 1]);
    const span = s.hi - s.lo, step = [0.02, 0.05, 0.1, 0.2, 0.25].find((n) => span / n <= 5.2) ?? 0.25;
    let ticks = "", times = "", bars = "", names = "";
    for (let p = Math.ceil(s.lo / step + 1e-6) * step; p < s.hi - span * 0.03; p += step) ticks += `<text x="0" y="${f(Math.min(base - 4, Math.max(12, y(p) + 5)))}">${Math.round(p * 100)}¢</text>`;
    const length = Date.now() - s.t0, slots = wide ? 5 : 3;
    for (let i = 0; i < slots; i++) {
      const at = (i + 0.5) / slots, d = new Date(s.t0 + length * at);
      const name = length < 9e6 ? d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }) : length < 2 * 864e5 ? d.toLocaleTimeString([], { hour: "numeric" })
        : length < 9 * 864e5 ? d.toLocaleDateString([], { weekday: "short" }) : d.toLocaleDateString([], { month: "short", day: "numeric" });
      times += `<text x="${f(left + (right - left) * at)}" y="${h - 5}" text-anchor="middle">${name}</text>`;
    }
    // The book, gathered into rows tall enough to see.
    const rows = Math.max(8, Math.floor(base / 9)), size = span / rows, sum = [new Map<number, number>(), new Map<number, number>()];
    [this.#book.bids, this.#book.asks].forEach((side, k) => side.forEach((l) => {
      if (l.p <= s.lo || l.p >= s.hi) return;
      const r = Math.floor((s.hi - l.p) / size);
      sum[k].set(r, (sum[k].get(r) ?? 0) + l.s);
    }));
    const all = [...sum[0].entries()].map(([r, n]) => ({ r, n, k: "bid" })).concat([...sum[1].entries()].map(([r, n]) => ({ r, n, k: "ask" })));
    const most = Math.max(1, ...all.map((b) => b.n)), room = wide ? 92 : 62, tall = base / rows, named: number[] = [];
    for (const b of all.sort((a, c) => c.n - a.n)) {
      const long = Math.max(3, Math.sqrt(b.n / most) * room), top = b.r * tall;
      bars += `<rect class="ax-${b.k}" x="${right + 7}" y="${f(top + 1)}" width="${f(long)}" height="${f(tall - 2)}" rx="2.5"/>`;
      if (wide && named.length < 4 && b.n >= 100 && named.every((t) => Math.abs(t - top) >= 24)) {
        named.push(top);
        names += `<text class="ax-much" x="${f(right + 14 + long)}" y="${f(top + tall / 2 + 4.5)}">${b.n >= 1e3 ? `${(b.n / 1e3).toFixed(b.n >= 1e5 ? 0 : 1)}K` : Math.round(b.n)}</text>`;
      }
    }
    const i = this.#hover, limit = this.#limit;
    const pill = limit === null ? "" : `<g><path class="ax-gap" d="M${left} ${f(y(limit))}H${right}"/><path class="ax-mine" d="M${left} ${f(y(limit))}H${right}"/>
      <g class="ax-pill" transform="translate(${right - 128} ${f(Math.min(base - 22, Math.max(22, y(limit))))})"><rect class="ax-rim" x="-4" y="-23" width="144" height="46" rx="23"/><rect class="ax-face" y="-19" width="136" height="38" rx="19"/><text x="18" y="5">${this.#verb} at ${cents(limit)}</text><path class="ax-grip" d="M114 -4l4-4 4 4M114 4l4 4 4-4"/></g></g>`;
    this.innerHTML = `<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" class="${this.#side ? "no" : "yes"}" aria-hidden="true">
      <clipPath id="ax-clip"><rect x="${left}" width="${right - left}" height="${base}" rx="${wide ? 24 : 18}"/></clipPath>
      <g clip-path="url(#ax-clip)"><polygon class="ax-over" points="${left},-4 ${line} ${right},-4"/><polygon class="ax-under" points="${left},${h} ${line} ${right},${h}"/><polyline class="ax-cut" points="${line}"/>
      ${i === null ? "" : `<path class="ax-cross" d="M${f(x(i))} 0V${base}"/>`}</g>
      ${ticks}${times}${bars}${names}${pill}
      ${i === null ? (limit === null ? `<circle class="ax-rim" cx="${right}" cy="${f(end)}" r="9"/><circle class="ax-dot" cx="${right}" cy="${f(end)}" r="5.5"/>` : "") : `<circle class="ax-rim" cx="${f(x(i))}" cy="${f(y(s.ys[i]))}" r="9"/><circle class="ax-dot" cx="${f(x(i))}" cy="${f(y(s.ys[i]))}" r="5.5"/>`}
    </svg>`;
  }
}
customElements.define("pulse-axis", Axis);
