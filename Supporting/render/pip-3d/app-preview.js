// Pip in the app, before it is built: every screen that changes, drawn in
// the quiet design with live market data.
//   PIP=<dir with all/> DATA=<live data.json> OUT=<dir> node app-preview.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const PIP = process.env.PIP;
const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || path.join(__dirname, '..', '..', '..', 'docs', 'design', 'logo');
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, '..', 'fonts', f)).toString('base64');
const P = (name) => 'data:image/png;base64,' + fs.readFileSync(path.join(PIP, 'all', `${name}.png`)).toString('base64');

const call = D.binary;                       // today's call: a real, open Yes/No market
const pct = (p) => (p < 0.01 ? '<1' : p > 0.99 ? '>99' : Math.round(p * 100)) + '%';
const callTitle = call.title.replace(/\?$/, '').replace(/^US x Iran/, 'US–Iran') + '?';
const home = D.home.filter((h) => h.image).slice(0, 6);

const css = `
@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}
@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}
body{width:2560px;background:#161618;font-family:AT;-webkit-font-smoothing:antialiased;padding:72px 80px 90px;color:#F4F4F6}
.head .k{font:500 18px AT;color:#A797FF}.head h1{font:600 56px/1 AD;letter-spacing:-.035em;margin-top:12px}
.head p{font:400 20px/1.5 AT;color:#8A8A94;margin-top:14px;max-width:1300px}
.sec{margin-top:70px}.sec h2{font:600 30px AD;letter-spacing:-.02em}.sec h2 span{color:#6E6E78;font:400 20px AT;margin-left:14px;letter-spacing:0}
.row{display:flex;gap:30px;margin-top:26px;flex-wrap:wrap}
.cell{width:372px}
.cap{font:500 18px AT;color:#C9C4DD;margin-top:18px}.cap2{font:400 16px/1.45 AT;color:#7C7886;margin-top:4px}
.ph{width:372px;height:806px;border-radius:52px;background:#0B0B0D;position:relative;overflow:hidden;box-shadow:0 0 0 10px #232326,0 30px 70px rgba(0,0,0,.5)}
.sb{display:flex;justify-content:space-between;padding:18px 32px 0;font:500 16px AT}
.pad{padding:14px 22px}
.nav{position:absolute;left:18px;right:18px;bottom:18px;height:62px;border-radius:31px;background:rgba(40,40,46,.72);display:flex;justify-content:space-around;align-items:center;font:500 11px AT;color:#9A9AA2;border:1px solid rgba(255,255,255,.06)}
.nav b{font-weight:500;color:#F4F4F6}
.brand{display:flex;align-items:center;gap:9px;font:600 24px AD;letter-spacing:-.02em;margin-top:6px}
.brand i{width:22px;height:22px;border-radius:50%;background:linear-gradient(90deg,#A797FF 62%,#F4F4F6 62%)}
.h3{font:500 19px AD;margin-top:22px}.sub{font:400 13px AT;color:#8E8E96;margin-top:2px}
.card{margin-top:12px;border-radius:24px;background:#17161C;border:1px solid rgba(255,255,255,.06);padding:18px;position:relative;overflow:hidden}
.card .pip{position:absolute;right:-26px;top:-24px;width:170px}
.k2{font:500 13px AT;color:#A797FF}
.q{font:500 18px/1.3 AT;margin-top:8px;width:205px}
.big{font:600 46px/1 AD;letter-spacing:-.03em;margin-top:14px}.big span{font:400 14px AT;color:#8E8E96;margin-left:6px;letter-spacing:0}
.yn{display:flex;gap:10px;margin-top:14px}.yn div{flex:1;height:48px;border-radius:24px;display:flex;align-items:center;justify-content:center;font:500 17px AT}
.yes{background:rgba(61,220,132,.14);color:#57E39A}.no{background:rgba(255,107,107,.14);color:#FF8A8A}
.yes.on{background:#3DDC84;color:#0B0B0D}
.fine{font:400 12px AT;color:#7C7886;margin-top:10px;text-align:center}
.dots{display:flex;gap:7px;align-items:center;margin-top:14px}.dots b{width:22px;height:22px;border-radius:50%;background:#A797FF}.dots b.off{background:#2A2833}.dots span{font:500 13px AT;color:#C9C4DD;margin-left:4px}
.rowi{display:flex;align-items:center;gap:12px;padding:12px 0;border-bottom:1px dashed rgba(255,255,255,.07)}
.rowi img{width:38px;height:38px;border-radius:10px;object-fit:cover}.rowi .t{flex:1;font:400 14px/1.3 AT}.rowi .v{font:500 15px AT}
.center{display:flex;flex-direction:column;align-items:center;text-align:center;padding:0 30px}
.center .pipbig{width:250px;margin-top:120px}
.center h4{font:600 26px/1.15 AD;letter-spacing:-.02em;margin-top:6px}.center p{font:400 15px/1.45 AT;color:#8E8E96;margin-top:8px}
.btn{margin-top:20px;height:50px;border-radius:25px;background:#F4F4F6;color:#0B0B0D;font:500 16px AT;display:flex;align-items:center;justify-content:center;padding:0 26px}
.btn.ghost{background:rgba(255,255,255,.1);color:#F4F4F6}
.ring{width:46px;height:46px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center;font:500 12px AT}
.goal{display:flex;align-items:center;gap:14px;padding:13px 0;border-bottom:1px dashed rgba(255,255,255,.07)}
.goal .t{flex:1}.goal .t div{font:500 15px AT}.goal .t span{font:400 12px AT;color:#8E8E96}
.goal img{width:44px}
.stk{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:6px;margin-top:14px}
.stk div{aspect-ratio:1;border-radius:18px;background:#17161C;display:flex;align-items:center;justify-content:center;position:relative;overflow:hidden}
.stk img{width:118%;max-width:none}.stk .lock img{filter:brightness(0) invert(1);opacity:.07}
.stk .lock:after{content:"";position:absolute;width:14px;height:14px;border-radius:4px;border:2px solid #4A4852;bottom:10px}
.bars{display:flex;gap:5px;padding:12px 20px 0}.bars i{flex:1;height:4px;border-radius:2px;background:rgba(255,255,255,.2)}.bars i.on{background:#F4F4F6}
.toast{position:absolute;left:18px;right:18px;top:58px;border-radius:22px;background:rgba(40,40,46,.85);display:flex;align-items:center;gap:10px;padding:10px 14px;font:500 14px AT;border:1px solid rgba(255,255,255,.07)}
.toast img{width:46px;margin:-8px -4px -8px -8px}
.sheet{position:absolute;left:0;right:0;bottom:0;height:560px;border-radius:34px 34px 0 0;background:#141317;border-top:1px solid rgba(255,255,255,.06)}
`;

const ph = (inner, nav = '') => `<div class="ph"><div class="sb"><span>9:41</span><span>●●● ▮</span></div>${inner}${nav}</div>`;
const navBar = (on) => `<div class="nav">${['Home', 'Portfolio', 'Live', 'Activity', 'Search'].map((t) => t === on ? `<b>${t}</b>` : `<span>${t}</span>`).join('')}</div>`;
const cell = (inner, cap, cap2) => `<div class="cell">${inner}<div class="cap">${cap}</div><div class="cap2">${cap2}</div></div>`;
const homeRows = home.slice(0, 3).map((h) => `<div class="rowi"><img src="${h.image}"><div class="t">${h.title.length > 38 ? h.title.slice(0, 36) + '…' : h.title}</div><div class="v">${pct(h.p)}</div></div>`).join('');

// ---- Today's call
const callCard = (state) => {
  const pose = state === 'open' ? 'call' : state === 'made' ? 'celebrate' : 'trophy';
  const top = state === 'right' ? 'Resolved · Jan 16' : 'Ends Jan 15 · free';
  const body = state === 'open'
    ? `<div class="big">${pct(call.p)}<span>say Yes</span></div><div class="yn"><div class="yes">Yes</div><div class="no">No</div></div><div class="fine">No money involved. See if you were right when it ends.</div>`
    : state === 'made'
      ? `<div class="big">Yes<span>your call · ${pct(call.p)} agree</span></div><div class="yn"><div class="yes on">You said Yes</div></div><div class="fine">Pip will tell you when it resolves.</div>`
      : `<div class="big" style="color:#57E39A">Right<span>it resolved Yes</span></div><div class="fine" style="text-align:left;margin-top:12px">Only ${pct(call.p)} of the crowd agreed with you.</div>`;
  const dots = state === 'open' ? 4 : 5;
  return `<div class="card"><img class="pip" src="${P(pose)}"><div class="k2">${top}</div><div class="q">${callTitle}</div>${body}
    <div class="dots">${Array.from({ length: 7 }, (_, i) => `<b class="${i < dots ? '' : 'off'}"></b>`).join('')}<span>${dots}-day streak</span></div></div>`;
};
const homeWith = (state) => ph(`<div class="pad"><div class="brand"><i></i>Pulse</div><div class="h3">Today's call</div><div class="sub">One free call a day</div>${callCard(state)}<div class="h3">Trending</div>${homeRows}</div>`, navBar('Home'));

// ---- Goals
const goals = [
  ['call', 'Make 3 daily calls', '3 of 3', 1], ['trophy', '7-day call streak', '5 of 7', 5 / 7], ['celebrate', '5 calls right', '3 of 5', 0.6],
  ['watching', 'Star 3 markets', '1 of 3', 1 / 3], ['reading', 'Learn how prices work', 'Done', 1], ['heart', 'Turn on Face ID for trades', 'Not yet', 0],
];
const ring = (f) => `<div class="ring" style="background:conic-gradient(#A797FF ${f * 360}deg,#2A2833 0)"><div style="width:36px;height:36px;border-radius:50%;background:#0B0B0D;display:flex;align-items:center;justify-content:center">${f >= 1 ? '✓' : Math.round(f * 100) + '%'}</div></div>`;
const goalsPage = ph(`<div class="pad"><div style="display:flex;align-items:center;gap:6px;margin-top:4px"><img src="${P('trophy')}" style="width:120px;margin:-14px -10px -18px -16px"><div><div style="font:600 30px AD;letter-spacing:-.02em">5-day streak</div><div class="sub" style="font-size:14px">7 of 10 calls right · 9 stickers</div></div></div>
  <div class="h3" style="margin-top:14px">Goals</div>${goals.map(([p, t, s, f]) => `<div class="goal">${ring(f)}<div class="t"><div>${t}</div><span>${s}</span></div><img src="${P(p)}" style="${f >= 1 ? '' : 'filter:grayscale(1);opacity:.35'}"></div>`).join('')}
  <div class="sub" style="margin-top:12px">No goal ever asks you to deposit or trade more.</div></div>`);
const stickerPoses = ['hello', 'call', 'celebrate', 'reading', 'watching', 'trophy', 'heart', 'sleeping', 'jumping', 'thinking', 'waiting', 'shrug'];
const stickerPage = ph(`<div class="pad"><div style="font:600 30px AD;letter-spacing:-.02em;margin-top:6px">Stickers</div><div class="sub">9 of 16 · tap one to share it</div>
  <div class="stk">${stickerPoses.map((p, i) => `<div class="${i < 9 ? '' : 'lock'}"><img src="${P(p)}"></div>`).join('')}</div></div>`);
const unlockPage = ph(`<div class="center" style="height:100%;background:radial-gradient(90% 55% at 50% 32%,#3A3159,#0B0B0D 72%)"><img class="pipbig" style="width:300px;margin-top:80px" src="${P('trophy')}">
  <div style="display:flex;gap:8px;margin-top:6px"><span style="font:500 13px AT;color:#C9C4DD;background:rgba(255,255,255,.08);padding:7px 12px;border-radius:14px">7-day streak</span><span style="font:500 13px AT;color:#C9C4DD;background:rgba(255,255,255,.08);padding:7px 12px;border-radius:14px">Sticker 10 of 16</span></div>
  <h4 style="margin-top:16px">You earned a sticker</h4><p>Seven daily calls in a row.</p>
  <div class="btn" style="position:absolute;left:24px;right:24px;bottom:40px;overflow:hidden"><span style="position:absolute;left:0;top:0;bottom:0;width:62%;background:#A797FF"></span><span style="position:relative">Hold to unlock</span></div></div>`);

// ---- Recap
const orbit = (n) => home.concat(home).slice(0, n).map((h, i) => {
  const a = (i / n) * Math.PI * 2 - Math.PI / 2, r = 136 + (i % 2) * 14, s = 52 + (i % 3) * 8;
  const op = 0.35 + ((Math.sin(a) + 1) / 2) * 0.65;
  return `<img src="${h.image}" style="position:absolute;left:${186 + Math.cos(a) * r - s / 2}px;top:${340 + Math.sin(a) * r * 1.55 - s / 2}px;width:${s}px;height:${s}px;border-radius:12px;object-fit:cover;opacity:${op}">`;
}).join('');
const recap = (n, inner, pose) => ph(`<div class="bars">${[0, 1, 2, 3, 4].map((i) => `<i class="${i <= n ? 'on' : ''}"></i>`).join('')}</div>${inner}
  <div style="position:absolute;left:22px;right:22px;bottom:34px;display:flex;gap:10px"><div class="btn ghost" style="flex:1;margin:0">Share</div><div class="btn" style="flex:1;margin:0;background:#A797FF">Continue</div></div>`);
const recap1 = recap(0, `${orbit(10)}<div style="position:absolute;left:0;right:0;top:282px;text-align:center"><div style="font:400 16px AT;color:#C9C4DD">Your 2026 on Pulse</div><div style="font:600 66px/1 AD;letter-spacing:-.04em;margin:10px 0">142</div><div style="font:400 16px/1.4 AT;color:#C9C4DD">calls on 38 markets</div></div>`);
const recap2 = recap(1, `<div class="center"><img class="pipbig" style="width:240px;margin-top:70px" src="${P('celebrate')}"><div style="font:400 16px AT;color:#C9C4DD">Your calls were right</div><div style="font:600 72px/1 AD;letter-spacing:-.04em;margin:8px 0">68%</div><p>Best call: Fed holds in December, at 12% when you called it.</p></div>`);
const recap3 = recap(2, `<div class="center"><div style="margin-top:90px;width:100%;border-radius:26px;background:linear-gradient(160deg,#B9AEFF,#6F61D6);padding:22px;position:relative;text-align:left;color:#0B0B0D;height:400px">
  <div style="font:500 14px AT;opacity:.7">Pulse · 2026</div><div style="font:600 34px/1.05 AD;letter-spacing:-.03em;margin-top:10px">The politics caller</div>
  <div style="font:400 15px/1.4 AT;margin-top:8px;opacity:.8">Most of your calls were on politics. 71% of them were right.</div>
  <img src="${P('pointing')}" style="position:absolute;right:-20px;bottom:-30px;width:250px"></div><p style="margin-top:16px">Your card, ready to post.</p></div>`);

// ---- Pip across the app
const empty = (pose, title, text, btn, navOn) => ph(`<div class="center"><img class="pipbig" src="${P(pose)}"><h4>${title}</h4><p>${text}</p>${btn ? `<div class="btn">${btn}</div>` : ''}</div>`, navOn ? navBar(navOn) : '');
const welcome = ph(`<div class="center" style="height:100%;background:radial-gradient(80% 50% at 50% 30%,#2B2541,#0B0B0D 70%)"><img class="pipbig" style="width:300px;margin-top:110px" src="${P('hello')}"><h4 style="font-size:34px">Hi, I'm Pip.</h4><p>I'll show you what the world thinks will happen, in real money odds.</p><div class="btn" style="position:absolute;left:24px;right:24px;bottom:40px">Get started</div></div>`);
const filled = ph(`<div style="position:absolute;inset:0;background:#0B0B0D;opacity:.6"></div><div class="sheet"><div class="center"><img style="width:210px;margin-top:-80px" src="${P('celebrate')}"><h4>Order filled</h4><p>11.4 Yes shares at 88¢ on Fed Decision in January. Pays $11.40 if right.</p><div class="btn" style="width:100%">Done</div></div></div>`);
const resting = ph(`<div style="position:absolute;inset:0;background:#0B0B0D;opacity:.6"></div><div class="sheet"><div class="center"><img style="width:210px;margin-top:-80px" src="${P('waiting')}"><h4>Order placed</h4><p>Waiting for a seller at 45¢. Pip will tap you when it fills.</p><div class="btn" style="width:100%">Done</div></div></div>`);
const toast = ph(`<div class="pad" style="margin-top:56px"><div class="h3">Portfolio</div><div style="font:600 44px AD;margin-top:8px;letter-spacing:-.03em">$26.61</div>${homeRows}</div><div class="toast"><img src="${P('jumping')}">Your 45¢ order filled · Bitcoin $100k</div>`, navBar('Portfolio'));

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
<div class="head"><div class="k">Pip in Pulse · preview, not built yet</div><h1>What changes when Pip moves in</h1>
<p>Four additions. Today's call on Home, Goals and stickers, a yearly recap, and Pip in the moments that used to be empty. Markets are live from Polymarket; streaks, goals and recap numbers are examples.</p></div>

<div class="sec"><h2>1 · Today's call<span>one free call a day, no money</span></h2><div class="row">
${cell(homeWith('open'), 'Home: today\'s call', 'A real open market, the same one for everyone today. Pip holds the card.')}
${cell(homeWith('made'), 'After you call', 'Pip cheers and the streak ticks up. Nothing is bought.')}
${cell(homeWith('right'), 'When it resolves', 'Right or wrong, shown on the card the next time you open Pulse.')}
</div></div>

<div class="sec"><h2>2 · Goals and stickers<span>Account → Goals</span></h2><div class="row">
${cell(goalsPage, 'Goals', 'Calls, streaks, being right and learning. Never deposits or volume.')}
${cell(stickerPage, 'Sticker collection', 'Each goal unlocks a Pip sticker. Locked ones are shadows.')}
${cell(unlockPage, 'A goal reached', 'Hold to unlock: the button fills with a rising haptic, then Pip pops out.')}
</div></div>

<div class="sec"><h2>3 · Your year on Pulse<span>a story you can share, from your own calls and trades</span></h2><div class="row">
${cell(recap1, 'Opening', 'The markets you called orbit the number.')}
${cell(recap2, 'How often you were right', 'Your best call, and the price when you made it.')}
${cell(recap3, 'Your card', 'Your top category as a shareable card. No made-up "top 1%".')}
</div></div>

<div class="sec"><h2>4 · Pip across the app<span>replaces the plain mark in every empty, error and result screen</span></h2><div class="row">
${cell(welcome, 'Onboarding welcome', 'Pip says hi on the first screen.')}
${cell(empty('sleeping', 'No starred markets yet', 'Tap the star on any market to keep it here.', 'Explore markets', 'Home'), 'Empty watchlist', 'Pip naps until there\'s something to watch.')}
${cell(empty('thinking', 'Nothing for “fed rats”', 'Check the spelling, or try a broader word.', '', 'Search'), 'No search results', 'Pip thinks with you.')}
${cell(empty('oops', 'Polymarket isn\'t responding', 'Your money is safe. Try again in a moment.', 'Try again', ''), 'Errors', 'Calm, never alarming.')}
${cell(filled, 'Order filled', 'Pip celebrates the fill.')}
${cell(resting, 'Order waiting', 'Pip holds the stopwatch.')}
</div><div class="row">
${cell(toast, 'Fill while you\'re elsewhere', 'A small Pip toast and a light tap.')}
${cell(empty('peeking', 'Refreshing…', 'Pull down and Pip peeks in while prices load.', '', 'Home'), 'Pull to refresh', 'Pip peeks over the top edge.')}
${cell(empty('reading', 'How Pulse works', 'Prices are chances. 62¢ means a 62% chance.', 'Got it', ''), 'Learning', 'Pip reads along in the lesson.')}
</div></div>
</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2560, height: 1200 } });
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  fs.mkdirSync(OUT, { recursive: true });
  await page.screenshot({ path: path.join(OUT, 'pip-app-preview.png'), fullPage: true });
  await browser.close();
  console.log('ok');
})();
