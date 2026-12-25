// Logo concepts for Pulse: three original characters, each drawn as a
// mark, an app icon (light and dark), a lockup with the Allo wordmark,
// four expressions and a small-size check. Writes docs/design/logo/logo-concepts.png.
//
//   node logo.js            (SCALE=2 for a retina render, OUT=dir to redirect)

const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const UV = '#5B3FE6', UV_DARK = '#8A76FF', INK = '#17132B', LAVENDER = '#ECE8FF', NIGHT = '#0B0B0D';

// ---------- Eyes ----------
// Expressions share one vocabulary across concepts, so the character can
// stand in for status glyphs later (placed, empty, error, done).
function eye(kind, x, y, s, colour) {
  const w = 5.5 * s;
  switch (kind) {
    case 'happy': return `<path d="M${x - 7 * s} ${y + 3 * s} Q${x} ${y - 9 * s} ${x + 7 * s} ${y + 3 * s}" fill="none" stroke="${colour}" stroke-width="${w}" stroke-linecap="round"/>`;
    case 'wow': return `<circle cx="${x}" cy="${y}" r="${9.5 * s}" fill="${colour}"/>`;
    case 'shut': return `<path d="M${x - 7 * s} ${y} L${x + 7 * s} ${y}" stroke="${colour}" stroke-width="${w}" stroke-linecap="round"/>`;
    default: return `<ellipse cx="${x}" cy="${y}" rx="${7 * s}" ry="${9 * s}" fill="${colour}"/>`;
  }
}
const eyes = (expr, [l, r], y, s, colour) => {
  const [a, b] = expr === 'wink' ? ['neutral', 'shut'] : [expr, expr];
  return eye(a, l, y, s, colour) + eye(b, r, y, s, colour);
};

// ---------- Characters (viewBox 0 0 200 200) ----------
const concepts = [
  {
    id: 'A', name: 'Blip',
    line: 'A creature whose head is one heartbeat. The silhouette is the pulse line itself — flat, a small rise, the tall spike, the dip, a last bump — so the mark says “Pulse” before the name does, and the spike can beat in motion.',
    body: (fill) => `<path d="M40 106 L68 106 L77 97 L86 106 L92 112 L108 40 L125 122 L132 106 L142 106 L151 96 L160 106
      Q172 108 172 124 L172 142 A30 30 0 0 1 142 172 L58 172 A30 30 0 0 1 28 142 L28 124 Q28 107 40 106 Z"
      fill="${fill}" stroke="${fill}" stroke-width="16" stroke-linejoin="round"/>`,
    eyeX: [79, 121], eyeY: 144, s: 1.35,
  },
  {
    id: 'B', name: 'Peak',
    line: 'One beat standing on the line. A soft gumdrop spike with the flat trace running out either side, like a single blip on a monitor — or a price that just went up.',
    body: (fill, ink) => `<path d="M100 44 L150 150 L50 150 Z" fill="${fill}" stroke="${fill}" stroke-width="44" stroke-linejoin="round"/>
      <path d="M4 178 L30 178 M170 178 L196 178" stroke="${ink}" stroke-width="8" stroke-linecap="round"/>`,
    eyeX: [84, 116], eyeY: 126, s: 1.2,
  },
  {
    id: 'C', name: 'Monitor',
    line: 'A friendly screen whose smile is the pulse trace. The most literal of the three and the closest to an app icon already; the expression lives in the eyes and the line can flatten, jump or race.',
    body: (fill) => `<rect x="30" y="30" width="140" height="140" rx="48" fill="${fill}"/>`,
    extra: (colour) => `<path d="M60 124 L82 124 L91 108 L101 144 L111 114 L117 124 L140 124" fill="none" stroke="${colour}" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>`,
    eyeX: [76, 124], eyeY: 82, s: 1.2,
  },
];

function mark(c, { body, eye: eyeColour, ink = INK, expr = 'neutral', size = 200 }) {
  return `<svg viewBox="0 0 200 200" width="${size}" height="${size}" style="display:block;overflow:visible">
    ${c.body(body, ink)}${c.extra ? c.extra(eyeColour) : ''}${eyes(expr, c.eyeX, c.eyeY, c.s, eyeColour)}</svg>`;
}

function icon(c, dark, size = 176) {
  const bg = dark ? NIGHT : UV, body = dark ? UV_DARK : '#FFFFFF', e = dark ? NIGHT : UV;
  return `<div style="width:${size}px;height:${size}px;border-radius:${size * 0.225}px;background:${bg};display:grid;place-items:center;
    box-shadow:0 1px 0 rgba(255,255,255,.25) inset, 0 10px 30px rgba(23,19,43,.18)">${mark(c, { body, eye: e, ink: body, size: size * 0.72 })}</div>`;
}

function row(c, recommended) {
  const exprs = ['neutral', 'happy', 'wow', 'wink'];
  const labels = { neutral: 'Idle', happy: 'Order placed', wow: 'Big move', wink: 'All set' };
  return `<section class="row">
    <header>
      <div class="tag">${c.id}</div>
      <div><h2>${c.name}${recommended ? '<span class="pick">Recommended</span>' : ''}</h2><p>${c.line}</p></div>
    </header>
    <div class="cells">
      <div class="cell hero" style="background:${LAVENDER}">${mark(c, { body: UV, eye: '#FFFFFF', size: 220 })}</div>
      <div class="cell icons">${icon(c, false)}${icon(c, true)}<span>App icon, light and dark</span></div>
      <div class="cell lockup"><div style="display:flex;align-items:center;gap:14px">${mark(c, { body: UV, eye: '#FFFFFF', size: 64 })}
        <b>Pulse</b></div><div style="display:flex;align-items:center;gap:12px;margin-top:26px;background:${NIGHT};padding:14px 18px;border-radius:18px">
        ${mark(c, { body: UV_DARK, eye: NIGHT, ink: UV_DARK, size: 44 })}<b style="color:#F4F4F6;font-size:36px">Pulse</b></div></div>
      <div class="cell faces">${exprs.map(x => `<div><div class="face">${mark(c, { body: UV, eye: '#FFFFFF', expr: x, size: 84 })}</div><span>${labels[x]}</span></div>`).join('')}</div>
      <div class="cell sizes">${[56, 32, 20].map(s => mark(c, { body: INK, eye: '#FFFFFF', size: s })).join('')}<span>At 56, 32 and 20 pt</span></div>
    </div>
  </section>`;
}

const css = `
@font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
body { font-family: AlloText; background: #F4F3EF; color: ${INK}; padding: 56px; width: 1840px; }
h1 { font: 700 44px AlloDisplay; letter-spacing: -1.4px; } .sub { font-size: 17px; color: #5d5a6b; margin: 8px 0 40px; max-width: 980px; line-height: 1.45; }
.row { background: #fff; border: 1px solid #E2E0DA; border-radius: 32px; padding: 28px; margin-bottom: 28px; }
header { display: flex; gap: 18px; align-items: flex-start; margin-bottom: 22px; }
.tag { width: 40px; height: 40px; border-radius: 12px; background: ${INK}; color: #fff; display: grid; place-items: center; font: 700 20px AlloDisplay; flex: none; }
h2 { font: 700 28px AlloDisplay; letter-spacing: -.6px; display: flex; align-items: center; gap: 12px; }
.pick { font: 600 12px AlloText; letter-spacing: .8px; text-transform: uppercase; color: ${UV}; background: ${LAVENDER}; padding: 5px 10px; border-radius: 99px; }
header p { font-size: 15px; line-height: 1.45; color: #5d5a6b; margin-top: 4px; max-width: 1100px; }
.cells { display: flex; gap: 16px; align-items: stretch; }
.cell { border-radius: 24px; background: #F7F6F2; padding: 22px; position: relative; }
.cell > span, .faces span { position: absolute; left: 22px; bottom: 14px; font-size: 12px; font-weight: 500; color: #77748a; }
.hero { width: 300px; height: 300px; display: grid; place-items: center; }
.icons { display: flex; gap: 18px; align-items: center; padding-bottom: 40px; }
.lockup { width: 300px; display: flex; flex-direction: column; justify-content: center; }
.lockup b { font: 700 52px AlloDisplay; letter-spacing: -1.6px; }
.faces { display: grid; grid-template-columns: 1fr 1fr; gap: 10px 18px; padding-bottom: 22px; }
.faces > div { position: relative; padding-bottom: 20px; } .faces span { left: 0; bottom: 0; }
.face { width: 104px; height: 104px; border-radius: 22px; background: ${LAVENDER}; display: grid; place-items: center; }
.sizes { display: flex; flex-direction: column; justify-content: center; align-items: center; gap: 18px; width: 140px; padding-bottom: 40px; }
`;

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
  <h1>Pulse — logo concepts</h1>
  <p class="sub">Original characters in the spirit of the moodboard: one bold silhouette, two dot eyes, flat ultraviolet, readable from an app icon down to 20 pt. Each is built from the idea in the name — a heartbeat — and the eyes carry the expressions, so the same character can mark an order placed, a big move or an empty list.</p>
  ${concepts.map((c, i) => row(c, i === 1)).join('')}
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
  await page.screenshot({ path: path.join(out, 'logo-concepts.png'), fullPage: true });
  await browser.close();
  fs.rmSync(dir, { recursive: true, force: true });
  console.log('wrote', path.join(out, 'logo-concepts.png'));
})();
