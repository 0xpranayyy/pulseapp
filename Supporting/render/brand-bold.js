// Pulse marks, round three: two bold ideas that come out of the app itself.
//
//   Beat P    — one heavy heartbeat line: flat, dip, spike, and the spike
//               loops into a P. The name and the monogram in one stroke.
//   Live odds — a solid circle split at a market's odds, the same split as
//               the app's Yes/No bar. The logo is a price, so it can move.
//
//   node brand-bold.js            -> docs/design/logo/brand-bold.png
//   OUT=/tmp/x SCALE=1 node brand-bold.js
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const OUT = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
const SCALE = Number(process.env.SCALE || 2);

const INK = '#111113';
const WHITE = '#FFFFFF';
const LILAC = '#B9A9FF';
const YES = '#1FA463';
const NO = '#E5484D';

// ---- Beat P: a single stroke on a 100-unit canvas.
const BEAT = 'M9 64 H25 L32 77 L42 21 H59 C76 21 86 31 86 43 C86 55 76 65 59 65 H48';
const beat = (c, w = 12) =>
  `<path d="${BEAT}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;

// ---- Live odds: a circle split at p (0–1), with a gap in the ground colour.
const odds = (p, a, b, ground, gap = 3.2) => {
  const x = 12 + 76 * p;
  const id = `o${Math.round(p * 100)}${a.slice(1)}${b.slice(1)}${ground.slice(1)}`;
  return `
    <defs><clipPath id="${id}"><circle cx="50" cy="50" r="38"/></clipPath></defs>
    <g clip-path="url(#${id})">
      <rect x="0" y="0" width="${x}" height="100" fill="${a}"/>
      <rect x="${x}" y="0" width="${100 - x}" height="100" fill="${b}"/>
      <rect x="${x - gap / 2}" y="0" width="${gap}" height="100" fill="${ground}"/>
    </g>`;
};

const tile = (px, ground, art, radius = true) => `
  <svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 100 100"
       style="display:block;border-radius:${radius ? 22.37 : 0}%;${radius ? 'box-shadow:0 1px 0 rgba(0,0,0,.05),0 12px 30px rgba(20,16,40,.16);' : ''}">
    <rect width="100" height="100" fill="${ground}"/>${art}
  </svg>`;

// Mark scaled inside an icon tile.
const inTile = (art, s = 0.78) => `<g transform="translate(50 50) scale(${s}) translate(-50 -50)">${art}</g>`;

const lockup = (art, word) => `
  <div class="lockup"><svg width="84" height="84" viewBox="0 0 100 100">${art}</svg><span style="color:${word}">Pulse</span></div>`;

// A home screen row: neighbours are neutral placeholders so the icon is judged in context.
const homeRow = (icon, wallpaper) => `
  <div class="home" style="background:${wallpaper}">
    ${['#D8D6DE', '#ECEAF0', icon, '#C9C6D2'].map((x, i) => `
      <div class="app">${x.trim().startsWith('<') ? x : `<div class="ph" style="background:${x}"></div>`}
        <div class="nm">${i === 2 ? 'Pulse' : ''}</div></div>`).join('')}
  </div>`;

const concepts = [
  {
    name: 'Beat P',
    note: 'One heavy line does three jobs: the heartbeat in the name, the letter P, and the shape of a price spiking. No face, no gimmick, and it draws itself on launch in one stroke.',
    big: tile(300, INK, inTile(beat(WHITE))),
    alt: tile(300, WHITE, inTile(beat(INK))),
    alt2: tile(300, LILAC, inTile(beat(INK))),
    home: homeRow(tile(64, INK, inTile(beat(WHITE))), 'linear-gradient(160deg,#EDE9F7,#D9D3EA)'),
    lock: [lockup(beat(INK, 13), INK), lockup(beat(WHITE, 13), WHITE)],
    small: [tile(60, INK, inTile(beat(WHITE))), tile(40, INK, inTile(beat(WHITE, 13))), tile(29, INK, inTile(beat(WHITE, 14))),
            tile(60, WHITE, inTile(beat(INK))), tile(29, WHITE, inTile(beat(INK, 14)))],
    extra: '',
  },
  {
    name: 'Live odds',
    note: 'The app\u2019s Yes/No split, made solid. The brand mark sits at 62/38; anywhere a market is shown, the same circle splits at that market\u2019s real odds in green and red.',
    big: tile(300, INK, inTile(odds(0.62, WHITE, LILAC, INK), 0.82)),
    alt: tile(300, WHITE, inTile(odds(0.62, INK, LILAC, WHITE), 0.82)),
    alt2: tile(300, LILAC, inTile(odds(0.62, INK, WHITE, LILAC), 0.82)),
    home: homeRow(tile(64, INK, inTile(odds(0.62, WHITE, LILAC, INK), 0.82)), 'linear-gradient(160deg,#EDE9F7,#D9D3EA)'),
    lock: [lockup(odds(0.62, INK, LILAC, WHITE), INK), lockup(odds(0.62, WHITE, LILAC, INK), WHITE)],
    small: [tile(60, INK, inTile(odds(0.62, WHITE, LILAC, INK), 0.82)), tile(40, INK, inTile(odds(0.62, WHITE, LILAC, INK, 4), 0.82)),
            tile(29, INK, inTile(odds(0.62, WHITE, LILAC, INK, 5), 0.84)),
            tile(60, WHITE, inTile(odds(0.62, INK, LILAC, WHITE), 0.82)), tile(29, WHITE, inTile(odds(0.62, INK, LILAC, WHITE, 5), 0.84))],
    extra: `<div class="live">${[0.23, 0.5, 0.71, 0.88].map(p => `
      <div class="lv"><svg width="64" height="64" viewBox="0 0 100 100">${odds(p, YES, NO, WHITE, 4)}</svg>
      <span>${Math.round(p * 100)}% Yes</span></div>`).join('')}<div class="cap2">In the app: the same mark at each market\u2019s real odds</div></div>`,
  },
];

const section = (c, i) => `
  <section>
    <div class="head"><span class="n">${String(i + 1).padStart(2, '0')}</span><h2>${c.name}</h2><p>${c.note}</p></div>
    <div class="grid">
      <div>${c.big}<div class="cap">App icon</div></div>
      <div>${c.alt}<div class="cap">Light</div></div>
      <div>${c.alt2}<div class="cap">Lilac</div></div>
      <div class="col">
        ${c.home}
        <div class="small">${c.small.join('')}</div>
      </div>
    </div>
    <div class="locks">
      <div class="panel" style="background:${WHITE}">${c.lock[0]}</div>
      <div class="panel" style="background:${INK}">${c.lock[1]}</div>
      ${c.extra}
    </div>
  </section>`;

const html = `<!doctype html><html><head><style>
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-SemiBold.woff2); font-weight: 600; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
  * { box-sizing: border-box; margin: 0; }
  body { background: #F4F3F0; color: ${INK}; font-family: AlloText, sans-serif; -webkit-font-smoothing: antialiased; }
  .page { width: 1600px; padding: 64px; }
  h1 { font-family: AlloDisplay; font-weight: 600; font-size: 48px; letter-spacing: -.025em; }
  .lede { font-size: 17px; color: #5B5B63; line-height: 1.5; max-width: 900px; margin: 10px 0 24px; }
  section { border-top: 1px dashed #CFCDC8; padding: 40px 0 44px; }
  .head { display: grid; grid-template-columns: 44px 220px 1fr; align-items: baseline; margin-bottom: 26px; }
  .n { font-weight: 500; color: #A1A1AA; font-size: 16px; }
  h2 { font-family: AlloDisplay; font-weight: 600; font-size: 34px; letter-spacing: -.02em; }
  .head p { font-size: 16px; line-height: 1.5; color: #5B5B63; max-width: 820px; }
  .grid { display: grid; grid-template-columns: 300px 300px 300px 1fr; gap: 32px; align-items: start; }
  .cap { font-size: 13px; color: #8A8A93; margin-top: 12px; }
  .col { display: flex; flex-direction: column; gap: 24px; }
  .home { border-radius: 28px; padding: 26px 22px 18px; display: grid; grid-template-columns: repeat(4, 64px); justify-content: space-between; }
  .app { display: flex; flex-direction: column; align-items: center; gap: 6px; }
  .ph { width: 64px; height: 64px; border-radius: 22.37%; }
  .nm { font-size: 11px; height: 14px; color: #2B2933; font-weight: 500; }
  .small { display: flex; align-items: flex-end; gap: 14px; }
  .locks { display: grid; grid-template-columns: 420px 420px 1fr; gap: 32px; margin-top: 32px; }
  .panel { height: 190px; border-radius: 28px; display: flex; align-items: center; justify-content: center; }
  .lockup { display: flex; align-items: center; gap: 14px; }
  .lockup span { font-family: AlloDisplay; font-weight: 700; font-size: 62px; letter-spacing: -.04em; }
  .live { background: ${WHITE}; border-radius: 28px; padding: 26px 28px; display: flex; flex-wrap: wrap; gap: 18px 26px; align-items: center; }
  .lv { display: flex; align-items: center; gap: 10px; font-weight: 500; font-size: 15px; }
  .cap2 { width: 100%; font-size: 13px; color: #8A8A93; }
</style></head><body><div class="page">
  <h1>Pulse marks, round three</h1>
  <p class="lede">No mascots. Two bold marks taken straight from the product: the heartbeat in the name, and the
  Yes/No split every market is built on. Each shown as the app icon, on a home screen, as a logo and small.</p>
  ${concepts.map(section).join('')}
</div></body></html>`;

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: SCALE });
  const tmp = path.join(__dirname, '.brand-bold.html');
  fs.writeFileSync(tmp, html);
  await p.goto('file://' + tmp, { waitUntil: 'networkidle' });
  fs.unlinkSync(tmp);
  await p.evaluate(() => document.fonts.ready);
  await (await p.$('.page')).screenshot({ path: path.join(OUT, 'brand-bold.png') });
  await b.close();
  console.log('wrote', path.join(OUT, 'brand-bold.png'));
})();
