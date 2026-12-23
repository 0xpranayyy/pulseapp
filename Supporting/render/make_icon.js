// Renders every image of the Pulse mark from one geometry (odds.js), so the
// app icon, the watch icon, the Home tab and the launch screen are always
// the same shape as the mark drawn in the app.
//
// The icon is the mark at rest (62/38): white and lilac on ink, the circle
// spanning 62% of the tile so it reads at home-screen size and still
// leaves the corners quiet. Three appearances, as iOS 18+ asks for: light,
// dark and tinted (greyscale, which iOS recolours). Square and unmasked —
// iOS applies its own squircle.
//
// The launch screen shows the mark at 50/50, the market before it opens;
// the opening animation (SplashView.swift) starts from exactly that frame
// and springs the split to 62. Keep LAUNCH_PT in step with
// `SplashView.markSize`.
//
//   node make_icon.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const { mark } = require('./odds');

const ROOT = path.resolve(__dirname, '../..');
const ASSETS = path.join(ROOT, 'Pulse/Assets.xcassets');
const ICONSET = path.join(ASSETS, 'AppIcon.appiconset');
const WATCHSET = path.join(ROOT, 'PulseWatch/Assets.xcassets/AppIcon.appiconset');
const MARKSET = path.join(ASSETS, 'PulseMark.imageset');
const LAUNCHSET = path.join(ASSETS, 'LaunchMark.imageset');
const LAUNCHBG = path.join(ASSETS, 'LaunchBackground.colorset');

const LAUNCH_PT = 88;

const C = {
  ink: '#111113', inkDark: '#F4F4F6',
  lilac: '#B9A9FF', lilacDark: '#A797FF',
  canvas: '#FFFFFF', canvasDark: '#0B0B0D',
  // Brand.hairline: the launch mark is unpriced grey; the opening colours it.
  hairline: '#D4D4D9', hairlineDark: '#34343B',
  white: '#FFFFFF',
};

const svg = (px, body, ground) => `<svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 ${px} ${px}">
  ${ground ? `<rect width="${px}" height="${px}" fill="${ground}"/>` : ''}${body}
</svg>`;

const icon = (ground, left, right, px = 1024) =>
  svg(px, mark(px / 2, px / 2, px * 0.31, left, right), ground);

const json = (o) => JSON.stringify(o, null, 2) + '\n';

(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1024, height: 1024 }, deviceScaleFactor: 1 });
  const shoot = async (markup, file, px, transparent = false) => {
    await p.setViewportSize({ width: px, height: px });
    await p.setContent(`<!doctype html><html><body style="margin:0;background:transparent">${markup}</body></html>`);
    await p.screenshot({ path: file, omitBackground: transparent, clip: { x: 0, y: 0, width: px, height: px } });
  };

  // App icon.
  await shoot(icon(C.ink, C.white, C.lilac), path.join(ICONSET, 'AppIcon.png'), 1024);
  await shoot(icon(C.canvasDark, C.inkDark, C.lilacDark), path.join(ICONSET, 'AppIcon-Dark.png'), 1024);
  await shoot(icon('#000000', '#FFFFFF', '#8C8C8C'), path.join(ICONSET, 'AppIcon-Tinted.png'), 1024);
  fs.writeFileSync(path.join(ICONSET, 'Contents.json'), json({
    images: [
      { filename: 'AppIcon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
      { appearances: [{ appearance: 'luminosity', value: 'dark' }],
        filename: 'AppIcon-Dark.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
      { appearances: [{ appearance: 'luminosity', value: 'tinted' }],
        filename: 'AppIcon-Tinted.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
    ],
    info: { author: 'xcode', version: 1 },
  }));

  // Watch icon: the same tile; watchOS crops it to a circle, which the
  // mark sits well inside.
  await shoot(icon(C.ink, C.white, C.lilac), path.join(WATCHSET, 'AppIcon.png'), 1024);

  // Launch screen mark at 50/50, transparent, over LaunchBackground.
  fs.mkdirSync(LAUNCHSET, { recursive: true });
  const launchImages = [];
  for (const [suffix, left, right, dark] of [['', C.hairline, C.hairline, false], ['-Dark', C.hairlineDark, C.hairlineDark, true]]) {
    for (const scale of [1, 2, 3]) {
      const px = LAUNCH_PT * scale;
      const file = `LaunchMark${suffix}@${scale}x.png`;
      await shoot(svg(px, mark(px / 2, px / 2, px / 2, left, right, 0.5)), path.join(LAUNCHSET, file), px, true);
      launchImages.push({
        ...(dark ? { appearances: [{ appearance: 'luminosity', value: 'dark' }] } : {}),
        filename: file, idiom: 'universal', scale: `${scale}x`,
      });
    }
  }
  fs.writeFileSync(path.join(LAUNCHSET, 'Contents.json'), json({
    images: launchImages, info: { author: 'xcode', version: 1 },
  }));
  await b.close();

  // Launch background: the canvas, light and dark.
  const comp = (hex) => ({
    alpha: '1.000',
    red: '0x' + hex.slice(1, 3), green: '0x' + hex.slice(3, 5), blue: '0x' + hex.slice(5, 7),
  });
  fs.mkdirSync(LAUNCHBG, { recursive: true });
  fs.writeFileSync(path.join(LAUNCHBG, 'Contents.json'), json({
    colors: [
      { color: { 'color-space': 'srgb', components: comp(C.canvas) }, idiom: 'universal' },
      { appearances: [{ appearance: 'luminosity', value: 'dark' }],
        color: { 'color-space': 'srgb', components: comp(C.canvasDark) }, idiom: 'universal' },
    ],
    info: { author: 'xcode', version: 1 },
  }));

  // Home tab: a template image. One colour only, so the lilac side is the
  // same ink at 40% — the tab bar tints both — and the gap is wider than
  // the brand's so the cut survives at 24 points.
  const s = require('./odds').sides(12, 12, 10.5, 0.62, 0.075);
  fs.mkdirSync(MARKSET, { recursive: true });
  fs.writeFileSync(path.join(MARKSET, 'PulseMark.svg'),
`<svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24">
  <path d="${s.left}" fill="#000000"/>
  <path d="${s.right}" fill="#000000" fill-opacity="0.4"/>
</svg>
`);
  fs.writeFileSync(path.join(MARKSET, 'Contents.json'), json({
    images: [{ filename: 'PulseMark.svg', idiom: 'universal' }],
    info: { author: 'xcode', version: 1 },
    properties: { 'preserves-vector-representation': true, 'template-rendering-intent': 'template' },
  }));
  console.log('wrote AppIcon, watch icon, LaunchMark, LaunchBackground, PulseMark');
})();
