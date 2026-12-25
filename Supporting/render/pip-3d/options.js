// Five mascot directions side by side: hero, poses, app icon, and the same
// app moment (an empty watchlist) for each.
//   ALT=<dir with <char>/ and <char>-close/ renders> OUT=<dir> node options.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const ALT = process.env.ALT;
const OUT = process.env.OUT || path.join(__dirname, '..', '..', '..', 'docs', 'design', 'logo');
const img = (rel) => 'data:image/png;base64,' + fs.readFileSync(path.join(ALT, rel)).toString('base64');
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, '..', 'fonts', f)).toString('base64');

const chars = [
  { id: 'pip', name: 'Pip', key: 'A', idea: 'A round pebble. The Pulse mark with a face.',
    good: 'Friendliest, most like the logo', watch: 'Round mascots are common' },
  { id: 'tick', name: 'Tick', key: 'B', idea: 'A candlestick with a wick, from the price chart.',
    good: 'Says "trading" at a glance', watch: 'Tall: needs room on screens' },
  { id: 'blip', name: 'Blip', key: 'C', idea: 'A low, heavy mochi that sits and waits.',
    good: 'Calmest, fits small spaces', watch: 'Least energetic in motion' },
  { id: 'cent', name: 'Cent', key: 'D', idea: 'A thick coin on its edge, rim and all.',
    good: 'Most own-able, reads as money', watch: 'Coin can feel like crypto' },
  { id: 'ping', name: 'Ping', key: 'E', idea: 'A drop of liquidity with a soft point.',
    good: 'Most distinctive silhouette', watch: 'Drop shape is used by some apps' },
];

const css = `
@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}
@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}
body{width:2600px;background:#E9E7EF;font-family:AT;-webkit-font-smoothing:antialiased;padding:56px 48px 64px;color:#121115}
.head{display:flex;justify-content:space-between;align-items:flex-end;padding:0 8px 36px}
.head .k{font:500 20px AT;color:#7B6BE0}.head h1{font:600 64px/1 AD;letter-spacing:-.035em;margin-top:12px}
.head p{font:400 22px/1.5 AT;color:#6E6A7A;max-width:900px;text-align:right}
.cols{display:grid;grid-template-columns:repeat(5,1fr);gap:22px}
.col{background:#F6F5F9;border-radius:34px;overflow:hidden}
.hero{height:500px;position:relative;overflow:hidden;background:radial-gradient(110% 90% at 50% 15%,#D6CEFF,#9384EC 55%,#3A3350 100%)}
.hero img{position:absolute;left:50%;bottom:-30px;width:560px;transform:translateX(-50%)}
.hero .tag{position:absolute;left:24px;top:22px;font:600 24px AD;color:#fff;background:rgba(18,17,21,.28);padding:8px 16px;border-radius:20px;backdrop-filter:blur(6px)}
.meta{padding:26px 28px 6px}
.meta h2{font:600 46px/1 AD;letter-spacing:-.03em}
.meta p{font:400 20px/1.45 AT;color:#55515F;margin-top:10px;min-height:58px}
.poses{display:grid;grid-template-columns:repeat(3,1fr);padding:4px 10px 0}
.poses img{width:100%;aspect-ratio:1;object-fit:contain}
.pros{padding:6px 28px 24px;font:400 18px/1.5 AT;color:#55515F}
.pros div{display:flex;gap:10px;margin-top:6px}.pros b{font-weight:500;color:#121115;min-width:62px}
.row2{display:flex;gap:18px;padding:0 24px 26px;align-items:center}
.icon{width:132px;height:132px;border-radius:30px;overflow:hidden;position:relative;flex:none;
  background:radial-gradient(90% 90% at 50% 20%,#D8D0FF,#8576E4);box-shadow:0 12px 28px rgba(40,30,90,.25)}
.icon img{position:absolute;left:50%;width:200px;bottom:-34px;transform:translateX(-50%)}
.phone{flex:1;height:300px;border-radius:30px;background:#0B0B0D;color:#F4F4F6;position:relative;overflow:hidden;text-align:center}
.phone img{width:170px;margin-top:14px}
.phone .t{font:500 20px AT;margin-top:-6px}.phone .s{font:400 15px/1.35 AT;color:#8E8E96;margin-top:6px;padding:0 18px}
.phone .b{display:inline-block;margin-top:12px;background:#F4F4F6;color:#0B0B0D;font:500 15px AT;padding:9px 18px;border-radius:18px}
`;

const col = (c) => `<div class="col">
  <div class="hero"><img src="${img(`${c.id}/idle.png`)}"><div class="tag">${c.key}</div></div>
  <div class="meta"><h2>${c.name}</h2><p>${c.idea}</p></div>
  <div class="poses">${['hello', 'celebrate', 'sleeping'].map((p) => `<img src="${img(`${c.id}/${p}.png`)}">`).join('')}</div>
  <div class="pros"><div><b>Good</b>${c.good}</div><div><b>Watch</b>${c.watch}</div></div>
  <div class="row2"><div class="icon"><img src="${img(`${c.id}/hello.png`)}"></div>
    <div class="phone"><img src="${img(`${c.id}/sleeping.png`)}"><div class="t">No starred markets yet</div>
      <div class="s">Tap the star on any market to keep it here.</div><div class="b">Explore markets</div></div></div>
</div>`;

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
<div class="head"><div><div class="k">Mascot directions</div><h1>Five ways to give Pulse a face</h1></div>
<p>All five are built from the Pulse mark: 62% lilac, the rest ink, split by the cut. Same clay, same face, different body. Each is shown as an app icon and in a real empty screen.</p></div>
<div class="cols">${chars.map(col).join('')}</div>
</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2600, height: 1000 } });
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  fs.mkdirSync(OUT, { recursive: true });
  await page.screenshot({ path: path.join(OUT, 'pip-options.png'), fullPage: true });
  await browser.close();
  console.log('ok');
})();
