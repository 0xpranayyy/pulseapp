// Puff, the Pulse mascot and mark: one cloud built from exact circles.
//
// A cloud is the crowd: every price in Pulse is what many people think.
// The silhouette is constructed, not sketched — three circles on one base,
// so it stays crisp from a billboard down to 16 px — and the face is
// deliberately small and low, which is what makes it read as a character.
//
//   node puff-mark.js            -> docs/design/logo/puff-mark.png
//   OUT=/tmp/x SCALE=1 node puff-mark.js
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const OUT = process.env.OUT || path.join(ROOT, 'docs', 'design', 'logo');
const SCALE = Number(process.env.SCALE || 2);

const INK = '#111113';
const LILAC = '#B9A9FF';
const LILAC_DEEP = '#7E6BE6';
const CREAM = '#FFFDF7';

// Construction, on a 100-unit square. Centre of mass sits at (50, 56).
const C = {
  left: { cx: 31, cy: 65, r: 17 },
  top: { cx: 51, cy: 44, r: 24 },
  right: { cx: 71, cy: 64, r: 18 },
  // Flat bottom, tangent to both side circles at y = 82.
  base: { x: 31, y: 50, w: 40, h: 32, rx: 0 },
};
const shape = fill => `
  <circle cx="${C.left.cx}" cy="${C.left.cy}" r="${C.left.r}" fill="${fill}"/>
  <circle cx="${C.top.cx}" cy="${C.top.cy}" r="${C.top.r}" fill="${fill}"/>
  <circle cx="${C.right.cx}" cy="${C.right.cy}" r="${C.right.r}" fill="${fill}"/>
  <rect x="${C.base.x}" y="${C.base.y}" width="${C.base.w}" height="${C.base.h}" rx="${C.base.rx}" fill="${fill}"/>`;

// Faces share one geometry: eyes 13 units apart, on the line y = 60.
const faces = {
  calm: k => `
    <ellipse cx="44" cy="60" rx="3.3" ry="4.6" fill="${k}"/>
    <ellipse cx="57" cy="60" rx="3.3" ry="4.6" fill="${k}"/>
    <path d="M47.6 67.4 Q50.5 70 53.4 67.4" fill="none" stroke="${k}" stroke-width="2.4" stroke-linecap="round"/>`,
  win: k => `
    <path d="M40.6 61.2 Q44 56.4 47.4 61.2" fill="none" stroke="${k}" stroke-width="2.8" stroke-linecap="round"/>
    <path d="M53.6 61.2 Q57 56.4 60.4 61.2" fill="none" stroke="${k}" stroke-width="2.8" stroke-linecap="round"/>
    <path d="M46.4 66.2 Q50.5 71.4 54.6 66.2 Z" fill="${k}" stroke="${k}" stroke-width="1.4" stroke-linejoin="round"/>`,
  wow: k => `
    <ellipse cx="44" cy="59" rx="3.6" ry="5" fill="${k}"/>
    <ellipse cx="57" cy="59" rx="3.6" ry="5" fill="${k}"/>
    <ellipse cx="50.5" cy="69" rx="2.3" ry="2.8" fill="${k}"/>`,
  think: k => `
    <ellipse cx="45" cy="58.4" rx="3.1" ry="4.4" fill="${k}"/>
    <ellipse cx="58" cy="58.4" rx="3.1" ry="4.4" fill="${k}"/>
    <path d="M48 68 H54" fill="none" stroke="${k}" stroke-width="2.4" stroke-linecap="round"/>`,
  sleep: k => `
    <path d="M40.8 60 Q44 62.6 47.2 60" fill="none" stroke="${k}" stroke-width="2.6" stroke-linecap="round"/>
    <path d="M53.8 60 Q57 62.6 60.2 60" fill="none" stroke="${k}" stroke-width="2.6" stroke-linecap="round"/>
    <ellipse cx="50.5" cy="67.6" rx="1.9" ry="1.5" fill="${k}"/>`,
};

// Flat Puff: one colour body, face cut in another.
const flat = (body, face, mood = 'calm') => `${shape(body)}${faces[mood](face)}`;

// Rendered Puff: soft studio light on a matte white object.
let uid = 0;
const lit = (mood = 'calm', tone = 'white') => {
  const id = `l${uid++}`;
  const t = tone === 'white'
    ? { hi: '#FFFFFF', mid: '#F1EFF6', lo: '#C9C4D8', rim: '#FFFFFF', face: INK, shadow: '#000000' }
    : { hi: '#E7E1FF', mid: '#B9A9FF', lo: '#7462D6', rim: '#D9D0FF', face: '#1B1533', shadow: '#1B1533' };
  return `
  <defs>
    <clipPath id="${id}c">${shape('#000')}</clipPath>
    <radialGradient id="${id}g" cx="38%" cy="26%" r="82%">
      <stop offset="0" stop-color="${t.hi}"/><stop offset=".55" stop-color="${t.mid}"/><stop offset="1" stop-color="${t.lo}"/>
    </radialGradient>
    <filter id="${id}b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="5"/></filter>
    <filter id="${id}s" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="3.2"/></filter>
  </defs>
  <ellipse cx="51" cy="86" rx="33" ry="4.2" fill="${t.shadow}" opacity=".32" filter="url(#${id}s)"/>
  <g clip-path="url(#${id}c)">
    <rect width="100" height="100" fill="url(#${id}g)"/>
    <ellipse cx="54" cy="94" rx="44" ry="15" fill="${t.lo}" opacity=".55" filter="url(#${id}b)"/>
    <ellipse cx="42" cy="28" rx="16" ry="9" fill="${t.hi}" opacity=".9" filter="url(#${id}b)"/>
  </g>
  ${faces[mood](t.face)}`;
};

// A tile with optional transform for oversized crops.
const tile = (px, ground, art, t = '', radius = true) => `
  <svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 100 100"
       style="display:block;border-radius:${radius ? 22.37 : 0}%;${radius ? 'box-shadow:0 1px 0 rgba(0,0,0,.04),0 12px 32px rgba(20,16,40,.16);' : ''}">
    <rect width="100" height="100" fill="${ground}"/><g transform="${t}">${art}</g>
  </svg>`;

const centred = 'translate(50 50) scale(.86) translate(-51.5 -58)';
const crop = 'translate(50 50) scale(1.55) translate(-46 -50)';

const construction = `
  <svg width="300" height="300" viewBox="0 0 100 100" style="display:block">
    <rect width="100" height="100" fill="#FFFFFF"/>
    <g stroke="#E4E1EA" stroke-width=".25">${Array.from({ length: 9 }, (_, i) => `<path d="M${(i + 1) * 10} 0 V100 M0 ${(i + 1) * 10} H100"/>`).join('')}</g>
    <g transform="${centred}">
      ${shape('#F1EEFF')}
      <g fill="none" stroke="${LILAC_DEEP}" stroke-width=".45" stroke-dasharray="1.4 1">
        <circle cx="${C.left.cx}" cy="${C.left.cy}" r="${C.left.r}"/>
        <circle cx="${C.top.cx}" cy="${C.top.cy}" r="${C.top.r}"/>
        <circle cx="${C.right.cx}" cy="${C.right.cy}" r="${C.right.r}"/>
        <rect x="${C.base.x}" y="${C.base.y}" width="${C.base.w}" height="${C.base.h}" rx="${C.base.rx}"/>
      </g>
      <g fill="${LILAC_DEEP}">
        <circle cx="${C.left.cx}" cy="${C.left.cy}" r=".9"/><circle cx="${C.top.cx}" cy="${C.top.cy}" r=".9"/>
        <circle cx="${C.right.cx}" cy="${C.right.cy}" r=".9"/>
      </g>
      ${faces.calm(INK)}
    </g>
  </svg>`;

const lockup = (body, face, word) => `
  <div class="lockup">
    <svg width="96" height="96" viewBox="0 0 100 100"><g transform="translate(50 50) scale(1.08) translate(-51.5 -60)">${flat(body, face)}</g></svg>
    <span style="color:${word}">Pulse</span>
  </div>`;

const moods = ['calm', 'win', 'wow', 'think', 'sleep'];
const moodLabel = { calm: 'Calm', win: 'You won', wow: 'Big move', think: 'Pending', sleep: 'Market closed' };

const html = `<!doctype html><html><head><style>
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
  @font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-SemiBold.woff2); font-weight: 600; }
  @font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
  * { box-sizing: border-box; margin: 0; }
  body { background: #F4F3F0; color: ${INK}; font-family: AlloText, sans-serif; -webkit-font-smoothing: antialiased; }
  .page { width: 1600px; padding: 64px; }
  h1 { font-family: AlloDisplay; font-weight: 600; font-size: 48px; letter-spacing: -.025em; }
  .lede { font-size: 17px; color: #5B5B63; line-height: 1.5; max-width: 880px; margin: 10px 0 44px; }
  .hero { display: grid; grid-template-columns: 520px 1fr; gap: 40px; margin-bottom: 40px; }
  .stage { height: 520px; border-radius: 40px; background: ${INK}; display: flex; align-items: center; justify-content: center; overflow: hidden; }
  .icons { display: grid; grid-template-columns: repeat(3, 280px); gap: 28px 24px; align-content: start; }
  .cap { font-size: 13px; color: #8A8A93; margin-top: 12px; }
  .row { display: grid; grid-template-columns: 300px 1fr 1fr; gap: 28px; margin-bottom: 40px; }
  .panel { height: 300px; border-radius: 28px; display: flex; align-items: center; justify-content: center; }
  .lockup { display: flex; align-items: center; gap: 14px; }
  .lockup span { font-family: AlloDisplay; font-weight: 700; font-size: 72px; letter-spacing: -.04em; }
  h2 { font-family: AlloDisplay; font-weight: 600; font-size: 22px; margin-bottom: 18px; }
  .moods { display: grid; grid-template-columns: repeat(5, 1fr); gap: 24px; }
  .mood { background: #FFFFFF; border-radius: 28px; padding: 22px 0 18px; display: flex; flex-direction: column; align-items: center; }
  .mood .cap { margin-top: 6px; font-size: 14px; color: #5B5B63; }
  .small { display: flex; align-items: flex-end; gap: 16px; margin-top: 8px; }
</style></head><body><div class="page">
  <h1>Puff</h1>
  <p class="lede">The Pulse mark. A cloud is the crowd: every price in Pulse is what many people think. Three circles on
  one base, a small face set low. One silhouette for the app icon, the logo and the mascot.</p>

  <div class="hero">
    <div class="stage"><svg width="520" height="520" viewBox="0 0 100 100"><g transform="translate(50 52) scale(.98) translate(-51.5 -58)">${lit('calm')}</g></svg></div>
    <div>
      <div class="icons">
        <div>${tile(280, INK, lit('calm'), crop)}<div class="cap">App icon · dark, cropped</div></div>
        <div>${tile(280, LILAC, flat(CREAM, INK), centred)}<div class="cap">App icon · lilac, flat</div></div>
        <div>${tile(280, '#F3F0FA', lit('calm', 'lilac'), centred)}<div class="cap">App icon · light, rendered</div></div>
      </div>
      <div class="small">
        ${tile(60, INK, lit('calm'), crop)}${tile(40, INK, lit('calm'), crop)}${tile(29, INK, flat('#F4F4F6', INK), crop)}
        ${tile(60, LILAC, flat(CREAM, INK), centred)}${tile(40, LILAC, flat(CREAM, INK), centred)}${tile(29, LILAC, flat(CREAM, INK), centred)}
      </div>
    </div>
  </div>

  <div class="row">
    <div>${construction}<div class="cap">Construction: three circles (r 17, 24, 18) and one flat baseline</div></div>
    <div class="panel" style="background:#FFFFFF">${lockup(INK, '#FFFFFF', INK)}</div>
    <div class="panel" style="background:${LILAC}">${lockup(CREAM, INK, INK)}</div>
  </div>

  <h2>In the app</h2>
  <div class="moods">${moods.map(m => `
    <div class="mood"><svg width="200" height="170" viewBox="0 12 100 85"><g transform="translate(50 54) scale(.95) translate(-51.5 -58)">${lit(m)}</g></svg>
    <div class="cap">${moodLabel[m]}</div></div>`).join('')}</div>
</div></body></html>`;

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: SCALE });
  const tmp = path.join(__dirname, '.puff-mark.html');
  fs.writeFileSync(tmp, html);
  await p.goto('file://' + tmp, { waitUntil: 'networkidle' });
  fs.unlinkSync(tmp);
  await p.evaluate(() => document.fonts.ready);
  await (await p.$('.page')).screenshot({ path: path.join(OUT, 'puff-mark.png') });
  await b.close();
  console.log('wrote', path.join(OUT, 'puff-mark.png'));
})();
