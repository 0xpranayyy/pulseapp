// Pulse brand marks, round two: solid, ownable silhouettes.
//
// The first round leaned on two pill eyes, which every bot mascot already
// has. Here the idea is in the silhouette, so each mark still reads as
// Pulse in one flat colour, as a stamp, and at 29 px. Faces are secondary.
//
//   node brand-marks.js            -> docs/design/logo/brand-marks.png
//   OUT=/tmp/x SCALE=1 node brand-marks.js
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const OUT = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
const SCALE = Number(process.env.SCALE || 2);

const INK = '#111113';
const LILAC = '#B9A9FF';
const CREAM = '#FFFDF7';

// Each mark draws on a 100-unit canvas: (body colour, face/cut colour).
const marks = [
  {
    name: 'Crest',
    note: 'Pip, the mascot. A heavy round body whose head is one heartbeat: baseline, spike, dip. The crest is the logo; the face makes it a character.',
    draw: (c, k) => `
      <path d="M14 63 C14 45 25 31 38 31 L43 31 L47 39 L52.5 12 L58.5 46 L63 31
               C77 31 86 45 86 63 C86 81 70 91 50 91 C30 91 14 81 14 63 Z"
            fill="${c}" stroke="${c}" stroke-width="5" stroke-linejoin="round"/>
      <circle cx="38.5" cy="62" r="5.6" fill="${k}"/>
      <circle cx="61.5" cy="62" r="5.6" fill="${k}"/>
      <path d="M45.5 72.5 Q50 76.5 54.5 72.5" fill="none" stroke="${k}" stroke-width="3.2" stroke-linecap="round"/>`,
  },
  {
    name: 'Peak',
    note: 'The single spike of a pulse as a creature: a soft mountain that only goes up. Reads as an arrow, a chart and a face at once.',
    draw: (c, k) => `
      <path d="M50 14 L84 82 Q50 90 16 82 Z" fill="${c}" stroke="${c}" stroke-width="16" stroke-linejoin="round"/>
      <circle cx="42" cy="62" r="4.8" fill="${k}"/>
      <circle cx="58" cy="62" r="4.8" fill="${k}"/>`,
  },
  {
    name: 'Lookout',
    note: 'A bold lowercase p whose bowl is a single eye, watching the market. A monogram first; the eye moves in the app.',
    draw: (c, k) => `
      <rect x="17" y="24" width="20" height="70" rx="10" fill="${c}"/>
      <circle cx="56" cy="47" r="31" fill="${c}"/>
      <circle cx="56" cy="47" r="14.5" fill="${k}"/>
      <circle cx="61.5" cy="42.5" r="7.2" fill="${c}"/>`,
  },
  {
    name: 'Split',
    note: 'One coin, two sides, divided by a heartbeat. Every market is Yes against No; the line between them is the pulse.',
    draw: (c, k, accent) => `
      <defs>
        <clipPath id="sc${c.slice(1)}${k.slice(1)}"><circle cx="50" cy="50" r="41"/></clipPath>
      </defs>
      <g clip-path="url(#sc${c.slice(1)}${k.slice(1)})">
        <rect width="100" height="100" fill="${c}"/>
        <path d="M0 0 H100 V57 H68 L60 30 L51 72 L42 44 L36 57 H0 Z" fill="${accent || c}" ${accent ? '' : 'opacity=".55"'}/>
        <path d="M0 57 H36 L42 44 L51 72 L60 30 L68 57 H100" fill="none" stroke="${k}" stroke-width="4.5"
              stroke-linejoin="round" stroke-linecap="round"/>
      </g>`,
  },
];

// A mark on a square tile: ground colour, mark colour, cut colour, scale.
const tile = (m, px, ground, c, k, accent, s = 0.8, dy = 0, radius = true) => `
  <svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 100 100"
       style="display:block;border-radius:${radius ? 22.37 : 0}%;${radius ? 'box-shadow:0 1px 0 rgba(0,0,0,.04),0 10px 28px rgba(20,16,40,.13);' : ''}">
    <rect width="100" height="100" fill="${ground}"/>
    <g transform="translate(50 ${50 + dy}) scale(${s}) translate(-50 -50)">${m.draw(c, k, accent)}</g>
  </svg>`;

const lockup = (m, c, k, accent, word) => `
  <div class="lockup">
    <svg width="74" height="74" viewBox="0 0 100 100">${m.draw(c, k, accent)}</svg>
    <span style="color:${word}">Pulse</span>
  </div>`;

const row = (m, i) => `
  <section>
    <div class="icon">${tile(m, 248, INK, LILAC, INK, CREAM, 0.8)}</div>
    <div class="panel" style="background:#FFFFFF">${lockup(m, INK, '#FFFFFF', LILAC, INK)}</div>
    <div class="panel" style="background:${LILAC}">${lockup(m, INK, LILAC, CREAM, INK)}</div>
    <div class="small">
      ${tile(m, 60, INK, LILAC, INK, CREAM, 0.8)}${tile(m, 40, INK, LILAC, INK, CREAM, 0.8)}${tile(m, 29, INK, LILAC, INK, CREAM, 0.82)}
      ${tile(m, 60, '#FFFFFF', INK, '#FFFFFF', LILAC, 0.8)}${tile(m, 29, '#FFFFFF', INK, '#FFFFFF', LILAC, 0.82)}
    </div>
    <div class="text"><div class="label"><span class="n">${String(i + 1).padStart(2, '0')}</span>${m.name}</div>
      <div class="note">${m.note}</div></div>
  </section>`;

const html = `<!doctype html><html><head><style>
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-SemiBold.woff2); font-weight: 600; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
  * { box-sizing: border-box; margin: 0; }
  body { background: #F4F3F0; color: ${INK}; font-family: AlloText, sans-serif; -webkit-font-smoothing: antialiased; }
  .page { width: 1600px; padding: 64px; }
  h1 { font-family: AlloDisplay; font-weight: 600; font-size: 44px; letter-spacing: -.02em; margin-bottom: 10px; }
  .lede { font-size: 17px; color: #5B5B63; line-height: 1.45; max-width: 860px; margin-bottom: 40px; }
  section { display: grid; grid-template-columns: 248px 330px 330px 1fr; grid-template-rows: auto auto; gap: 18px 28px;
            padding: 32px 0; border-top: 1px dashed #CFCDC8; align-items: center; }
  .icon { grid-row: span 2; }
  .panel { height: 248px; border-radius: 28px; display: flex; align-items: center; justify-content: center; grid-row: span 2; }
  .lockup { display: flex; align-items: center; gap: 16px; }
  .lockup span { font-family: AlloDisplay; font-weight: 700; font-size: 58px; letter-spacing: -.035em; }
  .small { display: flex; align-items: flex-end; gap: 14px; }
  .label { font-family: AlloDisplay; font-weight: 600; font-size: 26px; margin-bottom: 8px; }
  .n { font-family: AlloText; font-weight: 500; font-size: 15px; color: #A1A1AA; margin-right: 10px; }
  .note { font-size: 15px; line-height: 1.5; color: #5B5B63; max-width: 470px; }
</style></head><body><div class="page">
  <h1>Pulse marks, round two</h1>
  <p class="lede">Solid shapes where the idea is the silhouette, not the eyes. Each is shown as the app icon,
  as a logo with the wordmark on white and on lilac, and at home-screen sizes.</p>
  ${marks.map(row).join('')}
</div></body></html>`;

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: SCALE });
  const tmp = path.join(__dirname, '.brand-marks.html');
  fs.writeFileSync(tmp, html);
  await p.goto('file://' + tmp, { waitUntil: 'networkidle' });
  fs.unlinkSync(tmp);
  await p.evaluate(() => document.fonts.ready);
  await (await p.$('.page')).screenshot({ path: path.join(OUT, 'brand-marks.png') });
  await b.close();
  console.log('wrote', path.join(OUT, 'brand-marks.png'));
})();
