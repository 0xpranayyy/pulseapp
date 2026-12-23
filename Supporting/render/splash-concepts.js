// Five opening-animation concepts for Pulse, side by side, as frames for a video.
// OUT=dir node splash-concepts.js  →  OUT/frames/0001.png …, OUT/board.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const OUT = process.env.OUT || path.join(__dirname, 'out-splash');
const FPS = 30, SECONDS = 4.2;
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

const html = `<!doctype html><html><head><style>
@font-face{font-family:AlloD;src:url(${font('AlloDisplay-SemiBold.woff2')})}
@font-face{font-family:AlloT;src:url(${font('AlloText-Medium.woff2')})}
html,body{margin:0;background:#050506}
</style></head><body><canvas id=c></canvas><script>
const S = 1.15;                       // board scale
const PW = 390, PH = 844, GAP = 46, TOP = 70, LABEL = 120;
const N = 5;
const W = Math.round((N * PW + (N + 1) * GAP) * S), H = Math.round((TOP + PH + LABEL) * S);
const c = document.getElementById('c'); c.width = W; c.height = H;
const x = c.getContext('2d');
const C = { bg: '#0B0B0D', card: '#161619', line: '#34343B', ink: '#F4F4F6', lilac: '#A797FF', dim: '#A3A3AD' };
const D = 88, GAPW = 0.042, REST = 0.62;

const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const seg = (t, a, b) => clamp((t - a) / (b - a));
const outC = (k) => 1 - Math.pow(1 - k, 3);
const inOut = (k) => k < 0.5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2;
const inC = (k) => k * k * k;
const spring = (k, w = 16, d = 6) => k <= 0 ? 0 : 1 - Math.exp(-d * k) * Math.cos(w * k);
const rnd = (i) => { const s = Math.sin(i * 127.1 + 311.7) * 43758.5453; return s - Math.floor(s); };
const lerp = (a, b, k) => a + (b - a) * k;
function mix(h1, h2, k) {
  const p = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  const a = p(h1), b = p(h2);
  return 'rgb(' + a.map((v, i) => Math.round(lerp(v, b[i], k))).join(',') + ')';
}

// The mark: a circle cut at \`split\`, ink left, lilac right.
function mark(cx, cy, d, split, o = {}) {
  const r = d / 2, cut = cx - r + d * split, half = d * (o.gap ?? GAPW) / 2;
  const sx = o.sx ?? 1, sy = o.sy ?? 1;
  const base = x.globalAlpha;
  for (const side of ['L', 'R']) {
    x.save();
    x.translate(cx + (side === 'L' ? (o.offL || 0) : (o.offR || 0)), cy + (o.lift || 0));
    x.scale(sx, sy);
    x.translate(-cx, -cy);
    x.beginPath(); x.arc(cx, cy, r, 0, Math.PI * 2); x.clip();
    x.beginPath();
    if (side === 'L') x.rect(cx - r - 2, cy - r - 2, cut - half - (cx - r) + 2, d + 4);
    else x.rect(cut + half, cy - r - 2, cx + r - cut - half + 2, d + 4);
    x.clip();
    if (o.fill) o.fill(side, cx, cy, r);
    else { x.globalAlpha = base * (side === 'L' ? (o.aL ?? 1) : (o.aR ?? 1)); x.fillStyle = side === 'L' ? (o.cL || C.ink) : (o.cR || C.lilac); x.fillRect(cx - r - 2, cy - r - 2, d + 4, d + 4); }
    x.restore();
  }
}

function ring(cx, cy, d, k, alpha = 0.4) {
  if (k <= 0 || k >= 1) return;
  x.strokeStyle = C.lilac; x.globalAlpha = alpha * (1 - k); x.lineWidth = 1.5;
  x.beginPath(); x.arc(cx, cy, d / 2 * (1 + k * 1.1), 0, Math.PI * 2); x.stroke(); x.globalAlpha = 1;
}

// A sketch of Home for the handover.
function home(a, rise = 0) {
  if (a <= 0) return;
  x.save(); x.globalAlpha = a; x.translate(0, rise);
  x.fillStyle = C.ink; x.font = '600 32px AlloD'; x.fillText('Home', 20, 112);
  const tabs = ['For you', 'Live', 'Sports', 'Politics']; let tx = 20;
  x.font = '500 15px AlloT';
  tabs.forEach((t, i) => { x.fillStyle = i ? C.dim : C.ink; x.fillText(t, tx, 150); tx += x.measureText(t).width + 22; });
  x.fillStyle = C.ink; x.fillRect(20, 158, 52, 2);
  const card = (y, h) => { x.fillStyle = C.card; x.beginPath(); x.roundRect(16, y, PW - 32, h, 20); x.fill(); };
  card(180, 230);
  x.fillStyle = C.line; x.beginPath(); x.roundRect(32, 200, 180, 14, 7); x.fill();
  x.beginPath(); x.roundRect(32, 222, 120, 10, 5); x.fill();
  // A little odds chart in the card.
  x.strokeStyle = C.lilac; x.lineWidth = 2; x.beginPath();
  for (let i = 0; i <= 40; i++) { const px = 32 + i * 8, py = 330 - 40 * Math.sin(i / 6) - i * 1.2; i ? x.lineTo(px, py) : x.moveTo(px, py); }
  x.stroke();
  for (let i = 0; i < 3; i++) card(426 + i * 104, 92);
  x.restore();
}

// ---------- Concepts: each draws one phone at time t (seconds) ----------
const cx = PW / 2, cy = PH / 2;

const concepts = [
{ name: 'Price discovery', note: 'The cut ticks like a live price, colour arrives as it prices, then it locks on a beat and the camera dives into the lilac.',
  draw(t) {
    const appear = outC(seg(t, 0, 0.35));
    const priced = seg(t, 0.4, 1.5);
    let split = 0.5;
    if (t > 0.35) {
      const step = Math.floor((t - 0.35) / 0.085);
      const amp = 0.09 * (1 - priced);
      split = lerp(0.5, REST, inOut(priced)) + (rnd(step) - 0.5) * amp;
    }
    const lock = seg(t, 1.55, 2.3);
    if (t >= 1.55) split = REST + 0.07 * Math.sin(lock * Math.PI) * (1 - lock) * 1.6;
    const zoom = seg(t, 2.45, 3.25);
    const z = 1 + inC(zoom) * 46;
    const focusX = cx - D / 2 + D * (REST + (1 - REST) / 2);
    x.save();
    x.translate(focusX, cy); x.scale(z, z); x.translate(-focusX, -cy);
    const settleOut = seg(t, 3.25, 3.5);
    x.globalAlpha = appear * (1 - settleOut);
    mark(cx, cy, D * lerp(0.86, 1, appear), split, { cL: mix(C.line, C.ink, outC(priced)), cR: mix(C.line, C.lilac, outC(priced)) });
    x.restore();
    ring(cx, cy, D, seg(t, 1.6, 2.4));
    // The price under the mark.
    const pa = seg(t, 0.4, 0.6) * (1 - seg(t, 2.3, 2.5));
    if (pa > 0) { x.globalAlpha = pa; x.fillStyle = C.dim; x.font = '500 15px AlloT'; x.textAlign = 'center';
      x.fillText(Math.round(split * 100) + '%', cx, cy + D / 2 + 34); x.textAlign = 'left'; x.globalAlpha = 1; }
    // The lilac fills the screen, then settles into the app.
    const flood = seg(t, 3.0, 3.25), settle = seg(t, 3.25, 3.75);
    if (flood > 0) { x.globalAlpha = flood * (1 - settle); x.fillStyle = C.lilac; x.fillRect(0, 0, PW, PH); x.globalAlpha = 1; }
    home(outC(settle), 18 * (1 - outC(settle)));
  } },

{ name: 'Heartbeat', note: 'A lilac line runs in and spikes once; the spike becomes the cut and the mark opens out of it, beats twice, then parts to let the app through.',
  draw(t) {
    const run = seg(t, 0.1, 1.0);
    const open = outC(seg(t, 1.0, 1.45));
    const fadeLine = seg(t, 1.1, 1.5);
    const cutX = cx - D / 2 + D * REST;
    // The line: flat, then one beat at the cut.
    if (fadeLine < 1) {
      x.strokeStyle = C.lilac; x.lineWidth = 2.2; x.lineJoin = 'round'; x.lineCap = 'round'; x.globalAlpha = 1 - fadeLine;
      const head = lerp(-10, PW + 10, inOut(run) * 0.62 + (run >= 1 ? 0.38 * seg(t, 1.0, 1.3) : 0));
      const pts = [[-10, cy], [cutX - 26, cy], [cutX - 16, cy - 14], [cutX - 8, cy + 10], [cutX, cy - D * 0.62], [cutX + 7, cy + D * 0.5], [cutX + 15, cy - 8], [cutX + 24, cy], [PW + 10, cy]];
      x.beginPath(); let started = false;
      for (let i = 0; i < pts.length; i++) {
        const [px, py] = pts[i]; if (px > head) { const [qx, qy] = pts[i - 1]; const k = (head - qx) / (px - qx); x.lineTo(lerp(qx, px, k), lerp(qy, py, k)); break; }
        started ? x.lineTo(px, py) : x.moveTo(px, py); started = true;
      }
      x.stroke(); x.globalAlpha = 1;
    }
    if (open > 0) {
      const b1 = seg(t, 1.6, 1.85), b2 = seg(t, 1.95, 2.25);
      const tick = 0.06 * (Math.sin(b1 * Math.PI) + Math.sin(b2 * Math.PI));
      const part = inOut(seg(t, 2.6, 3.15));
      x.save();
      // Open out from the cut: a widening window around it.
      x.beginPath(); x.rect(cutX - (D + 40) * open, 0, (D + 40) * 2 * open, PH); x.clip();
      x.globalAlpha = 1 - seg(t, 2.95, 3.2);
      mark(cx, cy, D * (1 + part * 0.3), REST + tick, { offL: -PW * 0.55 * part, offR: PW * 0.55 * part });
      x.restore();
      ring(cx, cy, D, b1, 0.35); ring(cx, cy, D, b2, 0.35);
    }
    home(outC(seg(t, 2.85, 3.5)), 20 * (1 - outC(seg(t, 2.85, 3.5))));
  } },

{ name: 'Blink', note: 'Personality from motion alone: the two halves blink like eyes, glance left then right as the cut darts, settle, and hop into the app.',
  draw(t) {
    const appear = outC(seg(t, 0, 0.3));
    const blink = (a) => { const k = seg(t, a, a + 0.22); return 1 - 0.92 * Math.sin(k * Math.PI); };
    let sy = Math.min(blink(0.55), blink(1.75), blink(2.05));
    // Glances: the cut darts left, right, then rests.
    let split = REST;
    if (t > 1.0 && t < 1.6) {
      const g = seg(t, 1.0, 1.6);
      split = g < 0.4 ? lerp(REST, 0.5, outC(g / 0.4)) : lerp(0.5, 0.72, outC((g - 0.4) / 0.3));
      if (g > 0.7) split = lerp(0.72, REST, spring((g - 0.7) / 0.3, 12, 5));
    }
    // Hop: squash, stretch up, land squash, then rise out.
    const crouch = seg(t, 2.45, 2.6), jump = seg(t, 2.6, 3.0);
    let lift = 0, sx = 1;
    if (crouch > 0 && jump === 0) { sy *= 1 - 0.18 * crouch; sx = 1 + 0.12 * crouch; lift = 8 * crouch; }
    if (jump > 0) { sy = lerp(1.18, 1, jump); sx = lerp(0.9, 1, jump); lift = -inC(jump) * PH * 0.62; }
    x.globalAlpha = appear * (1 - seg(t, 2.85, 3.0));
    mark(cx, cy, D * lerp(0.8, 1, appear), split, { sy, sx, lift });
    x.globalAlpha = 1;
    // A soft shadow that stays on the floor.
    x.fillStyle = 'rgba(167,151,255,' + (0.12 * appear * (1 - seg(t, 2.6, 2.9))) + ')';
    x.beginPath(); x.ellipse(cx, cy + D / 2 + 18, D * 0.34 * (lift < 0 ? 0.6 : 1), 5, 0, 0, Math.PI * 2); x.fill();
    home(outC(seg(t, 2.9, 3.45)), 20 * (1 - outC(seg(t, 2.9, 3.45))));
  } },

{ name: 'Glass level', note: 'A glass circle fills with lilac like a chance rising; the cut slices it, the left turns to ink, a highlight sweeps, and the liquid floods up into the app.',
  draw(t) {
    const appear = outC(seg(t, 0, 0.35));
    const level = inOut(seg(t, 0.35, 1.45));
    const slice = outC(seg(t, 1.5, 1.85));
    const sweep = seg(t, 1.9, 2.5);
    const flood = inOut(seg(t, 2.55, 3.3));
    const r = D / 2;
    x.globalAlpha = appear * (1 - seg(t, 2.95, 3.15));
    // Glass.
    x.fillStyle = 'rgba(255,255,255,0.04)'; x.strokeStyle = 'rgba(255,255,255,0.22)'; x.lineWidth = 1.2;
    x.beginPath(); x.arc(cx, cy, r, 0, Math.PI * 2); x.fill(); x.stroke();
    x.globalAlpha = 1;
    const surface = (yBase, amp, phase) => {
      x.beginPath(); x.moveTo(-10, PH + 10);
      for (let px = -10; px <= PW + 10; px += 6) x.lineTo(px, yBase + Math.sin(px / 14 + phase) * amp);
      x.lineTo(PW + 10, PH + 10); x.closePath();
    };
    const amp = 3.5 * (1 - slice * 0.6) + 2 * flood;
    const yLevel = lerp(cy + r, cy - r - 4, level);
    const gone = seg(t, 2.95, 3.15);
    x.globalAlpha = 1 - gone;
    // The liquid inside the glass, cut once it's full.
    mark(cx, cy, D, REST, { gap: GAPW * slice, fill: (side) => {
      surface(yLevel, amp, t * 7); x.fillStyle = side === 'L' ? mix(C.lilac, C.ink, slice) : C.lilac; x.fill();
    } });
    x.globalAlpha = 1;
    // Highlight sweeping across the glass.
    if (sweep > 0 && sweep < 1) {
      x.save(); x.beginPath(); x.arc(cx, cy, r, 0, Math.PI * 2); x.clip();
      const hx = lerp(cx - r * 1.6, cx + r * 1.6, inOut(sweep));
      const g = x.createLinearGradient(hx - 18, 0, hx + 18, 0);
      g.addColorStop(0, 'rgba(255,255,255,0)'); g.addColorStop(0.5, 'rgba(255,255,255,0.55)'); g.addColorStop(1, 'rgba(255,255,255,0)');
      x.fillStyle = g; x.translate(hx, cy); x.rotate(0.35); x.fillRect(-18, -r * 2, 36, r * 4); x.restore();
    }
    // The flood: the lilac surface rises up the whole screen.
    if (flood > 0) {
      surface(lerp(PH + 20, -30, flood), 6, t * 6); x.fillStyle = C.lilac; x.globalAlpha = 1 - seg(t, 3.25, 3.6); x.fill(); x.globalAlpha = 1;
    }
    home(outC(seg(t, 3.2, 3.7)), 18 * (1 - outC(seg(t, 3.2, 3.7))));
  } },

{ name: 'Market forms', note: 'Trades fall in as dots, each to the side it backed, and pack into the two halves of the mark; it beats, and the dots scatter outward as the app arrives.',
  draw(t) {
    const r = D / 2, cut = REST;
    const fill = seg(t, 0.55, 1.85);
    const total = 70, landed = [];
    for (let i = 0; i < total; i++) {
      const left = rnd(i * 3.1) < cut;
      const born = 0.05 + (i / total) * 1.5;
      const k = seg(t, born, born + 0.55);
      if (k <= 0) continue;
      // Where it lands: a point in its half of the circle.
      const ang = rnd(i * 7.7) * Math.PI * 2, rad = Math.sqrt(rnd(i * 5.3)) * r * 0.85;
      let tx = cx + Math.cos(ang) * rad, ty = cy + Math.sin(ang) * rad;
      const cutX = cx - r + D * cut;
      if (left && tx > cutX - 4) tx = cutX - 4 - rnd(i) * 20; if (!left && tx < cutX + 4) tx = cutX + 4 + rnd(i) * 14;
      const sx0 = rnd(i * 2.2) * PW, sy0 = -20;
      const e = outC(k);
      const px = lerp(sx0, tx, e), py = lerp(sy0, ty, e) - Math.sin(e * Math.PI) * 40;
      const a = (1 - seg(t, 1.9, 2.2)) * (k < 1 ? 1 : 1 - seg(t, born + 0.55, born + 0.9) * 0.6);
      x.globalAlpha = a; x.fillStyle = left ? C.ink : C.lilac;
      x.beginPath(); x.arc(px, py, 2.4 + rnd(i * 9) * 2.2, 0, Math.PI * 2); x.fill();
    }
    x.globalAlpha = 1;
    // The halves fill in behind the dots.
    const solid = outC(fill);
    const beat = seg(t, 2.05, 2.4);
    const scatter = seg(t, 2.65, 3.2);
    if (solid > 0) {
      x.globalAlpha = solid * (1 - scatter);
      mark(cx, cy, D * (1 + 0.12 * Math.sin(beat * Math.PI)), REST + 0.05 * Math.sin(beat * Math.PI));
      x.globalAlpha = 1;
    }
    ring(cx, cy, D, beat, 0.4);
    // Scatter: the mark bursts back into dots that fly outward.
    if (scatter > 0 && scatter < 1) {
      for (let i = 0; i < 60; i++) {
        const ang = rnd(i * 4.4) * Math.PI * 2, sp = 140 + rnd(i * 1.9) * 420;
        const e = outC(scatter);
        x.globalAlpha = 1 - scatter; x.fillStyle = rnd(i * 3.1) < cut ? C.ink : C.lilac;
        x.beginPath(); x.arc(cx + Math.cos(ang) * (r * 0.6 + sp * e), cy + Math.sin(ang) * (r * 0.6 + sp * e), 2.6, 0, Math.PI * 2); x.fill();
      }
      x.globalAlpha = 1;
    }
    home(outC(seg(t, 2.95, 3.5)), 18 * (1 - outC(seg(t, 2.95, 3.5))));
  } },
];

function phoneFrame(px, py) {
  x.fillStyle = C.bg; x.beginPath(); x.roundRect(px, py, PW, PH, 54); x.fill();
  x.strokeStyle = '#2A2A30'; x.lineWidth = 3; x.stroke();
}

window.frame = (t) => {
  x.setTransform(1, 0, 0, 1, 0, 0); x.fillStyle = '#050506'; x.fillRect(0, 0, W, H);
  x.scale(S, S);
  concepts.forEach((cpt, i) => {
    const px = GAP + i * (PW + GAP), py = TOP;
    phoneFrame(px, py);
    x.save(); x.beginPath(); x.roundRect(px, py, PW, PH, 54); x.clip(); x.translate(px, py);
    cpt.draw(t);
    // Status bar and island.
    x.globalAlpha = 1; x.fillStyle = '#000'; x.beginPath(); x.roundRect(PW / 2 - 62, 12, 124, 36, 18); x.fill();
    x.fillStyle = C.ink; x.font = '600 16px AlloT'; x.fillText('9:41', 38, 36);
    x.restore();
    x.fillStyle = C.ink; x.font = '600 26px AlloD'; x.textAlign = 'center';
    x.fillText(String.fromCharCode(65 + i) + '  ' + cpt.name, px + PW / 2, py + PH + 48); x.textAlign = 'left';
    x.fillStyle = '#7C7C86'; x.font = '500 14px AlloT';
    const words = cpt.note.split(' '); let line = '', ly = py + PH + 76;
    for (const w of words) { const test = line ? line + ' ' + w : w; if (x.measureText(test).width > PW - 16) { x.fillText(line, px + 8, ly); line = w; ly += 19; } else line = test; }
    x.fillText(line, px + 8, ly);
  });
  x.fillStyle = '#7C7C86'; x.font = '500 16px AlloT'; x.fillText('Pulse · opening animation concepts · dark', GAP, 40);
  return c.toDataURL('image/png');
};
window.size = [W, H];
</script></body></html>`;

(async () => {
  fs.mkdirSync(path.join(OUT, 'frames'), { recursive: true });
  const browser = await chromium.launch();
  const page = await browser.newPage();
  await page.setContent(html);
  await page.evaluate(() => document.fonts.ready);
  const frames = Math.round(FPS * SECONDS);
  for (let f = 0; f < frames; f++) {
    const url = await page.evaluate((t) => window.frame(t), f / FPS);
    fs.writeFileSync(path.join(OUT, 'frames', String(f + 1).padStart(4, '0') + '.png'), Buffer.from(url.split(',')[1], 'base64'));
  }
  // A storyboard: each concept at five moments.
  await browser.close();
  console.log('frames', frames);
})();
