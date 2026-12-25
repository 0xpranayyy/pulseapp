// Puff — Pulse's character, developed: construction, icons, lockups,
// expressions, the beat, small sizes and grounds. Writes docs/design/logo/puff.png.
//
//   SCALE=2 node puff.js      (OUT=dir to redirect)

const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const UV = '#5B3FE6', UV_DEEP = '#4129C8', UV_LIGHT = '#7A62FF', LILAC = '#C9BEFF', INK = '#1B1240',
  PEACH = '#FF9E8A', NIGHT = '#0B0B0D', CREAM = '#F4F3EF';
const PASTEL = ['#ECE8FF', '#FFE8DA', '#E1ECFF', '#FFF1C7', '#F1EDE6'];

// ---------- Geometry (viewBox 0 0 240 200) ----------
// Three lobes, small · tall · medium: the P, R and T of one heartbeat,
// rounded into a cloud. A gooey union fillets every valley, so the
// outline is one continuous curve rather than circles touching.
const LOBES = [[74, 116, 36], [122, 84, 54], [172, 110, 40]];
const BASE = { x: 38, y: 104, w: 174, h: 66, r: 33 };
const CX = 125;
const shapes = (fill) => LOBES.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}"/>`).join('')
  + `<rect x="${BASE.x}" y="${BASE.y}" width="${BASE.w}" height="${BASE.h}" rx="${BASE.r}" fill="${fill}"/>`;

let uid = 0;

// Body themes: white cloud on colour (the brand), lilac on night, flat
// ink for small sizes and single-colour use.
const THEMES = {
  white: { top: '#FFFFFF', bottom: '#E9E3FF', shade: '#C8BCFF', ink: INK, blush: PEACH, glint: '#FFFFFF' },
  lilac: { top: '#E4DCFF', bottom: '#AE9BFF', shade: '#8C74FF', ink: NIGHT, blush: '#FF8F7A', glint: '#FFFFFF' },
  violet: { top: UV_LIGHT, bottom: UV_DEEP, shade: '#2F1BA0', ink: '#FFFFFF', blush: '#FF9E8A', glint: UV },
  flat: { top: INK, bottom: INK, ink: '#FFFFFF', flat: true },
  flatWhite: { top: '#FFFFFF', bottom: '#FFFFFF', ink: UV, flat: true },
};

// ---------- Face ----------
const EYE_Y = 131, EYES = [CX - 21, CX + 21];

function eye(kind, x, y, t) {
  const k = t.ink, g = t.flat ? null : t.glint;
  const glint = (dx, dy, r) => g ? `<circle cx="${x + dx}" cy="${y + dy}" r="${r}" fill="${g}"/>` : '';
  switch (kind) {
    case 'happy': return `<path d="M${x - 8} ${y + 3} Q${x} ${y - 9} ${x + 8} ${y + 3}" fill="none" stroke="${k}" stroke-width="5" stroke-linecap="round"/>`;
    case 'wow': return `<circle cx="${x}" cy="${y}" r="10.5" fill="${k}"/>${glint(3, -4, 3.2)}`;
    case 'sleepy': return `<path d="M${x - 8} ${y} Q${x} ${y + 7} ${x + 8} ${y}" fill="none" stroke="${k}" stroke-width="4.5" stroke-linecap="round"/>`;
    case 'think': return `<ellipse cx="${x + 3}" cy="${y - 3}" rx="8" ry="10" fill="${k}"/>${glint(5.5, -7, 2.6)}`;
    case 'oopsL': return `<path d="M${x - 7} ${y - 7} L${x + 5} ${y} L${x - 7} ${y + 7}" fill="none" stroke="${k}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>`;
    case 'oopsR': return `<path d="M${x + 7} ${y - 7} L${x - 5} ${y} L${x + 7} ${y + 7}" fill="none" stroke="${k}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>`;
    case 'star': return `<path d="M${x} ${y - 12} C${x + 2} ${y - 3} ${x + 3} ${y - 2} ${x + 12} ${y} C${x + 3} ${y + 2} ${x + 2} ${y + 3} ${x} ${y + 12} C${x - 2} ${y + 3} ${x - 3} ${y + 2} ${x - 12} ${y} C${x - 3} ${y - 2} ${x - 2} ${y - 3} ${x} ${y - 12} Z" fill="${k}"/>`;
    default: return `<ellipse cx="${x}" cy="${y}" rx="8.5" ry="11" fill="${k}"/>${glint(2.8, -4.2, 2.8)}`;
  }
}

const MOUTH_Y = 148;
function mouth(kind, t) {
  const k = t.ink, y = MOUTH_Y;
  switch (kind) {
    case 'happy': case 'star': return `<path d="M${CX - 8} ${y - 3} Q${CX} ${y + 10} ${CX + 8} ${y - 3} Z" fill="${k}" stroke="${k}" stroke-width="2" stroke-linejoin="round"/>`;
    case 'wow': return `<ellipse cx="${CX}" cy="${y + 1}" rx="4.6" ry="5.6" fill="${k}"/>`;
    case 'sleepy': return `<path d="M${CX - 4} ${y} L${CX + 4} ${y}" stroke="${k}" stroke-width="3.5" stroke-linecap="round"/>`;
    case 'think': return `<path d="M${CX - 4} ${y + 1} L${CX + 5} ${y - 1}" stroke="${k}" stroke-width="3.5" stroke-linecap="round"/>`;
    case 'oops': return `<path d="M${CX - 9} ${y + 1} Q${CX - 4.5} ${y - 4} ${CX} ${y + 1} Q${CX + 4.5} ${y + 6} ${CX + 9} ${y + 1}" fill="none" stroke="${k}" stroke-width="3.5" stroke-linecap="round"/>`;
    case 'none': return '';
    default: return `<path d="M${CX - 6} ${y - 1} Q${CX} ${y + 5} ${CX + 6} ${y - 1}" fill="none" stroke="${k}" stroke-width="3.5" stroke-linecap="round"/>`;
  }
}

function face(expr, t, small) {
  const [l, r] = {
    idle: ['idle', 'idle'], happy: ['happy', 'happy'], wow: ['wow', 'wow'], sleepy: ['sleepy', 'sleepy'],
    think: ['think', 'think'], oops: ['oopsL', 'oopsR'], wink: ['idle', 'happy'], star: ['star', 'star'],
  }[expr];
  const blush = !t.flat && !small ? `<ellipse cx="${CX - 38}" cy="146" rx="11" ry="6.5" fill="${t.blush}" opacity=".45"/>
    <ellipse cx="${CX + 38}" cy="146" rx="11" ry="6.5" fill="${t.blush}" opacity=".45"/>` : '';
  const zz = expr === 'sleepy' && !small ? `<text x="${CX + 46}" y="70" font-family="AlloDisplay" font-weight="700" font-size="22" fill="${LILAC}">z</text>
    <text x="${CX + 62}" y="52" font-family="AlloDisplay" font-weight="700" font-size="15" fill="${LILAC}">z</text>` : '';
  return blush + eye(l, EYES[0], EYE_Y, t) + eye(r, EYES[1], EYE_Y, t) + (small ? '' : mouth(expr === 'wink' ? 'idle' : expr === 'idle' ? 'idle' : expr, t)) + zz;
}

// ---------- Puff ----------
function puff({ theme = 'white', expr = 'idle', size = 240, shadow = true, small = false, transform = '' } = {}) {
  const t = THEMES[theme], n = ++uid;
  const h = size * 200 / 240;
  const body = t.flat
    ? `<rect width="240" height="200" fill="${t.top}"/>`
    : `<rect width="240" height="200" fill="url(#g${n})"/>
       <ellipse cx="${CX}" cy="178" rx="96" ry="30" fill="${t.shade}" opacity=".55" filter="url(#s${n})"/>
       <ellipse cx="100" cy="62" rx="30" ry="18" fill="#FFFFFF" opacity="${theme === 'violet' ? .28 : .9}" filter="url(#s${n})"/>
       <path d="M86 52 Q98 40 114 38" fill="none" stroke="#FFFFFF" stroke-width="4" stroke-linecap="round" opacity="${theme === 'violet' ? .5 : .95}"/>`;
  return `<svg viewBox="0 0 240 200" width="${size}" height="${h}" style="display:block;overflow:visible">
    <defs>
      <filter id="goo${n}" x="-10%" y="-10%" width="120%" height="120%" color-interpolation-filters="sRGB">
        <feGaussianBlur stdDeviation="7"/><feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 24 -11"/></filter>
      <filter id="s${n}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="9"/></filter>
      <filter id="sh${n}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="5"/></filter>
      <mask id="m${n}" maskUnits="userSpaceOnUse" x="0" y="0" width="240" height="200"><g filter="url(#goo${n})">${shapes('#fff')}</g></mask>
      <linearGradient id="g${n}" x1="0" y1="0" x2="0" y2="1"><stop offset="0.15" stop-color="${t.top}"/><stop offset="1" stop-color="${t.bottom}"/></linearGradient>
    </defs>
    ${shadow ? `<ellipse cx="${CX}" cy="184" rx="74" ry="7" fill="${INK}" opacity=".16" filter="url(#sh${n})"/>` : ''}
    <g transform="${transform}"><g mask="url(#m${n})">${body}</g>${face(expr, t, small)}</g>
  </svg>`;
}

// ---------- Panels ----------
function construction() {
  const n = ++uid;
  return `<svg viewBox="0 0 240 200" width="480" height="400" style="display:block;overflow:visible">
    <defs><filter id="goo${n}" x="-10%" y="-10%" width="120%" height="120%"><feGaussianBlur stdDeviation="7"/>
      <feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 24 -11"/></filter>
      <mask id="m${n}" maskUnits="userSpaceOnUse" x="0" y="0" width="240" height="200"><g filter="url(#goo${n})">${shapes('#fff')}</g></mask></defs>
    <g mask="url(#m${n})"><rect width="240" height="200" fill="${LILAC}" opacity=".35"/></g>
    ${LOBES.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}" fill="none" stroke="${UV}" stroke-width=".8" stroke-dasharray="3 3"/>
      <circle cx="${x}" cy="${y}" r="1.6" fill="${UV}"/>`).join('')}
    <rect x="${BASE.x}" y="${BASE.y}" width="${BASE.w}" height="${BASE.h}" rx="${BASE.r}" fill="none" stroke="${UV}" stroke-width=".8" stroke-dasharray="3 3"/>
    <path d="M4 150 L40 150 Q74 52 100 150 L106 160 L122 22 L138 166 L146 150 Q172 40 202 150 L236 150" fill="none" stroke="${PEACH}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round"/>
    ${[['P', 74, 72], ['R', 122, 20], ['T', 172, 62]].map(([l, x, y]) => `<text x="${x}" y="${y - 6}" text-anchor="middle" font-family="AlloText" font-weight="600" font-size="9" fill="${PEACH}">${l}</text>`).join('')}
    <path d="M${CX} 104 L${CX} 176" stroke="${UV}" stroke-width=".6" opacity=".5"/>
    ${face('idle', THEMES.white, true).replace(/fill="#1B1240"/g, `fill="${UV}"`)}
    <text x="${BASE.x}" y="192" font-family="AlloText" font-size="7.5" fill="${UV}">r 36 · 54 · 40   base 174 × 66, r 33   fillet r 7</text>
  </svg>`;
}

function appIcon(kind, size = 168) {
  const bg = {
    light: `linear-gradient(180deg, #7257FF 0%, ${UV} 55%, ${UV_DEEP} 100%)`,
    dark: `linear-gradient(180deg, #1D1545 0%, ${NIGHT} 100%)`,
    tinted: 'linear-gradient(180deg, #3a3a3e, #1c1c1f)',
  }[kind];
  const theme = { light: 'white', dark: 'lilac', tinted: 'flatWhite' }[kind];
  const glow = kind === 'light' ? `<div style="position:absolute;left:12%;right:12%;bottom:14%;height:22%;border-radius:50%;background:rgba(255,255,255,.18);filter:blur(14px)"></div>` : '';
  let inner = puff({ theme, size: size * 0.76, shadow: false });
  if (kind === 'tinted') inner = inner.replace(/fill="#5B3FE6"/g, 'fill="#2a2a2e"');
  return `<div class="appicon" style="width:${size}px;height:${size}px;border-radius:${size * 0.2237}px;background:${bg}">
    ${glow}<div style="position:relative;margin-top:${size * 0.06}px">${inner}</div></div>`;
}

const EXPRESSIONS = [
  ['idle', 'Idle', 'Browsing'], ['happy', 'Happy', 'Order filled'], ['wow', 'Wow', 'Big move'], ['star', 'Starry', 'A win paid out'],
  ['think', 'Thinking', 'Loading, signing'], ['wink', 'Wink', 'All set'], ['sleepy', 'Sleepy', 'Market closed, nothing here yet'], ['oops', 'Oops', 'Something went wrong'],
];

const BEAT = [
  ['Rest', ''], ['Lub', 'scale(1.045 0.95)'], ['Dub', 'scale(0.965 1.06)'], ['Settle', 'scale(1.015 0.985)'], ['Rest', ''],
];
const origin = (tr) => tr ? `translate(${CX} 170) ${tr} translate(${-CX} -170)` : '';

const css = `
@font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
body { font-family: AlloText; background: ${CREAM}; color: #17132B; padding: 64px; width: 1840px; }
.top { display: flex; justify-content: space-between; align-items: flex-end; margin-bottom: 36px; }
h1 { font: 700 64px AlloDisplay; letter-spacing: -2.4px; line-height: 1; }
.thesis { font-size: 18px; line-height: 1.5; color: #4e4a5e; max-width: 900px; margin-top: 14px; }
.thesis b { color: #17132B; font-weight: 600; }
.grid { display: grid; gap: 20px; }
.card { background: #fff; border: 1px solid #E2E0DA; border-radius: 32px; padding: 28px; position: relative; overflow: hidden; }
.label { font: 600 12px AlloText; letter-spacing: 1.1px; text-transform: uppercase; color: #8a86a0; margin-bottom: 18px; }
.note { font-size: 14px; line-height: 1.45; color: #5d5a6b; }
.appicon { position: relative; overflow: hidden; display: grid; place-items: center;
  box-shadow: inset 0 1px 0 rgba(255,255,255,.28), inset 0 0 0 .5px rgba(255,255,255,.12), 0 14px 36px rgba(27,18,64,.22); }
.cap { font-size: 13px; font-weight: 500; color: #6d6a80; margin-top: 12px; text-align: center; }
.word { font: 700 64px AlloDisplay; letter-spacing: -2.2px; }
.expr { display: grid; grid-template-columns: repeat(8, 1fr); gap: 14px; }
.expr > div { background: ${PASTEL[0]}; border-radius: 24px; padding: 18px 10px 14px; display: flex; flex-direction: column; align-items: center; }
.expr b { font: 700 17px AlloDisplay; letter-spacing: -.3px; margin-top: 8px; } .expr span { font-size: 12px; color: #6d6a80; text-align: center; margin-top: 2px; }
`;

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
  <div class="top"><div>
    <div class="label" style="margin:0 0 10px">Pulse · character and mark</div>
    <h1>Meet Puff.</h1>
    <p class="thesis">Every price on Polymarket is a crowd thinking out loud — <b>a cloud of opinion</b>. Puff is that cloud, and its three lobes are
      <b>small, tall, medium: the rhythm of one heartbeat</b>, rounded off. It breathes on that beat, it reacts when you trade, and it keeps
      every rule of the brand: white on ultraviolet, no green or red, readable from the App Store down to a 16-point glyph.</p>
  </div></div>

  <div class="grid" style="grid-template-columns: 1.15fr 1fr 0.9fr">
    <div class="card" style="background:${PASTEL[0]};display:grid;place-items:center;min-height:520px;border:none">
      <div class="label" style="position:absolute;top:28px;left:28px">The character</div>
      ${puff({ size: 440 })}
    </div>
    <div class="card" style="display:flex;flex-direction:column">
      <div class="label">Construction</div>
      <div style="flex:1;display:grid;place-items:center">${construction()}</div>
      <p class="note">Three circles on a rounded base, unioned with a 7-point fillet so every valley is one smooth curve. The lobes sit where a heartbeat’s P, R and T waves do. Eyes and mouth hang on the centre line of the base, low in the face — the low, wide-set placement that reads as young and friendly.</p>
    </div>
    <div class="card" style="display:flex;flex-direction:column">
      <div class="label">App icon</div>
      <div style="display:flex;flex-direction:column;align-items:center;gap:6px;flex:1;justify-content:center">
        ${appIcon('light', 210)}<div class="cap">Default</div>
        <div style="display:flex;gap:22px;margin-top:14px">
          <div>${appIcon('dark', 120)}<div class="cap">Dark</div></div>
          <div>${appIcon('tinted', 120)}<div class="cap">Tinted</div></div>
        </div>
      </div>
    </div>
  </div>

  <div class="card" style="margin-top:20px">
    <div class="label">Expressions — one for each moment the app needs one</div>
    <div class="expr">${EXPRESSIONS.map(([e, name, when]) => `<div>${puff({ expr: e, size: 168 })}<b>${name}</b><span>${when}</span></div>`).join('')}</div>
  </div>

  <div class="grid" style="grid-template-columns: 1.25fr 1fr; margin-top:20px">
    <div class="card">
      <div class="label">The beat — lub, dub, settle, every few seconds</div>
      <div style="display:flex;justify-content:space-between;align-items:flex-end;padding:8px 6px 0">
        ${BEAT.map(([l, tr]) => `<div style="display:flex;flex-direction:column;align-items:center">${puff({ size: 150, transform: origin(tr) })}<div class="cap">${l}</div></div>`).join('')}
      </div>
      <p class="note" style="margin-top:14px">Squash on the first beat, stretch on the second, anchored at the base so Puff stays sitting down. It plays with the heartbeat haptic on launch, and holds still under Reduce Motion.</p>
    </div>
    <div class="card">
      <div class="label">Lockups</div>
      <div style="display:flex;align-items:center;gap:14px">${puff({ size: 104, shadow: false, small: false })}<span class="word">Pulse</span></div>
      <div style="display:flex;gap:16px;margin-top:20px">
        <div style="flex:1;background:${UV};border-radius:24px;padding:18px 22px;display:flex;align-items:center;gap:10px">
          ${puff({ size: 72, shadow: false })}<span class="word" style="color:#fff;font-size:44px">Pulse</span></div>
        <div style="flex:1;background:${NIGHT};border-radius:24px;padding:18px 22px;display:flex;align-items:center;gap:10px">
          ${puff({ theme: 'lilac', size: 72, shadow: false })}<span class="word" style="color:#F4F4F6;font-size:44px">Pulse</span></div>
      </div>
    </div>
  </div>

  <div class="grid" style="grid-template-columns: 1fr 1.25fr; margin-top:20px">
    <div class="card">
      <div class="label">Small sizes — simplified below 40 pt</div>
      <div style="display:flex;align-items:flex-end;gap:30px;padding:10px 4px 4px">
        ${[[96, false], [64, false], [40, true], [28, true], [20, true], [16, true]].map(([s, small]) =>
          `<div style="display:flex;flex-direction:column;align-items:center;gap:10px">${small ? puff({ theme: 'flat', size: s, shadow: false, small: true }) : puff({ size: s, shadow: false })}
            <span class="cap" style="margin:0">${s}</span></div>`).join('')}
      </div>
      <p class="note" style="margin-top:16px">Below 40 points the shading, blush and mouth drop away and the eyes grow relative to the body, so it never turns to mush.</p>
    </div>
    <div class="card">
      <div class="label">On every ground</div>
      <div style="display:flex;gap:12px">
        ${[...PASTEL.map(c => [c, 'white']), [UV, 'white'], [NIGHT, 'lilac']].map(([c, th]) =>
          `<div style="flex:1;background:${c};border-radius:20px;height:150px;display:grid;place-items:center">${puff({ theme: th, size: 100, shadow: th !== 'lilac' && c !== UV })}</div>`).join('')}
      </div>
      <p class="note" style="margin-top:16px">The five onboarding pastels, the brand’s ultraviolet and night. Puff stays white on colour; on night it turns lilac so it doesn’t glare.</p>
    </div>
  </div>
</body></html>`;

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pulse-puff-'));
  fs.cpSync(path.join(__dirname, 'fonts'), path.join(dir, 'fonts'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'index.html'), html);
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1840, height: 900 }, deviceScaleFactor: Number(process.env.SCALE || 1) });
  await page.goto('file://' + path.join(dir, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  const out = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
  await page.screenshot({ path: path.join(out, 'puff.png'), fullPage: true });
  await browser.close();
  fs.rmSync(dir, { recursive: true, force: true });
  console.log('wrote', path.join(out, 'puff.png'));
})();
