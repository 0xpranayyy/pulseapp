// The opening as built (SplashView), at real speed, light and dark.
// OUT=dir node splash-final.js → OUT/final/0001.png …
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || path.join(__dirname, 'out-splash');
const FPS = 60, SECONDS = 2.4;
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

const html = `<!doctype html><html><head><style>
@font-face{font-family:AlloT;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AlloD;src:url(${font('AlloDisplay-SemiBold.woff2')})}
html,body{margin:0;background:#050506}</style></head><body><canvas id=c></canvas><script>
const S = 1.4, PW = 390, PH = 844, GAP = 60, TOP = 40;
const W = Math.round((2 * PW + 3 * GAP) * S), H = Math.round((TOP + PH + 70) * S);
const c = document.getElementById('c'); c.width = W; c.height = H; const x = c.getContext('2d');
const THEMES = [
  { name: 'Light', bg: '#FFFFFF', card: '#F5F5F7', line: '#D4D4D9', ink: '#111113', lilac: '#B9A9FF', dim: '#5C5C64' },
  { name: 'Dark', bg: '#0B0B0D', card: '#161619', line: '#34343B', ink: '#F4F4F6', lilac: '#A797FF', dim: '#A3A3AD' },
];
const D = 88, GAPW = 0.042, REST = 0.62, TICKS = 9, TI = 0.075, LOCK = 0.7, ZOOM = 0.98, T0 = 0.1;
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const lerp = (a, b, k) => a + (b - a) * k;
function bez(x1, y1, x2, y2) { return (t) => { let lo = 0, hi = 1, u = t; for (let i = 0; i < 30; i++) { u = (lo + hi) / 2; const bx = 3 * (1 - u) * (1 - u) * u * x1 + 3 * (1 - u) * u * u * x2 + u * u * u; if (bx < t) lo = u; else hi = u; } return 3 * (1 - u) * (1 - u) * u * y1 + 3 * (1 - u) * u * u * y2 + u * u * u; }; }
const snappy = bez(0.2, 0.9, 0.3, 1), zoomCurve = bez(0.7, 0, 0.84, 0.36), easeOut = bez(0, 0, 0.58, 1), settleCurve = bez(0.2, 0.8, 0.2, 1);
const spring = (t, resp, zeta) => { if (t <= 0) return 0; const w = 2 * Math.PI / resp; return 1 - Math.exp(-zeta * w * t) * Math.cos(w * Math.sqrt(1 - zeta * zeta) * t); };
const noise = (i) => { const s = Math.sin(i * 127.1 + 311.7) * 43758.5453; return s - Math.floor(s); };
function mix(h1, h2, k) { const p = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16)); const a = p(h1), b = p(h2); return 'rgb(' + a.map((v, i) => Math.round(lerp(v, b[i], k))).join(',') + ')'; }

// The SplashView timeline: split, priced, label, ring, zoom, visible, app settle.
function state(t) {
  let split = 0.5, priced = 0;
  const targets = [];
  for (let i = 0; i < TICKS; i++) { const k = (i + 1) / TICKS; targets.push([T0 + i * TI, 0.5 + (REST - 0.5) * (1 - Math.pow(1 - k, 2)) + (noise(i) - 0.5) * 0.1 * (1 - k), Math.min(1, k * 1.1)]); }
  let prevS = 0.5, prevP = 0;
  for (const [at, s, p] of targets) { if (t < at) break; const e = snappy(clamp((t - at) / TI)); split = lerp(prevS, s, e); priced = lerp(prevP, p, e); prevS = s; prevP = p; }
  const lockAt = T0 + LOCK;
  if (t >= lockAt) { const e = snappy(clamp((t - lockAt) / 0.08)); split = lerp(prevS, REST + 0.05, e); priced = 1; }
  if (t >= lockAt + 0.08) split = lerp(REST + 0.05, REST, spring(t - lockAt - 0.08, 0.34, 0.55));
  const label = easeOut(clamp((t - T0) / 0.18));
  const ring = t >= lockAt + 0.08 ? easeOut(clamp((t - lockAt - 0.08) / 0.6)) : -1;
  const openAt = lockAt + 0.08 + (ZOOM - LOCK - 0.08);
  const zoom = 1 + 43 * zoomCurve(clamp((t - openAt) / 0.42));
  const fadeAt = openAt + 0.3;
  const visible = 1 - easeOut(clamp((t - fadeAt) / 0.34));
  const settle = settleCurve(clamp((t - fadeAt) / 0.75));
  return { split, priced, label, ring, zoom, visible, settle };
}

function home(th, s) {
  x.save(); x.translate(PW / 2, PH / 2); const k = 0.965 + 0.035 * s; x.scale(k, k); x.translate(-PW / 2, -PH / 2);
  x.fillStyle = th.bg; x.fillRect(0, 0, PW, PH);
  x.fillStyle = th.ink; x.font = '600 32px AlloD'; x.fillText('Home', 20, 112);
  let tx = 20; x.font = '500 15px AlloT';
  ['For you', 'Live', 'Sports', 'Politics'].forEach((t, i) => { x.fillStyle = i ? th.dim : th.ink; x.fillText(t, tx, 150); tx += x.measureText(t).width + 22; });
  const card = (y, h) => { x.fillStyle = th.card; x.beginPath(); x.roundRect(16, y, PW - 32, h, 20); x.fill(); };
  card(180, 230); for (let i = 0; i < 3; i++) card(426 + i * 104, 92);
  x.strokeStyle = th.lilac; x.lineWidth = 2; x.beginPath();
  for (let i = 0; i <= 40; i++) { const px = 32 + i * 8, py = 330 - 40 * Math.sin(i / 6) - i * 1.2; i ? x.lineTo(px, py) : x.moveTo(px, py); } x.stroke();
  x.restore();
}

function half(cx, cy, d, split, left, color) {
  const r = d / 2, cut = cx - r + d * split, h = d * GAPW / 2;
  x.save(); x.beginPath(); x.arc(cx, cy, r, 0, Math.PI * 2); x.clip();
  x.beginPath(); left ? x.rect(cx - r - 1, cy - r - 1, cut - h - (cx - r) + 1, d + 2) : x.rect(cut + h, cy - r - 1, cx + r - cut - h + 1, d + 2); x.clip();
  x.fillStyle = color; x.fillRect(cx - r - 1, cy - r - 1, d + 2, d + 2); x.restore();
}

function phone(th, t) {
  const s = state(t);
  home(th, s.settle);
  x.globalAlpha = s.visible;
  x.fillStyle = th.bg; x.fillRect(0, 0, PW, PH);
  const cx = PW / 2, cy = PH / 2;
  if (s.ring >= 0 && s.ring < 1) { x.globalAlpha = s.visible * 0.4 * (1 - s.ring); x.strokeStyle = th.lilac; x.lineWidth = 1.5; x.beginPath(); x.arc(cx, cy, D / 2 * (1 + 1.1 * s.ring), 0, Math.PI * 2); x.stroke(); x.globalAlpha = s.visible; }
  const focus = s.split + (1 - s.split) / 2, d = D * s.zoom, ox = -(focus - 0.5) * D * (s.zoom - 1);
  half(cx + ox, cy, d, s.split, true, mix(th.line, th.ink, s.priced));
  half(cx + ox, cy, d, s.split, false, mix(th.line, th.lilac, s.priced));
  if (s.zoom < 1.5) { x.globalAlpha = s.visible * s.label; x.fillStyle = th.dim; x.font = '500 12px AlloT'; x.textAlign = 'center'; x.fillText(Math.round(s.split * 100) + '%', cx, cy + D / 2 + 30); x.textAlign = 'left'; }
  x.globalAlpha = 1;
}

window.frame = (t) => {
  x.setTransform(1, 0, 0, 1, 0, 0); x.fillStyle = '#050506'; x.fillRect(0, 0, W, H); x.scale(S, S);
  THEMES.forEach((th, i) => {
    const px = GAP + i * (PW + GAP), py = TOP;
    x.save(); x.beginPath(); x.roundRect(px, py, PW, PH, 54); x.clip(); x.translate(px, py); phone(th, t); x.restore();
    x.strokeStyle = '#2A2A30'; x.lineWidth = 3; x.beginPath(); x.roundRect(px, py, PW, PH, 54); x.stroke();
    x.fillStyle = '#7C7C86'; x.font = '500 16px AlloT'; x.textAlign = 'center'; x.fillText(th.name + '  ·  real speed', px + PW / 2, py + PH + 40); x.textAlign = 'left';
  });
  return c.toDataURL('image/png');
};
</script></body></html>`;

(async () => {
  const dir = path.join(OUT, 'final'); fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true });
  const b = await chromium.launch(); const p = await b.newPage();
  await p.setContent(html); await p.evaluate(() => document.fonts.ready);
  const n = Math.round(FPS * SECONDS);
  for (let f = 0; f < n; f++) {
    const url = await p.evaluate((t) => window.frame(t), f / FPS);
    fs.writeFileSync(path.join(dir, String(f + 1).padStart(4, '0') + '.png'), Buffer.from(url.split(',')[1], 'base64'));
  }
  await b.close(); console.log('frames', n);
})();
