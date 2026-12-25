// A wide first pass at a Pulse character: twelve original directions, each
// on its pastel with a name, the idea, an app icon and a small-size check.
// Writes docs/design/logo/logo-options.png.
//
//   SCALE=2 node logo-options.js     (OUT=dir to redirect)

const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const UV = '#5B3FE6', LILAC = '#C9BEFF', INK = '#17132B', PEACH = '#FF9E6B', BUTTER = '#F5B323', SKY = '#5C9DFF';
const PASTEL = ['#ECE8FF', '#FFE8DA', '#E1ECFF', '#FFF1C7', '#F1EDE6'];

// Two eyes: tall ovals with a small catch-light, so they read as eyes and
// not as dots.
const eyes = (pts, colour, glint, s = 1) => pts.map(([x, y]) =>
  `<ellipse cx="${x}" cy="${y}" rx="${8 * s}" ry="${11 * s}" fill="${colour}"/>` +
  (glint ? `<circle cx="${x + 2.5 * s}" cy="${y - 4 * s}" r="${2.6 * s}" fill="${glint}"/>` : '')).join('');

const round = (d, fill, w = 16) => `<path d="${d}" fill="${fill}" stroke="${fill}" stroke-width="${w}" stroke-linejoin="round" stroke-linecap="round"/>`;

function star(cx, cy, n, r1, r2, rot = -90) {
  let d = '';
  for (let i = 0; i < n * 2; i++) {
    const r = i % 2 ? r2 : r1, a = (rot + i * 180 / n) * Math.PI / 180;
    d += `${i ? 'L' : 'M'}${(cx + r * Math.cos(a)).toFixed(1)} ${(cy + r * Math.sin(a)).toFixed(1)} `;
  }
  return d + 'Z';
}

// Each draw(p) takes a palette: a = main body, b = second colour,
// e = eyes, g = catch-light (or null), line = line work.
const options = [
  { name: 'Bean', idea: 'A lopsided bean that leans in, curious. Soft, warm, nothing technical — the friendliest way in.',
    draw: p => `<path d="M62 48 C104 18 172 42 166 102 C161 152 120 176 80 166 C40 156 24 121 34 90 C40 70 46 59 62 48 Z" fill="${p.a}"/>
      ${eyes([[88, 102], [124, 96]], p.e, p.g)}` },
  { name: 'Echo', idea: 'A little ghost whose hem is one heartbeat. Reads as a character first, a pulse second.',
    draw: p => round('M44 108 C44 58 74 34 100 34 C126 34 156 58 156 108 L156 158 L136 158 L128 146 L118 178 L106 132 L98 158 L44 158 Z', p.a, 14)
      + eyes([[82, 98], [118, 98]], p.e, p.g) },
  { name: 'Trace', idea: 'The pulse line itself, running — a thick heartbeat with a head at the front. Pure motion.',
    draw: p => `<path d="M18 132 L52 132 L66 112 L80 150 L100 66 L120 142 L134 126" fill="none" stroke="${p.a}" stroke-width="26" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="158" cy="120" r="32" fill="${p.a}"/><path d="M134 126 L140 124" stroke="${p.a}" stroke-width="26" stroke-linecap="round"/>
      ${eyes([[150, 116], [170, 116]], p.e, p.g, 0.8)}` },
  { name: 'Beat', idea: 'A soft burst, the moment a market moves. Energetic, celebratory, made for an order going through.',
    draw: p => round(star(100, 104, 9, 74, 54), p.a, 20) + eyes([[86, 102], [114, 102]], p.e, p.g) },
  { name: 'Lub', idea: 'A heart with legs. The most direct “pulse”, and an easy one to love — but common.',
    draw: p => `<path d="M100 160 C44 124 26 96 36 70 C46 45 80 40 100 68 C120 40 154 45 164 70 C174 96 156 124 100 160 Z" fill="${p.a}"/>
      <path d="M86 158 L84 178 M114 158 L116 178" stroke="${p.line}" stroke-width="9" stroke-linecap="round"/>
      ${eyes([[82, 92], [118, 92]], p.e, p.g)}` },
  { name: 'Tug', idea: 'The app’s odds bar as a creature: two sides of one market pulling together. Ownable, and it can shift its split.',
    draw: p => `<rect x="26" y="62" width="148" height="80" rx="40" fill="${p.b}"/><path d="M66 62 L112 62 L112 142 L66 142 A40 40 0 0 1 66 62 Z" fill="${p.a}"/>
      ${eyes([[82, 98], [138, 98]], p.e, p.g, 0.9)}` },
  { name: 'p', idea: 'A lowercase p that is also a face: the bowl is the head, the stem a single leg. Doubles as a monogram.',
    draw: p => `<rect x="54" y="56" width="34" height="124" rx="17" fill="${p.a}"/><circle cx="112" cy="92" r="54" fill="${p.a}"/>
      ${eyes([[104, 90], [134, 90]], p.e, p.g, 0.95)}` },
  { name: 'Spark', idea: 'A four-point sparkle with a face: the flash of a price changing. Light, sharp, a little magical.',
    draw: p => round('M100 22 C107 80 120 93 178 100 C120 107 107 120 100 178 C93 120 80 107 22 100 C80 93 93 80 100 22 Z', p.a, 10)
      + eyes([[90, 98], [110, 98]], p.e, p.g, 0.7) },
  { name: 'Puff', idea: 'A cloud of opinion — the crowd that sets every price. Soft and calm, good on a pastel.',
    draw: p => `<g fill="${p.a}"><circle cx="66" cy="118" r="40"/><circle cx="104" cy="88" r="48"/><circle cx="142" cy="116" r="40"/><rect x="40" y="110" width="128" height="48" rx="24"/></g>
      ${eyes([[88, 114], [120, 114]], p.e, p.g)}` },
  { name: 'Ping', idea: 'A round buddy with an antenna catching the signal. Says “live” and “alerts” without words.',
    draw: p => `<path d="M100 66 L100 34" stroke="${p.line}" stroke-width="8" stroke-linecap="round"/><circle cx="100" cy="28" r="12" fill="${p.b}"/>
      <path d="M78 18 A30 30 0 0 0 78 38 M122 18 A30 30 0 0 1 122 38" fill="none" stroke="${p.b}" stroke-width="6" stroke-linecap="round"/>
      <rect x="34" y="62" width="132" height="116" rx="56" fill="${p.a}"/>${eyes([[82, 118], [118, 118]], p.e, p.g)}` },
  { name: 'Dew', idea: 'A single drop, pointed up: one beat, distilled. Calm and premium; the quietest of the set.',
    draw: p => `<path d="M100 22 C128 66 162 98 162 130 C162 164 134 182 100 182 C66 182 38 164 38 130 C38 98 72 66 100 22 Z" fill="${p.a}"/>
      ${eyes([[84, 130], [116, 130]], p.e, p.g)}` },
  { name: 'Pair', idea: 'Two friends, one tall and one small — the two sides of every market. Warm, social, a family to grow.',
    draw: p => `<path d="M48 178 C40 118 46 58 88 52 C124 48 132 100 128 178 Z" fill="${p.a}"/>
      <path d="M112 178 C108 138 120 108 146 108 C174 108 178 146 170 178 Z" fill="${p.b}"/>
      ${eyes([[78, 96], [104, 94]], p.e, p.g, 0.85)}${eyes([[136, 138], [156, 138]], p.e, p.g, 0.7)}` },
];

const hero = (o, i) => ({ a: [UV, UV, UV, BUTTER, UV, UV, UV, UV, SKY, UV, UV, UV][i], b: [LILAC, LILAC, LILAC, LILAC, LILAC, PEACH, LILAC, LILAC, LILAC, PEACH, LILAC, PEACH][i],
  e: i === 3 || i === 8 ? INK : '#FFFFFF', g: i === 3 || i === 8 ? '#FFFFFF' : null, line: INK });
const iconPalette = { a: '#FFFFFF', b: LILAC, e: UV, g: null, line: '#FFFFFF' };
const tinyPalette = { a: INK, b: '#8E89A3', e: '#FFFFFF', g: null, line: INK };

const svg = (inner, size) => `<svg viewBox="0 0 200 200" width="${size}" height="${size}" style="display:block;overflow:visible">${inner}</svg>`;

const tile = (o, i) => `<div class="tile">
  <div class="stage" style="background:${PASTEL[i % PASTEL.length]}">${svg(o.draw(hero(o, i)), 210)}<span class="num">${String(i + 1).padStart(2, '0')}</span></div>
  <div class="meta">
    <div><h2>${o.name}</h2><p>${o.idea}</p></div>
    <div class="minis"><div class="icon">${svg(o.draw(iconPalette), 46)}</div>${svg(o.draw(tinyPalette), 24)}</div>
  </div></div>`;

const css = `
@font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
body { font-family: AlloText; background: #F4F3EF; color: ${INK}; padding: 56px; width: 1840px; }
h1 { font: 700 44px AlloDisplay; letter-spacing: -1.4px; }
.sub { font-size: 17px; color: #5d5a6b; margin: 8px 0 36px; max-width: 1000px; line-height: 1.45; }
.grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 20px; }
.tile { background: #fff; border: 1px solid #E2E0DA; border-radius: 30px; overflow: hidden; }
.stage { height: 300px; display: grid; place-items: center; position: relative; }
.num { position: absolute; top: 16px; left: 18px; font: 500 13px AlloText; color: rgba(23,19,43,.5); }
.meta { display: flex; gap: 14px; padding: 18px 20px 20px; align-items: flex-start; }
.meta > div:first-child { flex: 1; }
h2 { font: 700 24px AlloDisplay; letter-spacing: -.5px; }
.meta p { font-size: 14px; line-height: 1.42; color: #5d5a6b; margin-top: 4px; }
.minis { display: flex; flex-direction: column; align-items: center; gap: 10px; }
.icon { width: 64px; height: 64px; border-radius: 15px; background: ${UV}; display: grid; place-items: center; }
`;

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
  <h1>Pulse — twelve directions</h1>
  <p class="sub">A wide first pass, to react to rather than to choose from as finished marks. Each is an original character with one idea behind it; beside each, how it would sit in an app icon and at 24 pt. Pick the ones that feel right, or the ones that are close, and the next round goes deep on those.</p>
  <div class="grid">${options.map(tile).join('')}</div>
</body></html>`;

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pulse-logo-'));
  fs.cpSync(path.join(__dirname, 'fonts'), path.join(dir, 'fonts'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'index.html'), html);
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1840, height: 900 }, deviceScaleFactor: Number(process.env.SCALE || 1) });
  await page.goto('file://' + path.join(dir, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  const out = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
  await page.screenshot({ path: path.join(out, 'logo-options.png'), fullPage: true });
  await browser.close();
  fs.rmSync(dir, { recursive: true, force: true });
  console.log('wrote', path.join(out, 'logo-options.png'));
})();
