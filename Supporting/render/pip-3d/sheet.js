// Pip's character sheet: hero, sitting, stickers, crowd, banner, app icons,
// and three phone moments (today's call, a sticker unlocked, the recap).
//   PIP=<dir with all/ and close/ renders> OUT=<dir> node sheet.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const PIP = process.env.PIP || path.join(__dirname, 'out');
const OUT = process.env.OUT || path.join(__dirname, '..', '..', '..', 'docs', 'design', 'brand');
const SCALE = +(process.env.SCALE || 1);
const img = (rel) => 'data:image/png;base64,' + fs.readFileSync(path.join(PIP, rel)).toString('base64');
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, '..', 'fonts', f)).toString('base64');
const P = (name) => img(`all/${name}.png`);

const poses = ['hello', 'thinking', 'celebrate', 'oops', 'sleeping', 'reading', 'pointing', 'watching',
  'jumping', 'shrug', 'heart', 'waiting', 'trophy', 'call', 'sitting', 'idle'];

const css = `
@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AT;font-weight:600;src:url(${font('AlloText-SemiBold.woff2')})}
@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}
@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}
body{width:2400px;background:#E9E7EF;font-family:AT;-webkit-font-smoothing:antialiased;padding:40px}
.grid{display:grid;grid-template-columns:1.45fr 1fr;gap:28px}
.tile{border-radius:34px;overflow:hidden;position:relative;background:#F6F5F9}
.t1{height:640px;background:radial-gradient(120% 120% at 30% 10%,#CFC6FF 0%,#8E80E6 38%,#2A2438 85%)}
.t1 img{position:absolute;left:50%;bottom:-210px;width:900px;transform:translateX(-50%)}
.bubble{position:absolute;right:120px;top:90px;background:#fff;color:#111;font:600 40px AD;padding:18px 34px;border-radius:40px;letter-spacing:-.02em;box-shadow:0 12px 40px rgba(0,0,0,.18)}
.bubble:after{content:"";position:absolute;left:30px;bottom:-14px;border:16px solid transparent;border-top-color:#fff;border-bottom:0}
.t2{height:640px;background:linear-gradient(180deg,#F4F3F8,#E4E1EE)}
.t2 img{position:absolute;left:50%;bottom:10px;width:640px;transform:translateX(-50%)}
.t3{height:620px;background:linear-gradient(160deg,#B9AEFF,#6F61D6);padding:46px}
.card{background:#fff;border-radius:30px;height:100%;padding:34px 36px;box-shadow:0 20px 60px rgba(30,20,80,.25)}
.card h3{font:600 30px AD;color:#111;display:flex;justify-content:space-between;letter-spacing:-.02em}
.card h3 span{color:#9A96A6;font:500 24px AT}
.stickers{display:grid;grid-template-columns:repeat(8,1fr);gap:4px;margin-top:22px}
.stickers img{width:100%;aspect-ratio:1;object-fit:contain;transform:scale(1.35)}
.t4{height:620px;background:#FBFAFD}
.t4 h2{position:absolute;left:0;right:0;top:46px;text-align:center;font:600 170px/1 AD;letter-spacing:-.05em;color:#121115}
.crowd img{position:absolute}
.t5{height:600px;background:#F6F5F9}
.t5 h2{position:absolute;left:0;right:0;top:58px;text-align:center;font:500 62px AD;letter-spacing:-.03em;color:#121115}
.t5 img{position:absolute;bottom:-150px}
.t6{height:600px;display:flex;align-items:center;justify-content:center;gap:56px;background:#F6F5F9}
.icon{width:290px;height:290px;border-radius:66px;overflow:hidden;position:relative;box-shadow:0 24px 50px rgba(40,30,90,.25)}
.icon img{position:absolute;left:50%;transform:translateX(-50%)}
.ic1{background:radial-gradient(90% 90% at 50% 20%,#D8D0FF,#8576E4)}
.ic1 img{width:430px;bottom:-120px}
.ic2{background:radial-gradient(90% 90% at 50% 20%,#4A4458,#17151D)}
.ic2 img{width:330px;bottom:-30px}
.label{position:absolute;left:34px;bottom:28px;font:500 22px AT;color:rgba(18,17,21,.55)}
.dark .label{color:rgba(255,255,255,.6)}
.phones{display:grid;grid-template-columns:repeat(3,1fr);gap:28px;margin-top:28px}
.ph{height:1180px;border-radius:34px;background:#F6F5F9;display:flex;align-items:center;justify-content:center;position:relative}
.screen{width:560px;height:1080px;border-radius:64px;background:#0B0B0D;position:relative;overflow:hidden;box-shadow:0 30px 80px rgba(20,15,50,.35);color:#F4F4F6}
.sb{display:flex;justify-content:space-between;padding:26px 44px 0;font:600 22px AT}
.cap{position:absolute;left:0;right:0;bottom:-58px;text-align:center;font:500 24px AT;color:#6E6A7A}
/* today's call */
.home{padding:30px 30px}
.home .brand{display:flex;align-items:center;gap:12px;font:600 34px AD;letter-spacing:-.02em;margin-top:18px}
.home .brand i{width:30px;height:30px;border-radius:50%;background:linear-gradient(90deg,#A797FF 62%,#F4F4F6 62%)}
.sec{font:600 26px AD;margin:36px 0 4px;letter-spacing:-.01em}.sub{font:400 18px AT;color:#8E8E96}
.call{margin-top:18px;border-radius:30px;background:linear-gradient(180deg,#1E1B29,#141319);padding:26px;position:relative;overflow:hidden;border:1px solid rgba(255,255,255,.06)}
.call img{position:absolute;right:-30px;top:-34px;width:250px}
.call .k{font:500 18px AT;color:#A797FF}
.call .q{font:500 27px/1.25 AT;margin-top:12px;width:300px}
.call .p{font:600 64px/1 AD;margin-top:22px;letter-spacing:-.03em}.call .p span{font:400 20px AT;color:#8E8E96;margin-left:8px;letter-spacing:0}
.yn{display:flex;gap:12px;margin-top:22px}
.yn div{flex:1;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:center;font:600 24px AT}
.yes{background:rgba(61,220,132,.16);color:#57E39A}.no{background:rgba(255,107,107,.16);color:#FF8A8A}
.free{font:400 17px AT;color:#8E8E96;margin-top:14px;text-align:center}
.streak{display:flex;gap:10px;margin-top:22px;align-items:center}
.streak b{display:inline-block;width:34px;height:34px;border-radius:50%;background:#A797FF}
.streak b.off{background:#2A2833}
.streak span{font:500 19px AT;color:#C9C4DD;margin-left:6px}
.row{display:flex;align-items:center;gap:16px;padding:16px 0;border-bottom:1px dashed rgba(255,255,255,.08)}
.row .a{width:52px;height:52px;border-radius:14px;background:#2A2833}.row .t{flex:1;font:400 21px AT}.row .v{font:500 22px AT}
/* unlock */
.unlock{height:100%;background:radial-gradient(90% 60% at 50% 30%,#3A3159,#0B0B0D 75%);display:flex;flex-direction:column;align-items:center;padding:0 44px}
.unlock .ring{margin-top:96px;width:430px;height:430px;border-radius:50%;background:radial-gradient(circle,#A797FF55,transparent 65%);position:relative}
.unlock .ring img{position:absolute;left:50%;top:50%;width:520px;transform:translate(-50%,-48%)}
.chips{display:flex;gap:12px;margin-top:20px}.chips div{font:500 18px AT;color:#C9C4DD;background:rgba(255,255,255,.07);padding:10px 16px;border-radius:20px}
.unlock h4{font:600 46px AD;letter-spacing:-.03em;margin-top:26px;text-align:center}
.unlock p{font:400 21px/1.45 AT;color:#9C98AA;text-align:center;margin-top:12px}
.hold{margin-top:auto;margin-bottom:54px;width:100%;height:76px;border-radius:38px;background:#F4F4F6;color:#0B0B0D;display:flex;align-items:center;justify-content:center;font:600 24px AT;position:relative;overflow:hidden}
.hold:before{content:"";position:absolute;left:0;top:0;bottom:0;width:62%;background:#A797FF}
.hold span{position:relative}
/* recap */
.recap{height:100%;position:relative;background:#0B0B0D}
.bars{display:flex;gap:6px;padding:20px 30px 0}.bars i{flex:1;height:5px;border-radius:3px;background:rgba(255,255,255,.2)}.bars i.on{background:#F4F4F6}
.orbit img{position:absolute;border-radius:16px;object-fit:cover}
.recap .mid{position:absolute;left:0;right:0;top:390px;text-align:center;padding:0 110px}
.recap .mid .s{font:500 30px/1.35 AT;color:#C9C4DD}
.recap .mid .b{font:600 96px/1 AD;letter-spacing:-.04em;color:#F4F4F6;margin:14px 0}
.recap .btns{position:absolute;left:30px;right:30px;bottom:44px;display:flex;gap:14px}
.recap .btns div{flex:1;height:76px;border-radius:38px;display:flex;align-items:center;justify-content:center;font:600 24px AT}
.sh{background:rgba(255,255,255,.12)}.co{background:#A797FF;color:#0B0B0D}
`;

const stickers = poses.map((p) => `<img src="${P(p)}">`).join('');
const crowdSpots = [
  ['idle', -40, 300, 360], ['celebrate', 220, 330, 330], ['hello', 470, 290, 380], ['jumping', 760, 320, 330],
  ['heart', -10, 420, 300], ['sleeping', 300, 430, 300], ['oops', 560, 420, 320], ['shrug', 820, 430, 300],
];
const crowd = crowdSpots.map(([p, x, y, w]) => `<img src="${P(p)}" style="left:${x}px;top:${y}px;width:${w}px">`).join('');
// The market pictures that orbit the recap: whichever markets the person traded.
const live = process.env.DATA ? JSON.parse(fs.readFileSync(process.env.DATA, 'utf8')) : {};
const pics = [...(live.home || []), ...(live.nba || []), ...(live.live || [])].map((e) => e.image).filter(Boolean);
const orbitPics = Array.from({ length: 12 }, (_, i) => pics[i % Math.max(pics.length, 1)]).filter(Boolean);
const orbit = orbitPics.map((p, i) => {
  const a = (i / orbitPics.length) * Math.PI * 2 - Math.PI / 2;
  const r = 250 + (i % 2) * 22, s = 70 + (i % 3) * 12;
  const x = 280 + Math.cos(a) * r * 0.86 - s / 2, y = 500 + Math.sin(a) * r * 1.5 - s / 2;
  const op = 0.35 + ((Math.sin(a) + 1) / 2) * 0.65;
  return `<img src="${p}" style="left:${x}px;top:${y}px;width:${s}px;height:${s}px;background:#1E1B29;opacity:${op}">`;
}).join('');

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
<div class="grid">
  <div class="tile t1 dark"><img src="${img('close/hello.png')}"><div class="bubble">Pip</div><div class="label">Pip, the Pulse mascot</div></div>
  <div class="tile t2"><img src="${P('sitting')}"><div class="label">Made of the Pulse mark: 62% lilac</div></div>
  <div class="tile t3"><div class="card"><h3>Pip stickers <span>16 of 16</span></h3><div class="stickers">${stickers}</div></div></div>
  <div class="tile t4 crowd"><h2>Pip</h2>${crowd}</div>
  <div class="tile t5"><h2>A little more Pulse.</h2>
    <img src="${img('close/celebrate.png')}" style="left:-60px;width:600px">
    <img src="${img('close/idle.png')}" style="left:430px;width:640px;bottom:-190px">
    <img src="${img('close/hello.png')}" style="left:930px;width:600px"></div>
  <div class="tile t6"><div class="icon ic1"><img src="${img('close/idle.png')}"></div><div class="icon ic2"><img src="${P('jumping')}"></div><div class="label">App icon options</div></div>
</div>
<div class="phones">
  <div class="ph"><div class="screen"><div class="sb"><span>9:41</span><span>●●● ▮</span></div><div class="home">
    <div class="brand"><i></i>Pulse</div>
    <div class="sec">Today's call</div><div class="sub">Free · just your call</div>
    <div class="call"><img src="${P('call')}"><div class="k">Ends Fri, 3:00 PM</div>
      <div class="q">Will Bitcoin close above $100k on Friday?</div>
      <div class="p">62%<span>say Yes</span></div>
      <div class="yn"><div class="yes">Yes</div><div class="no">No</div></div>
      <div class="free">No money involved. See if you're right when it ends.</div>
      <div class="streak"><b></b><b></b><b></b><b></b><b class="off"></b><b class="off"></b><b class="off"></b><span>4-day streak</span></div>
    </div>
    <div class="sec">Live now</div>
    <div class="row"><div class="a"></div><div class="t">Nuggets 129 · Lakers 99</div><div class="v">94%</div></div>
    <div class="row"><div class="a"></div><div class="t">Arsenal 1 · Chelsea 0</div><div class="v">71%</div></div>
  </div></div><div class="cap">Home: a free daily call, Pip holds the card</div></div>

  <div class="ph"><div class="screen"><div class="unlock"><div class="sb" style="width:100%;padding:26px 0 0"><span>9:41</span><span>●●● ▮</span></div>
    <div class="ring"><img src="${P('trophy')}"></div>
    <div class="chips"><div>✓ 7-day streak</div><div>5 of 7 right</div></div>
    <h4>You earned a sticker</h4><p>Seven days of calls in a row.<br>Pip is joining your collection.</p>
    <div class="hold"><span>Hold to unlock</span></div>
  </div></div><div class="cap">A goal reached: hold to unlock the sticker</div></div>

  <div class="ph"><div class="screen"><div class="recap"><div class="bars"><i class="on"></i><i class="on"></i><i class="on"></i><i></i><i></i><i></i></div>
    <div class="orbit">${orbit}</div>
    <div class="mid"><div class="s">Your 2026 on Pulse</div><div class="b">68%</div><div class="s">of your calls were right.<br>Best call: Bitcoin above $100k</div></div>
    <div class="btns"><div class="sh">Share</div><div class="co">Continue</div></div>
  </div></div><div class="cap">Your year: a recap you can share</div></div>
</div>
</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2400, height: 1000 }, deviceScaleFactor: SCALE });
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  fs.mkdirSync(OUT, { recursive: true });
  await page.screenshot({ path: path.join(OUT, 'pip-sheet.png'), fullPage: true });
  await browser.close();
  console.log('ok');
})();
