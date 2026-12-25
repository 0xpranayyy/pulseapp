// Brand icon directions for Pulse, built on the pebble (pebble.js).
//
// Inspired by qualities, not marks: a character drawn from one simple
// shape, pill eyes and no mouth, an oversized crop that bleeds off the
// tile, and soft light that makes it feel like an object. Every direction
// keeps Pulse's own pebble silhouette and its own colours.
//
//   node brand-icons.js            -> docs/design/logo/brand-icons.png
//   OUT=/tmp/x SCALE=1 node brand-icons.js
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');
const { BODY } = require('./pebble');

const ROOT = path.resolve(__dirname, '../..');
const OUT = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
const SCALE = Number(process.env.SCALE || 2);
const font = f => `url(fonts/${f})`;

// Pill eyes on the 24-unit pebble grid. `look` shifts them, `h` stretches.
const eyes = ({ look = [0, 0], h = 3.4, w = 1.55, gap = 4.6, y = 10.4, fill, blink = false } = {}) => {
  const cx = 12 + look[0], cy = y + look[1];
  const pill = (x, hh) => `<rect x="${x - w / 2}" y="${cy - hh / 2}" width="${w}" height="${hh}" rx="${w / 2}" fill="${fill}"/>`;
  const shut = (x) => `<rect x="${x - 1.5}" y="${cy + 0.4}" width="3" height="${w * 0.9}" rx="${w * 0.45}" fill="${fill}"/>`;
  return pill(cx - gap / 2, h) + (blink ? shut(cx + gap / 2) : pill(cx + gap / 2, h));
};

// A pebble placed in a 100-unit tile: centre (x, y), width in tile units, rotation.
const place = (x, y, size, rot = 0) =>
  `translate(${x} ${y}) rotate(${rot}) scale(${size / 17.8}) translate(-12 -12.1)`;

const defs = `
  <radialGradient id="clayLight" cx="34%" cy="26%" r="78%">
    <stop offset="0" stop-color="#FFFFFF"/>
    <stop offset=".55" stop-color="#EDEBF3"/>
    <stop offset="1" stop-color="#B9B5C6"/>
  </radialGradient>
  <radialGradient id="clayInk" cx="32%" cy="24%" r="80%">
    <stop offset="0" stop-color="#4A4952"/>
    <stop offset=".5" stop-color="#1D1C22"/>
    <stop offset="1" stop-color="#08080A"/>
  </radialGradient>
  <radialGradient id="clayLilac" cx="34%" cy="26%" r="80%">
    <stop offset="0" stop-color="#F4F0FF"/>
    <stop offset=".5" stop-color="#C9BDFB"/>
    <stop offset="1" stop-color="#8E7FDB"/>
  </radialGradient>
  <linearGradient id="nightGround" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#1E1D24"/>
    <stop offset="1" stop-color="#0A0A0C"/>
  </linearGradient>
  <filter id="blur" x="-20%" y="-80%" width="140%" height="260%"><feGaussianBlur stdDeviation="1.6"/></filter>
  <filter id="soft" x="-30%" y="-30%" width="160%" height="160%">
    <feGaussianBlur in="SourceAlpha" stdDeviation="2.4"/>
    <feOffset dy="3"/>
    <feComponentTransfer><feFuncA type="linear" slope=".28"/></feComponentTransfer>
    <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <filter id="softDark" x="-30%" y="-30%" width="160%" height="160%">
    <feGaussianBlur in="SourceAlpha" stdDeviation="3"/>
    <feOffset dy="4"/>
    <feComponentTransfer><feFuncA type="linear" slope=".55"/></feComponentTransfer>
    <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>`;

const pebble = (t, fill, eyeFill, eyeOpts = {}, filter = '') =>
  `<g transform="${t}" ${filter ? `filter="url(#${filter})"` : ''}>
     <path d="${BODY}" fill="${fill}"/>${eyes({ fill: eyeFill, ...eyeOpts })}
   </g>`;

// Each direction: name, one line on the idea, the tile's SVG content.
const directions = [
  {
    name: 'Peek',
    note: 'Oversized clay pebble rising from the corner, looking in. The crop does the work.',
    ground: 'url(#nightGround)',
    art: pebble(place(64, 70, 104, -18), 'url(#clayLight)', '#111113', { look: [0.2, -0.3] }, 'softDark'),
  },
  {
    name: 'Peek, day',
    note: 'The same crop in ink on white: the Quiet palette, still a character.',
    ground: '#FFFFFF',
    art: pebble(place(64, 70, 104, -18), 'url(#clayInk)', '#FFFFFF', { look: [0.2, -0.3] }, 'soft'),
  },
  {
    name: 'Lilac',
    note: 'Flat duotone: cream pebble on Pulse lilac, eyes cut through to the ground.',
    ground: '#B9A9FF',
    art: pebble(place(50, 54, 66, -8), '#FFFDF7', '#B9A9FF', { look: [1.4, -0.6] }),
  },
  {
    name: 'Blip',
    note: 'One eye taller than the other, a heartbeat blip read as a glance. The pulse in the face.',
    ground: '#111113',
    art: `<g transform="${place(50, 55, 66)}"><path d="${BODY}" fill="#F4F4F6"/>
      <rect x="${9.7 - 0.78}" y="${10.6 - 1.4}" width="1.55" height="2.8" rx=".78" fill="#111113"/>
      <rect x="${14.3 - 0.78}" y="${9.9 - 2.4}" width="1.55" height="4.8" rx=".78" fill="#111113"/></g>`,
  },
  {
    name: 'Clay',
    note: 'A soft lilac object sitting on its shadow. Friendly at any size.',
    ground: '#F3F0FA',
    art: `<ellipse cx="50" cy="76.5" rx="24" ry="3.6" fill="#1A1530" opacity=".16" filter="url(#blur)"/>` +
      pebble(place(50, 52, 62), 'url(#clayLilac)', '#2A2350', { look: [0.6, -0.2] }, 'soft'),
  },
  {
    name: 'Wink',
    note: 'Ink on white with one eye closed: in on it, quietly confident.',
    ground: '#FFFFFF',
    art: pebble(place(50, 54, 66, 6), '#111113', '#FFFFFF', { blink: true, look: [0.4, 0] }),
  },
  {
    name: 'Face',
    note: 'No body at all: the tile is the pebble. Two pills, maximum recognition at 29 px.',
    ground: '#111113',
    art: `<rect x="34" y="34" width="10" height="24" rx="5" fill="#F4F4F6"/>
          <rect x="56" y="34" width="10" height="24" rx="5" fill="#F4F4F6"/>`,
  },
  {
    name: 'Rise',
    note: 'The pebble surfacing from the bottom edge, eyes up: a market about to move.',
    ground: '#B9A9FF',
    art: pebble(place(50, 92, 92), '#111113', '#B9A9FF', { look: [0.5, -1.4], y: 9.6 }),
  },
];

const tile = (d, px, radius = true) => `
  <svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 100 100"
       style="border-radius:${radius ? 22.37 : 0}%; display:block; ${radius ? 'box-shadow:0 1px 0 rgba(0,0,0,.04), 0 10px 30px rgba(20,16,40,.14);' : ''}">
    <defs>${defs}</defs>
    <clipPath id="c${px}${d.name.replace(/\W/g, '')}"><rect width="100" height="100"/></clipPath>
    <g clip-path="url(#c${px}${d.name.replace(/\W/g, '')})">
      <rect width="100" height="100" fill="${d.ground}"/>${d.art}
    </g>
  </svg>`;

const card = (d, i) => `
  <div class="card">
    <div class="big">${tile(d, 236)}</div>
    <div class="row">
      ${tile(d, 60)}${tile(d, 40)}${tile(d, 29)}
    </div>
    <div class="label"><span class="n">${String(i + 1).padStart(2, '0')}</span> ${d.name}</div>
    <div class="note">${d.note}</div>
  </div>`;

const html = `<!doctype html><html><head><style>
  @font-face { font-family: AlloDisplay; src: ${font('AlloDisplay-SemiBold.woff2')}; font-weight: 600; }
  @font-face { font-family: AlloText; src: ${font('AlloText-Regular.woff2')}; font-weight: 400; }
  @font-face { font-family: AlloText; src: ${font('AlloText-Medium.woff2')}; font-weight: 500; }
  * { box-sizing: border-box; }
  body { margin: 0; background: #FAFAF9; color: #111113; font-family: AlloText, -apple-system, sans-serif; }
  .page { width: 1400px; padding: 64px 64px 72px; }
  h1 { font-family: AlloDisplay; font-weight: 600; font-size: 44px; letter-spacing: -.02em; margin: 0 0 10px; }
  .lede { font-size: 17px; color: #5B5B63; margin: 0 0 44px; max-width: 760px; line-height: 1.45; }
  .grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 40px 32px; }
  .card { display: flex; flex-direction: column; align-items: flex-start; }
  .big { margin-bottom: 18px; }
  .row { display: flex; align-items: flex-end; gap: 14px; margin-bottom: 18px; }
  .label { font-family: AlloDisplay; font-weight: 600; font-size: 20px; margin-bottom: 6px; }
  .n { color: #A1A1AA; font-family: AlloText; font-weight: 500; font-size: 14px; margin-right: 6px; }
  .note { font-size: 14px; line-height: 1.45; color: #5B5B63; max-width: 270px; }
</style></head><body><div class="page">
  <h1>Pulse icon directions</h1>
  <p class="lede">All eight are the Pulse pebble: one simple shape with pill eyes and no mouth. Shown at
  home-screen sizes too (60, 40 and 29 px), because an icon is judged small.</p>
  <div class="grid">${directions.map(card).join('')}</div>
</div></body></html>`;

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1400, height: 900 }, deviceScaleFactor: SCALE });
  const tmp = path.join(__dirname, '.brand-icons.html');
  fs.writeFileSync(tmp, html);
  await p.goto('file://' + tmp, { waitUntil: 'networkidle' });
  fs.unlinkSync(tmp);
  await p.evaluate(() => document.fonts.ready);
  const el = await p.$('.page');
  await el.screenshot({ path: path.join(OUT, 'brand-icons.png') });
  await b.close();
  console.log('wrote', path.join(OUT, 'brand-icons.png'));
})();
