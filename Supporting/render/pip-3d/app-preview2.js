// Pip in Pulse, round two: twelve screens drawn at full phone size with the
// quiet design's spacing and type, live market data and real Pip renders.
//   PIP=<dir with all/> DATA=<live data.json> OUT=<dir> node app-preview2.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const PIP = process.env.PIP;
const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || path.join(__dirname, '..', '..', '..', 'docs', 'design', 'logo');
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, '..', 'fonts', f)).toString('base64');
const P = (n) => 'data:image/png;base64,' + fs.readFileSync(path.join(PIP, 'all', `${n}.png`)).toString('base64');
const S = (n) => 'data:image/png;base64,' + fs.readFileSync(path.join(PIP, 'clean', `${n}.png`)).toString('base64');

const call = D.binary;
const pct = (p) => (p < 0.01 ? '<1' : p > 0.99 ? '>99' : Math.round(p * 100)) + '%';
const q = 'Will the US–Iran ceasefire hold through January 15?';
const home = D.home.filter((h) => h.image);
const fed = home.find((h) => /Fed/.test(h.title)) || home[0];
const hist = (Array.isArray(call.hist) ? call.hist : JSON.parse(call.hist)).slice(-60);

function spark(values, w, h, color) {
  const lo = Math.min(...values), hi = Math.max(...values), span = hi - lo || 1;
  const pts = values.map((v, i) => [(i / (values.length - 1)) * w, h - ((v - lo) / span) * (h - 6) - 3]);
  const d = pts.map((p, i) => (i ? 'L' : 'M') + p[0].toFixed(1) + ' ' + p[1].toFixed(1)).join(' ');
  const last = pts[pts.length - 1];
  return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><defs><linearGradient id="sg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${color}" stop-opacity=".28"/><stop offset="1" stop-color="${color}" stop-opacity="0"/></linearGradient></defs>
    <path d="${d} L${w} ${h} L0 ${h} Z" fill="url(#sg)"/><path d="${d}" fill="none" stroke="${color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>
    <circle cx="${last[0]}" cy="${last[1]}" r="4" fill="${color}"/><circle cx="${last[0]}" cy="${last[1]}" r="9" fill="${color}" opacity=".2"/></svg>`;
}

const icons = {
  signal: '<svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="#fff"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="#fff"/><rect x="10" y="3" width="3" height="9" rx="1" fill="#fff"/><rect x="15" y="0" width="3" height="12" rx="1" fill="#fff"/></svg>',
  wifi: '<svg width="16" height="12" viewBox="0 0 16 12"><path d="M8 11.5l2.2-2.3a3.1 3.1 0 0 0-4.4 0z" fill="#fff"/><path d="M3.6 7.1a6.2 6.2 0 0 1 8.8 0l-1.3 1.4a4.3 4.3 0 0 0-6.2 0z" fill="#fff"/><path d="M1.2 4.7a9.6 9.6 0 0 1 13.6 0l-1.3 1.3a7.7 7.7 0 0 0-11 0z" fill="#fff"/></svg>',
  battery: '<svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.5" stroke="#fff" stroke-opacity=".4" fill="none"/><rect x="2" y="2" width="20" height="9" rx="2" fill="#fff"/><rect x="25" y="4.5" width="1.6" height="4" rx=".8" fill="#fff" fill-opacity=".4"/></svg>',
  home: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"><path d="M4 10.5 12 4l8 6.5V20a1 1 0 0 1-1 1h-4.5v-6h-5v6H5a1 1 0 0 1-1-1z"/></svg>',
  case: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="7" width="18" height="13" rx="2.5"/><path d="M9 7V5.5A1.5 1.5 0 0 1 10.5 4h3A1.5 1.5 0 0 1 15 5.5V7"/></svg>',
  live: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="12" r="2"/><path d="M7.8 7.8a6 6 0 0 0 0 8.4M16.2 7.8a6 6 0 0 1 0 8.4M5 5a10 10 0 0 0 0 14M19 5a10 10 0 0 1 0 14"/></svg>',
  clock: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>',
  search: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/></svg>',
  check: '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="m5 12.5 4.5 4.5L19 7.5"/></svg>',
  lock: '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><rect x="5" y="11" width="14" height="10" rx="2.5"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/></svg>',
  share: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 15V3M7.5 7.5 12 3l4.5 4.5M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7"/></svg>',
  back: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 5-7 7 7 7"/></svg>',
};

const css = `
@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}
@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}
body{width:2280px;background:#ECEAF1;font-family:AT;-webkit-font-smoothing:antialiased;padding:96px 100px 110px;color:#F4F4F6}
.top{color:#141317;display:flex;justify-content:space-between;align-items:flex-end}
.top .k{font:500 18px AT;color:#6E5FD8}.top h1{font:600 64px/1 AD;letter-spacing:-.04em;margin-top:14px}
.top p{font:400 20px/1.55 AT;color:#6B6975;max-width:760px;text-align:right}
.band{margin-top:84px}
.band h2{color:#141317;font:600 32px AD;letter-spacing:-.025em}.band h2 span{color:#8C8996;font:400 19px AT;margin-left:14px;letter-spacing:0}
.row{display:flex;gap:56px;margin-top:34px}
.cell{width:430px}.cap{color:#141317;font:500 19px AT;margin-top:30px}.cap2{color:#7A7784;font:400 16px/1.5 AT;margin-top:4px}

.ph{width:430px;height:932px;border-radius:66px;background:#0B0B0D;position:relative;overflow:hidden;
  box-shadow:0 0 0 2px #4A4A50,0 0 0 11px #141416,0 0 0 12.5px #3A3A40,0 50px 90px -20px rgba(30,20,70,.45)}
.island{position:absolute;left:50%;top:11px;width:124px;height:36px;border-radius:20px;background:#000;transform:translateX(-50%);z-index:9}
.sb{position:absolute;left:0;right:0;top:0;height:54px;display:flex;justify-content:space-between;align-items:center;padding:4px 34px 0 46px;font:600 17px AT;z-index:8}
.sb .r{display:flex;gap:6px;align-items:center}
.glass{background:rgba(36,36,42,.52);backdrop-filter:blur(22px) saturate(170%);-webkit-backdrop-filter:blur(22px) saturate(170%);
  border:.5px solid rgba(255,255,255,.14);box-shadow:inset 0 1px 0 rgba(255,255,255,.07),0 10px 30px rgba(0,0,0,.35)}
.tab{position:absolute;left:20px;right:20px;bottom:26px;height:68px;border-radius:34px;display:flex;justify-content:space-around;align-items:center;z-index:7}
.tab div{display:flex;flex-direction:column;align-items:center;gap:3px;font:500 10.5px AT;color:#8E8C96;width:64px}
.tab div.on{color:#F4F4F6}.tab div.on:before{content:"";position:absolute}
.tabsel{position:absolute;width:76px;height:56px;border-radius:28px;background:rgba(255,255,255,.1)}
.home-ind{position:absolute;left:50%;bottom:9px;width:140px;height:5px;border-radius:3px;background:rgba(255,255,255,.85);transform:translateX(-50%);z-index:9}

.page{position:absolute;inset:0;padding:62px 20px 0}
.hdr{display:flex;justify-content:space-between;align-items:center;height:44px}
.brand{display:flex;align-items:center;gap:9px;font:600 24px AD;letter-spacing:-.025em}
.brand i{width:24px;height:24px;border-radius:50%;background:linear-gradient(90deg,#A797FF 62%,#F4F4F6 62%)}
.pill{height:36px;border-radius:18px;padding:0 14px;display:flex;align-items:center;gap:8px;font:500 15px AT}
.date{font:400 14px AT;color:#8E8C96;margin-top:14px}
.sec{display:flex;justify-content:space-between;align-items:baseline;margin-top:28px}
.sec b{font:500 20px AD;letter-spacing:-.01em}.sec span{font:400 14px AT;color:#8E8C96}
.mrow{display:flex;align-items:center;gap:13px;padding:13px 0;border-bottom:.5px solid rgba(255,255,255,.07)}
.mrow img{width:44px;height:44px;border-radius:12px;object-fit:cover}
.mrow .t{flex:1;min-width:0}.mrow .t div{font:400 16px/1.3 AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.mrow .t span{font:400 13px AT;color:#8E8C96}
.mrow .v{text-align:right;font:500 17px AT}.mrow .v span{display:block;font:400 13px AT;color:#57E39A}.mrow .v span.dn{color:#FF8A8A}

.call{position:relative;margin-top:104px;border-radius:30px;padding:22px 20px 18px;
  background:radial-gradient(120% 80% at 85% 0%,rgba(167,151,255,.30),transparent 55%),linear-gradient(170deg,#211D33 0%,#151419 70%);
  border:.5px solid rgba(167,151,255,.28);box-shadow:inset 0 1px 0 rgba(255,255,255,.06)}
.call .pip{position:absolute;right:4px;top:-119px;width:214px;z-index:3;filter:drop-shadow(0 18px 22px rgba(0,0,0,.45))}
.call .lbl{display:flex;align-items:center;gap:8px;font:500 13px AT;color:#C4B9FF}
.call .lbl i{width:7px;height:7px;border-radius:50%;background:#A797FF;box-shadow:0 0 0 4px rgba(167,151,255,.18)}
.call .qq{font:500 23px/1.22 AD;letter-spacing:-.02em;margin-top:12px;max-width:236px}
.call .meta{display:flex;align-items:center;gap:8px;margin-top:10px;font:400 13px AT;color:#9A98A3}
.call .meta img{width:20px;height:20px;border-radius:6px;object-fit:cover}
.price{display:flex;justify-content:space-between;align-items:flex-end;margin-top:18px}
.price .n{font:600 52px/0.9 AD;letter-spacing:-.045em}.price .n span{font:400 14px AT;color:#9A98A3;letter-spacing:0;margin-left:6px}
.yn{display:flex;gap:10px;margin-top:18px}
.yn div{flex:1;height:54px;border-radius:27px;display:flex;align-items:center;justify-content:center;gap:9px;font:500 17px AT;background:rgba(255,255,255,.07);border:.5px solid rgba(255,255,255,.1)}
.yn i{width:9px;height:9px;border-radius:50%}
.free{display:flex;justify-content:space-between;align-items:center;margin-top:16px;padding-top:14px;border-top:.5px solid rgba(255,255,255,.08)}
.week{display:flex;gap:9px}.week div{display:flex;flex-direction:column;align-items:center;gap:5px;font:500 10px AT;color:#6B6975}
.week b{width:20px;height:20px;border-radius:50%;background:#2A2833;display:flex;align-items:center;justify-content:center;color:#0B0B0D}
.week b.on{background:#A797FF}.week b.today{background:transparent;box-shadow:inset 0 0 0 2px #A797FF}
.free .s{font:500 13px AT;color:#C4B9FF;text-align:right}.free .s span{display:block;font:400 12px AT;color:#7C7A86;margin-top:2px}

.chip{display:inline-flex;align-items:center;gap:7px;height:30px;padding:0 12px;border-radius:15px;font:500 13px AT}
.crowd{margin-top:18px}.crowd .bar{height:10px;border-radius:5px;background:#FF6B6B33;position:relative;overflow:visible}
.crowd .bar b{position:absolute;left:0;top:0;bottom:0;border-radius:5px;background:#3DDC84}
.crowd .lab{display:flex;justify-content:space-between;font:400 13px AT;color:#9A98A3;margin-top:8px}
.you{position:absolute;top:-30px;transform:translateX(-50%);font:500 11px AT;color:#0B0B0D;background:#F4F4F6;padding:3px 8px;border-radius:9px}
.you:after{content:"";position:absolute;left:50%;bottom:-4px;border:4px solid transparent;border-top-color:#F4F4F6;border-bottom:0;transform:translateX(-50%)}

.spot{position:absolute;left:50%;transform:translateX(-50%);border-radius:50%}
.btn{height:56px;border-radius:28px;display:flex;align-items:center;justify-content:center;gap:9px;font:500 17px AT}
.btn.w{background:#F4F4F6;color:#0B0B0D}.btn.l{background:#A797FF;color:#0B0B0D}.btn.g{background:rgba(255,255,255,.09);color:#F4F4F6;border:.5px solid rgba(255,255,255,.1)}
.shadow{position:absolute;left:50%;transform:translateX(-50%);height:26px;border-radius:50%;background:radial-gradient(closest-side,rgba(0,0,0,.6),transparent)}

.ring{width:48px;height:48px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center}
.ring>div{width:38px;height:38px;border-radius:50%;background:#0B0B0D;display:flex;align-items:center;justify-content:center;font:500 12px AT;color:#C4B9FF}
.goal{display:flex;align-items:center;gap:14px;padding:12px 0;border-bottom:.5px solid rgba(255,255,255,.07)}
.goal .t{flex:1}.goal .t div{font:500 16px AT}.goal .t span{font:400 13px AT;color:#8E8C96}
.goal .rw{width:52px;height:52px;border-radius:15px;background:radial-gradient(circle,rgba(167,151,255,.14),#17161C 70%);display:flex;align-items:center;justify-content:center;overflow:hidden;position:relative}
.goal .rw img{width:62px;max-width:none}
.goal .rw.off img{filter:brightness(0) invert(1);opacity:.08}
.goal .rw.off:after{content:"";position:absolute;inset:0}
.stat{flex:1;border-radius:20px;background:#151419;border:.5px solid rgba(255,255,255,.07);padding:13px 14px}
.stat b{display:block;font:600 24px AD;letter-spacing:-.02em}.stat span{font:400 12px AT;color:#8E8C96}

.album{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px;margin-top:20px}
.album .s{aspect-ratio:.82;border-radius:22px;position:relative;overflow:hidden;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;padding-bottom:10px;background:radial-gradient(80% 60% at 50% 38%,rgba(167,151,255,.16),#141318 75%);border:.5px solid rgba(255,255,255,.06)}
.album .s img{position:absolute;left:50%;top:44%;width:116%;transform:translate(-50%,-50%) rotate(var(--r,0deg));max-width:none}
.album .s span{position:relative;font:500 12px AT;color:#C9C4DD}
.album .s.off{background:#141318!important;border:.5px dashed rgba(255,255,255,.1)}
.album .s.off img{filter:brightness(0) invert(1);opacity:.07}
.album .s.off span{color:#6B6975;display:flex;gap:5px;align-items:center}
.album .s.new{box-shadow:0 0 0 2px #A797FF}

.bars{position:absolute;left:16px;right:16px;top:58px;display:flex;gap:5px;z-index:6}.bars i{flex:1;height:3px;border-radius:2px;background:rgba(255,255,255,.28)}.bars i.on{background:#fff}
.sheet{position:absolute;left:8px;right:8px;bottom:8px;border-radius:52px;background:#16151A;border:.5px solid rgba(255,255,255,.08);padding:0 24px 30px}
.grab{width:38px;height:5px;border-radius:3px;background:rgba(255,255,255,.22);margin:10px auto 0}
.cut{filter:drop-shadow(2.5px 0 0 #fff) drop-shadow(-2.5px 0 0 #fff) drop-shadow(0 2.5px 0 #fff) drop-shadow(0 -2.5px 0 #fff) drop-shadow(0 10px 14px rgba(0,0,0,.5))}
.floor{position:absolute;left:50%;transform:translateX(-50%);border-radius:50%;background:radial-gradient(closest-side,rgba(167,151,255,.34),rgba(167,151,255,.08) 60%,transparent)}
.kv{display:flex;justify-content:space-between;padding:12px 0;border-bottom:.5px dashed rgba(255,255,255,.1);font:400 15px AT;color:#9A98A3}.kv b{font-weight:500;color:#F4F4F6}
`;

const frame = (inner, opts = {}) => `<div class="ph"><div class="island"></div>
  <div class="sb"><span>9:41</span><span class="r">${icons.signal}${icons.wifi}${icons.battery}</span></div>
  ${inner}${opts.tab ? tabBar(opts.tab) : ''}<div class="home-ind"></div></div>`;
const tabBar = (on) => `<div class="tab glass">${[['Home', 'home'], ['Portfolio', 'case'], ['Live', 'live'], ['Activity', 'clock'], ['Search', 'search']].map(([t, i]) =>
  `<div class="${t === on ? 'on' : ''}" style="position:relative">${t === on ? '<span class="tabsel" style="left:-6px;top:-8px"></span>' : ''}<span style="position:relative">${icons[i]}</span><span style="position:relative">${t}</span></div>`).join('')}</div>`;
const cell = (ph, cap, cap2) => `<div class="cell">${ph}<div class="cap">${cap}</div><div class="cap2">${cap2}</div></div>`;
const week = (done, today) => `<div class="week">${['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((d, i) =>
  `<div><b class="${i < done ? 'on' : i === today ? 'today' : ''}">${i < done ? icons.check : ''}</b>${d}</div>`).join('')}</div>`;
const oneRow = (h) => `<div class="mrow" style="border:0"><img src="${h.image}"><div class="t"><div>${h.title}</div><span>${h.lead || ''}</span></div><div class="v">${pct(h.p)}</div></div>`;
const trending = home.filter((h) => h !== fed).slice(0, 3).map((h, i) => `<div class="mrow"><img src="${h.image}"><div class="t"><div>${h.title}</div><span>${h.lead || ''}</span></div>
  <div class="v">${pct(h.p)}<span class="${i === 1 ? 'dn' : ''}">${i === 1 ? '▼ 2' : '▲ ' + (3 + i * 2)}</span></div></div>`).join('');

// 1 · Home with today's call, open
const homeCall = (state) => {
  let body;
  if (state === 'open') {
    body = `<div class="price"><div class="n">${pct(call.p)}<span>chance of Yes</span></div>${spark(hist, 120, 46, '#A797FF')}</div>
      <div class="yn"><div><i style="background:#3DDC84"></i>Yes</div><div><i style="background:#FF6B6B"></i>No</div></div>
      <div class="free">${week(4, 4)}<div class="s">4-day streak<span>Free · no money</span></div></div>`;
  } else {
    const at = Math.round(call.p * 100);
    body = `<div style="display:flex;align-items:center;gap:10px;margin-top:18px"><span class="chip" style="background:#3DDC84;color:#0B0B0D">${icons.check}You said Yes</span><span style="font:400 13px AT;color:#9A98A3">at ${at}%</span></div>
      <div class="crowd" style="margin-top:42px"><div class="bar"><b style="width:${at}%"></b><span class="you" style="left:${at / 2}%">You</span></div>
      <div class="lab"><span>Yes ${at}%</span><span>No ${100 - at}%</span></div></div>
      <div class="free">${week(5, 5)}<div class="s">5-day streak<span>Resolves Jan 15</span></div></div>`;
  }
  const pose = state === 'open' ? 'perch' : 'celebrate';
  const conf = state === 'open' ? '' : '';
  return frame(`<div class="page">
    <div class="hdr"><div class="brand"><i></i>Pulse</div><div class="pill glass">$26.61</div></div>
    <div class="call">${state === 'open' ? '<div style="position:absolute;right:62px;top:-6px;width:110px;height:14px;border-radius:50%;background:radial-gradient(closest-side,rgba(0,0,0,.55),transparent);z-index:2"></div>' : ''}<img class="pip" src="${state === 'open' ? S(pose) : P(pose)}">${conf}
      <div class="lbl"><i></i>${state === 'open' ? "Today's call" : 'Called · see you Jan 15'}</div>
      <div class="qq">${q}</div>
      <div class="meta"><img src="${call.image}">$95K traded · ends Jan 15</div>${body}</div>
    <div class="sec"><b>Trending</b><span>See all</span></div>${trending}</div>`, { tab: 'Home' });
};

// 3 · Resolved: you called it
const resolved = frame(`<div class="page" style="padding:0;background:radial-gradient(70% 42% at 50% 30%,rgba(167,151,255,.34),transparent 70%),#0B0B0D">
  <div class="floor" style="top:380px;width:330px;height:90px"></div><div class="shadow" style="top:418px;width:200px"></div>
  <img src="${P('trophy')}" style="position:absolute;left:50%;top:70px;width:420px;transform:translateX(-50%)">
  <div style="position:absolute;left:0;right:0;top:470px;text-align:center;padding:0 30px">
    <div style="font:500 14px AT;color:#C4B9FF">Resolved Yes · Jan 15</div>
    <div style="font:600 44px/1.05 AD;letter-spacing:-.035em;margin-top:10px">You called it.</div>
    <div style="font:400 16px/1.5 AT;color:#9A98A3;margin-top:10px">You said Yes when only ${pct(call.p)} of the crowd did.</div></div>
  <div style="position:absolute;left:20px;right:20px;top:650px;border-radius:24px;background:#151419;border:.5px solid rgba(255,255,255,.08);padding:14px 16px;display:flex;gap:12px;align-items:center">
    <img src="${call.image}" style="width:44px;height:44px;border-radius:12px;object-fit:cover"><div style="flex:1"><div style="font:400 15px/1.3 AT">${q}</div></div></div>
  <div style="position:absolute;left:20px;right:20px;top:740px;display:flex;gap:10px"><div class="stat"><b>8 of 11</b><span>calls right</span></div><div class="stat"><b>+1</b><span>to 5 calls right goal</span></div></div>
  <div class="btn w" style="position:absolute;left:20px;right:20px;bottom:42px">Next call tomorrow</div></div>`);

// 4 · Goals
const goals = [
  ['call', 'Make 3 daily calls', 'Done', 1], ['trophy', '7-day streak', '5 of 7 days', 5 / 7],
  ['celebrate', '5 calls right', '3 of 5', 0.6], ['starry', 'Star 3 markets', '1 of 3', 1 / 3],
  ['reading', 'Learn how prices work', 'Done', 1],
];
const ring = (f) => `<div class="ring" style="background:conic-gradient(#A797FF ${f * 360}deg,#26242E 0)"><div>${f >= 1 ? `<span style="color:#A797FF">${icons.check}</span>` : Math.round(f * 100) + '%'}</div></div>`;
const goalsPage = frame(`<div class="page" style="background:radial-gradient(90% 34% at 50% 8%,rgba(167,151,255,.25),transparent 70%),#0B0B0D">
  <div class="hdr"><div class="pill glass" style="width:36px;padding:0;justify-content:center">${icons.back}</div><div style="font:500 17px AT">Goals</div><div style="width:36px"></div></div>
  <div style="position:relative;height:250px">
    <div style="position:absolute;left:0;right:0;top:92px;text-align:center;font:600 132px/1 AD;letter-spacing:-.06em;color:#F4F4F6">5</div>
    <img src="${P('idle')}" style="position:absolute;left:50%;top:-66px;width:214px;transform:translateX(-50%)">
  </div>
  <div style="text-align:center;font:400 16px AT;color:#9A98A3;margin-top:-6px">day streak · keep it going</div>
  <div style="display:flex;gap:10px;margin-top:22px"><div class="stat"><b>7/10</b><span>calls right</span></div><div class="stat"><b>9/16</b><span>stickers</span></div><div class="stat"><b>12</b><span>best streak</span></div></div>
  <div class="sec" style="margin-top:22px"><b>This week</b><span>2 left</span></div>
  ${goals.map(([p, t, s, f]) => `<div class="goal">${ring(f)}<div class="t"><div>${t}</div><span>${s}</span></div><div class="rw ${f >= 1 ? '' : 'off'}"><img class="${f >= 1 ? 'cut' : ''}" src="${S(p)}" style="${f >= 1 ? 'transform:rotate(-6deg)' : ''}"></div></div>`).join('')}
</div>`);

// 5 · Sticker album
const tints = ['#8F80F0', '#6E5FD8', '#B5A8FF', '#7C6BE6', '#9A8CF6', '#5B4DC4', '#A797FF', '#8274E8', '#6A5BD4'];
const album = [['hello', 'Hello'], ['call', 'First call'], ['celebrate', 'Right!'], ['reading', 'Learner'], ['watching', 'Watcher'], ['trophy', '7 days'],
  ['heart', 'Thanks'], ['starry', 'Starred'], ['jumping', 'Big win'], ['thinking', '10 calls'], ['sleeping', '30 days'], ['waiting', 'Patient']];
const albumPage = frame(`<div class="page">
  <div class="hdr"><div class="pill glass" style="width:36px;padding:0;justify-content:center">${icons.back}</div><div style="font:500 17px AT">Stickers</div><div class="pill glass" style="width:36px;padding:0;justify-content:center">${icons.share}</div></div>
  <div style="font:600 34px AD;letter-spacing:-.03em;margin-top:18px">9 of 16</div><div style="font:400 15px AT;color:#9A98A3;margin-top:4px">Tap one to share it. Earn the rest with calls and goals.</div>
  <div class="album">${album.map(([p, n], i) => i < 9
    ? `<div class="s ${i === 5 ? 'new' : ''}"><img class="cut" style="--r:${[-5, 4, -3, 5, -4, 3, -5, 4, -2][i]}deg" src="${S(p)}"><span>${n}</span></div>`
    : `<div class="s off"><img src="${S(p)}"><span>${icons.lock}${n}</span></div>`).join('')}</div>
</div>`);

// 6 · Unlock
const rays = Array.from({ length: 14 }, (_, i) => `<div style="position:absolute;left:50%;top:300px;width:3px;height:300px;transform-origin:50% 0;transform:rotate(${i * (360 / 14)}deg);background:linear-gradient(rgba(196,185,255,.22),transparent)"></div>`).join('');
const unlock = frame(`<div class="page" style="padding:0;background:radial-gradient(65% 40% at 50% 32%,#3B3266,#0B0B0D 75%)">${rays}
  <div style="position:absolute;left:50%;top:150px;width:300px;height:300px;border-radius:50%;transform:translateX(-50%);background:radial-gradient(circle at 50% 35%,rgba(255,255,255,.18),rgba(167,151,255,.12) 45%,rgba(167,151,255,.04) 70%);border:.5px solid rgba(255,255,255,.2);box-shadow:inset 0 2px 0 rgba(255,255,255,.12),0 30px 60px rgba(0,0,0,.4)"></div>
  <img class="cut" src="${S('trophy')}" style="position:absolute;left:50%;top:130px;width:300px;transform:translateX(-50%) rotate(-6deg)">
  <div style="position:absolute;left:0;right:0;top:500px;text-align:center;padding:0 34px">
    <span class="chip" style="background:rgba(167,151,255,.16);color:#C4B9FF">New sticker · 10 of 16</span>
    <div style="font:600 40px/1.05 AD;letter-spacing:-.035em;margin-top:16px">7 days in a row</div>
    <div style="font:400 16px/1.5 AT;color:#9A98A3;margin-top:10px">You made a call every day this week. This one's yours.</div></div>
  <div style="position:absolute;left:20px;right:20px;bottom:42px;height:60px;border-radius:30px;background:rgba(255,255,255,.08);overflow:hidden;border:.5px solid rgba(255,255,255,.12)">
    <div style="position:absolute;left:0;top:0;bottom:0;width:64%;background:linear-gradient(90deg,#8E80F0,#A797FF);border-radius:30px"></div>
    <div style="position:relative;height:100%;display:flex;align-items:center;justify-content:center;font:500 17px AT;color:#fff">Keep holding…</div></div></div>`);

// 7-9 · Recap
const orbit = home.concat(home).slice(0, 12).map((h, i) => {
  const a = (i / 12) * Math.PI * 2 - Math.PI / 2, depth = (Math.sin(a) + 1) / 2;
  const s = 44 + depth * 30, x = 215 + Math.cos(a) * 160, y = 392 + Math.sin(a) * 212;
  return `<img src="${h.image}" style="position:absolute;left:${x - s / 2}px;top:${y - s / 2}px;width:${s}px;height:${s}px;border-radius:${s * 0.28}px;object-fit:cover;opacity:${0.4 + depth * 0.6};box-shadow:0 10px 24px rgba(0,0,0,.4);z-index:${Math.round(depth * 10)}">`;
}).join('');
const recapBtns = `<div style="position:absolute;left:20px;right:20px;bottom:42px;display:flex;gap:10px;z-index:20"><div class="btn g" style="flex:1">${icons.share}Share</div><div class="btn w" style="flex:1">Continue</div></div>`;
const recap1 = frame(`<div class="page" style="padding:0;background:radial-gradient(80% 60% at 50% 40%,#4B3F8F,#16132A 70%,#0B0B0D)">
  <div class="bars">${[1, 0, 0, 0, 0].map((o) => `<i class="${o ? 'on' : ''}"></i>`).join('')}</div>${orbit}
  <div style="position:absolute;left:0;right:0;top:300px;text-align:center;z-index:5">
    <div style="font:500 15px AT;color:#C4B9FF">Your year on Pulse</div>
    <div style="font:600 120px/1 AD;letter-spacing:-.06em;margin-top:6px">2026</div>
    <div style="font:400 16px AT;color:#C9C4DD;margin-top:8px">142 calls · 38 markets</div></div>
  <img src="${P('hello')}" style="position:absolute;left:50%;bottom:84px;width:150px;transform:translateX(-50%);z-index:12">
  <div style="position:absolute;left:0;right:0;bottom:52px;text-align:center;font:400 14px AT;color:#9A98A3">Tap to begin</div></div>`);
const recap2 = frame(`<div class="page" style="padding:0;background:radial-gradient(70% 40% at 50% 26%,rgba(61,220,132,.22),transparent 70%),#0B0B0D">
  <div class="bars">${[1, 1, 0, 0, 0].map((o) => `<i class="${o ? 'on' : ''}"></i>`).join('')}</div>
  <img src="${P('celebrate')}" style="position:absolute;left:50%;top:70px;width:340px;transform:translateX(-50%)">
  <div style="position:absolute;left:0;right:0;top:400px;text-align:center">
    <div style="font:500 15px AT;color:#9A98A3">You were right</div>
    <div style="font:600 112px/1 AD;letter-spacing:-.06em;margin-top:4px;color:#57E39A">68%</div>
    <div style="font:400 16px AT;color:#9A98A3;margin-top:6px">of the time. The crowd's favourite won 61%.</div></div>
  <div style="position:absolute;left:20px;right:20px;top:620px;border-radius:24px;background:#151419;border:.5px solid rgba(255,255,255,.08);padding:16px">
    <div style="font:500 13px AT;color:#C4B9FF">Best call</div>
    <div style="display:flex;gap:12px;align-items:center;margin-top:10px"><img src="${fed.image}" style="width:44px;height:44px;border-radius:12px;object-fit:cover">
    <div style="flex:1;font:400 15px/1.3 AT">Fed holds rates in December</div><div style="text-align:right;font:500 17px AT">12%<span style="display:block;font:400 12px AT;color:#9A98A3">when you called</span></div></div></div>
  ${recapBtns}</div>`);
const recap3 = frame(`<div class="page" style="padding:0;background:#0B0B0D">
  <div class="bars">${[1, 1, 1, 0, 0].map((o) => `<i class="${o ? 'on' : ''}"></i>`).join('')}</div>
  <div style="position:absolute;left:30px;right:30px;top:110px;height:560px;border-radius:36px;overflow:hidden;background:radial-gradient(120% 70% at 20% 0%,#D3CAFF,#8F80F0 45%,#4A3DA8 100%);box-shadow:0 30px 60px rgba(0,0,0,.5);color:#0E0C1A;padding:28px 26px">
    <div style="display:flex;justify-content:space-between;font:500 14px AT;opacity:.65"><span>Pulse · 2026</span><span>@alex</span></div>
    <div style="font:600 46px/1 AD;letter-spacing:-.04em;margin-top:26px">The politics<br>caller</div>
    <div style="font:400 16px/1.45 AT;margin-top:14px;opacity:.75;max-width:240px">Most of your calls were on politics, and 71% of them were right.</div>
    <div style="display:flex;gap:8px;margin-top:18px"><span class="chip" style="background:rgba(14,12,26,.12)">142 calls</span><span class="chip" style="background:rgba(14,12,26,.12)">12-day best streak</span></div>
    <img src="${P('pointing')}" style="position:absolute;right:-60px;bottom:-60px;width:380px"></div>
  <div style="position:absolute;left:0;right:0;top:700px;text-align:center;font:400 15px AT;color:#9A98A3">Your card, ready for stories.</div>
  ${recapBtns}</div>`);

// 10-12 · Pip around the app
const welcomeImg = home[0].image;
const welcome = frame(`<div class="page" style="padding:0;background:#0B0B0D">
  <img src="${welcomeImg}" style="position:absolute;left:-40%;top:-10%;width:180%;height:70%;object-fit:cover;filter:blur(60px) saturate(1.4);opacity:.55">
  <div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(11,11,13,.2),#0B0B0D 62%)"></div>
  <div class="glass" style="position:absolute;left:60px;top:130px;border-radius:22px 22px 22px 6px;padding:12px 16px;font:500 17px AT;z-index:3">Hi, I'm Pip.</div>
  <div class="floor" style="top:400px;width:340px;height:90px"></div><img src="${P('hello')}" style="position:absolute;left:50%;top:120px;width:380px;transform:translateX(-50%)">
  <div style="position:absolute;left:28px;right:28px;top:520px">
    <div style="font:600 42px/1.04 AD;letter-spacing:-.04em">See what the world thinks will happen.</div>
    <div style="font:400 17px/1.5 AT;color:#9A98A3;margin-top:14px">Live odds on news, sports and crypto, backed by real money on Polymarket.</div></div>
  <div class="btn w" style="position:absolute;left:20px;right:20px;bottom:104px">Get started</div>
  <div style="position:absolute;left:0;right:0;bottom:62px;text-align:center;font:500 16px AT;color:#C4B9FF">I already use Polymarket</div></div>`);
const emptyWatch = frame(`<div class="page">
  <div class="hdr"><div style="font:600 34px AD;letter-spacing:-.03em">Watchlist</div></div>
  <div class="floor" style="top:400px;width:320px;height:90px"></div><div class="shadow" style="top:436px;width:190px"></div>
  <img src="${P('starry')}" style="position:absolute;left:50%;top:150px;width:360px;transform:translateX(-50%)">
  <div style="position:absolute;left:30px;right:30px;top:500px;text-align:center">
    <div style="font:600 28px/1.1 AD;letter-spacing:-.03em">Nothing starred yet</div>
    <div style="font:400 16px/1.5 AT;color:#9A98A3;margin-top:10px">Tap the star on a market and Pip keeps an eye on it for you.</div>
    <div class="btn w" style="margin:24px auto 0;width:220px">Explore markets</div></div>
  <div style="position:absolute;left:20px;right:20px;top:700px"><div style="font:400 13px AT;color:#6B6975;margin-bottom:4px">People are starring</div>${oneRow(fed)}</div></div>`, { tab: 'Home' });
const filled = frame(`<div class="page" style="padding:0">
  <div style="position:absolute;inset:0;padding:62px 20px;opacity:.35"><div class="brand"><i></i>Pulse</div>${trending}</div>
  <div style="position:absolute;inset:0;background:rgba(0,0,0,.45)"></div>
  <div class="sheet" style="top:250px"><div class="grab"></div>
    <img src="${P('celebrate')}" style="position:absolute;left:50%;top:-150px;width:300px;transform:translateX(-50%)">
    <div style="text-align:center;margin-top:118px"><span class="chip" style="background:rgba(61,220,132,.14);color:#57E39A">${icons.check}Order filled</span>
      <div style="font:600 34px/1.05 AD;letter-spacing:-.035em;margin-top:14px">11.4 Yes shares</div>
      <div style="font:400 15px AT;color:#9A98A3;margin-top:6px">${fed.title}</div></div>
    <div style="margin-top:18px"><div class="kv"><span>Paid</span><b>$10.00</b></div><div class="kv"><span>Average price</span><b>88¢</b></div><div class="kv" style="border:0"><span>Pays if right</span><b style="color:#57E39A">$11.40</b></div></div>
    <div class="btn w" style="margin-top:14px">Done</div></div></div>`);

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
<div class="top"><div><div class="k">Pip in Pulse · preview</div><h1>A little more Pulse.</h1></div>
<p>Pip joins at four moments: a free daily call on Home, goals and stickers, your year in review, and the empty, waiting and winning moments across the app. Market data is live; streaks and recap numbers are examples.</p></div>

<div class="band"><h2>Today's call<span>one free call a day, no money</span></h2><div class="row">
${cell(homeCall('open'), 'Home', 'Pip perches on today\'s card. Live price, sparkline, Yes or No, and your week.')}
${cell(homeCall('made'), 'After you call', 'Pip cheers, the day fills in, and you see where you stand against the crowd.')}
${cell(resolved, 'When it resolves', 'Right calls get a moment of their own. Wrong ones get a gentle note.')}
${cell(welcome, 'Onboarding', 'Pip says hi over today\'s top market, blurred.')}
</div></div>

<div class="band"><h2>Goals and stickers<span>calls, streaks, being right and learning. Never deposits or volume</span></h2><div class="row">
${cell(goalsPage, 'Goals', 'Pip stands on your streak. Each goal shows the sticker it unlocks.')}
${cell(albumPage, 'Sticker album', 'Unlocked stickers glow in lilac; locked ones wait as shadows.')}
${cell(unlock, 'Unlocking a sticker', 'Hold the button: haptics rise with the fill, then Pip pops out of the glass.')}
${cell(emptyWatch, 'Empty watchlist', 'Pip hugs a star. One tap to start exploring.')}
</div></div>

<div class="band"><h2>Your year on Pulse<span>made from your own calls and trades, ready to share</span></h2><div class="row">
${cell(recap1, 'Opening', 'The markets you called orbit the year.')}
${cell(recap2, 'How often you were right', 'Compared with the crowd, plus your best call.')}
${cell(recap3, 'Your card', 'Your top category as a story-sized card.')}
${cell(filled, 'Order filled', 'Pip celebrates from the top of the receipt.')}
</div></div>
</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2280, height: 1200 }, deviceScaleFactor: +(process.env.SCALE || 1) });
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  fs.mkdirSync(OUT, { recursive: true });
  await page.screenshot({ path: path.join(OUT, 'pip-app-preview.png'), fullPage: true });
  await browser.close();
  console.log('ok');
})();
