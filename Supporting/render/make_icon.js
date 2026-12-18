// Renders the app icon and the tab bar's mark from one geometry
// (pebble.js), so the Home tab, the icon and the welcome screen are always
// the same shape.
//
// The icon is Quiet: the pebble in ink on a white ground, a little below
// centre so it sits rather than floats. Three appearances, as iOS 18+
// asks for: light (ink on white), dark (white on near-black) and tinted
// (white on black, which iOS recolours). Square and unmasked — iOS applies
// its own squircle, and a pre-rounded PNG shows pale corners inside it.
//
// Also writes Pulse/Assets.xcassets/PulseMark.imageset: the mark as a
// vector template image, for the Home tab.
//
//   node make_icon.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const { MARK } = require('./pebble');

const ROOT = path.resolve(__dirname, '../..');
const ICONSET = path.join(ROOT, 'Pulse/Assets.xcassets/AppIcon.appiconset');
const MARKSET = path.join(ROOT, 'Pulse/Assets.xcassets/PulseMark.imageset');

// The mark spans 17.8 of its 24 units; at 0.62 of the tile it reads at 60px
// on a home screen and still leaves the corners empty.
const icon = (ground, ink, px = 1024) => {
  const unit = (px * 0.62) / 17.8;
  const x = px / 2 - 12 * unit, y = px * 0.52 - 12.1 * unit;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 ${px} ${px}">
  <rect width="${px}" height="${px}" fill="${ground}"/>
  <path transform="translate(${x} ${y}) scale(${unit})" d="${MARK}" fill="${ink}" fill-rule="evenodd"/>
</svg>`;
};

const markSVG = `<svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24">
  <path d="${MARK}" fill="#000000" fill-rule="evenodd"/>
</svg>
`;

(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1024, height: 1024 }, deviceScaleFactor: 1 });
  const variants = [
    ['AppIcon.png', '#FFFFFF', '#111113'],
    ['AppIcon-Dark.png', '#0B0B0D', '#F4F4F6'],
    ['AppIcon-Tinted.png', '#000000', '#FFFFFF'],
  ];
  for (const [name, ground, ink] of variants) {
    await p.setContent(`<!doctype html><html><body style="margin:0">${icon(ground, ink)}</body></html>`);
    await p.screenshot({ path: path.join(ICONSET, name) });
  }
  await b.close();

  fs.writeFileSync(path.join(ICONSET, 'Contents.json'), JSON.stringify({
    images: [
      { filename: 'AppIcon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
      { appearances: [{ appearance: 'luminosity', value: 'dark' }],
        filename: 'AppIcon-Dark.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
      { appearances: [{ appearance: 'luminosity', value: 'tinted' }],
        filename: 'AppIcon-Tinted.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
    ],
    info: { author: 'xcode', version: 1 },
  }, null, 2) + '\n');

  fs.mkdirSync(MARKSET, { recursive: true });
  fs.writeFileSync(path.join(MARKSET, 'PulseMark.svg'), markSVG);
  fs.writeFileSync(path.join(MARKSET, 'Contents.json'), JSON.stringify({
    images: [{ filename: 'PulseMark.svg', idiom: 'universal' }],
    info: { author: 'xcode', version: 1 },
    properties: { 'preserves-vector-representation': true, 'template-rendering-intent': 'template' },
  }, null, 2) + '\n');
  console.log('wrote AppIcon (light, dark, tinted) and PulseMark.imageset');
})();
