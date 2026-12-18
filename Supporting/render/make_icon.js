// Renders the shipping app icon to PNG at 1024, the only size the asset
// catalog needs — iOS derives the rest.
//
// The mark is the wordmark's tile at icon scale: one white pulse line, with
// a dot where it lands, on the brand's ultraviolet light. Four segments and
// no more, so it still reads at 60px on a home screen; the light is the
// same spectrum the onboarding stage drifts through, so the icon and the
// first screen are visibly one thing. A soft highlight across the top gives
// it the lit-from-above edge of Liquid Glass without drawing glass that iOS
// would then put glass on top of.
//
// Colours are parsed from Brand.swift, so the icon follows the palette.
// Pure SVG, no fonts, so there is no fallback-face failure mode to guard.
//
// The tile is square and unmasked: iOS applies its own squircle, and a
// pre-rounded PNG shows pale corners inside it.
//
//   node make_icon.js [out.png]
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const brand = fs.readFileSync(
  path.join(__dirname, '../../PulseCore/Sources/PulseCore/Design/Brand.swift'), 'utf8');
const spectrum = [...brand.match(/spectrum: \[Color\] = \[([\s\S]*?)\]/)[1].matchAll(/"(\w{6})"/g)]
  .map(m => '#' + m[1]);
// 0 night violet, 1 deep ultraviolet, 2 near-black violet, 3 electric blue,
// 4 ultraviolet, 5 magenta, 6 ink.
const [NIGHT, DEEP, , BLUE, UV, MAGENTA] = spectrum;

// The pulse: a run-up, a dip, the spike, a settle, and the dot.
const LINE = 'M34,122 L74,122 L90,92 L112,156 L136,62 L154,112 L186,112';
const DOT = { x: 186, y: 112 };

const svg = (px) => `
<svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 220 220">
  <defs>
    <radialGradient id="blue" cx="18%" cy="16%" r="70%">
      <stop offset="0" stop-color="${BLUE}" stop-opacity=".95"/><stop offset="1" stop-color="${BLUE}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="magenta" cx="92%" cy="88%" r="75%">
      <stop offset="0" stop-color="${MAGENTA}" stop-opacity=".9"/><stop offset="1" stop-color="${MAGENTA}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="uv" cx="55%" cy="48%" r="60%">
      <stop offset="0" stop-color="${UV}" stop-opacity=".85"/><stop offset="1" stop-color="${UV}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="base" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="${DEEP}"/><stop offset="1" stop-color="${NIGHT}"/>
    </linearGradient>
    <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".22"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
    </linearGradient>
    <filter id="glow" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="7"/>
    </filter>
  </defs>
  <rect width="220" height="220" fill="url(#base)"/>
  <rect width="220" height="220" fill="url(#blue)"/>
  <rect width="220" height="220" fill="url(#magenta)"/>
  <rect width="220" height="220" fill="url(#uv)"/>
  <ellipse cx="110" cy="-30" rx="170" ry="110" fill="url(#sheen)"/>
  <g fill="none" stroke-linecap="round" stroke-linejoin="round">
    <path d="${LINE}" stroke="#FFFFFF" stroke-opacity=".55" stroke-width="18" filter="url(#glow)"/>
    <path d="${LINE}" stroke="#FFFFFF" stroke-width="15"/>
  </g>
  <circle cx="${DOT.x}" cy="${DOT.y}" r="16" fill="#FFFFFF" opacity=".35" filter="url(#glow)"/>
  <circle cx="${DOT.x}" cy="${DOT.y}" r="12.5" fill="#FFFFFF"/>
</svg>`;

(async () => {
  const out = process.argv[2] || 'AppIcon.png';
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1024, height: 1024 }, deviceScaleFactor: 1 });
  await p.setContent(`<!doctype html><html><body style="margin:0">${svg(1024)}</body></html>`);
  await p.screenshot({ path: out, omitBackground: false });
  await b.close();
  console.log('wrote ' + out + ' (pulse on ultraviolet, 1024)');
})();
