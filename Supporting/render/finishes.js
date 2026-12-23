// Round four: four finishes of the same three screens (Home, Market, Trade).
// Discussion only. OUT=dir SCALE=2 node finishes.js → OUT/pulse-finishes.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
let n = 0; const uid = () => 'k' + (n++);
function rnd(seed) { let s = seed; return () => { s = (s * 9301 + 49297) % 233280; return s / 233280; }; }
function series(seed, k, a, b, vol) { const r = rnd(seed); let v = a; const o = []; for (let i = 0; i < k; i++) { const t = i / (k - 1); v += ((a + (b - a) * t) - v) * .35 + (r() - .5) * vol; o.push(v); } return o; }
function smooth(p) { let d = `M${p[0][0].toFixed(1)},${p[0][1].toFixed(1)}`; for (let i = 0; i < p.length - 1; i++) { const a = p[i - 1] || p[i], b = p[i], c = p[i + 1], e = p[i + 2] || c;
  d += ` C${(b[0] + (c[0] - a[0]) / 6).toFixed(1)},${(b[1] + (c[1] - a[1]) / 6).toFixed(1)} ${(c[0] - (e[0] - b[0]) / 6).toFixed(1)},${(c[1] - (e[1] - b[1]) / 6).toFixed(1)} ${c[0].toFixed(1)},${c[1].toFixed(1)}`; } return d; }

// Market artwork: content, so it keeps its own colours.
const ART = {
  fed: ['#3B5BDB', '#1C2E7A', '<path d="M14 30h24M17 30V20M23 30V20M29 30V20M35 30V20M13 19l13-7 13 7z" stroke="#fff" stroke-width="2.4" fill="none" stroke-linejoin="round"/>'],
  btc: ['#F7931A', '#B35F00', '<text x="26" y="35" fill="#fff" font-size="26" font-weight="700" text-anchor="middle" font-family="Helvetica">₿</text>'],
  lal: ['#6D3FB8', '#2A1450', '<circle cx="26" cy="26" r="11" fill="none" stroke="#FDB927" stroke-width="2.6"/><path d="M15 26h22M26 15v22" stroke="#FDB927" stroke-width="2"/>'],
  osc: ['#C9A227', '#6E5410', '<path d="M26 12l3 6h-6zM22 20h8l-1 12h-6zM20 34h12v4H20z" fill="#fff"/>'],
  gpt: ['#10A37F', '#05523F', '<circle cx="26" cy="26" r="10" fill="none" stroke="#fff" stroke-width="2.6"/><circle cx="26" cy="26" r="3.5" fill="#fff"/>'],
};
function art(key, size, r) { const [a, b, g] = ART[key]; const id = uid();
  return `<svg width="${size}" height="${size}" viewBox="0 0 52 52" style="border-radius:${r}px;flex:none;display:block"><defs><linearGradient id="${id}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect width="52" height="52" fill="url(#${id})"/>${g}</svg>`; }
function mark(size, p, left, right) { const k = uid(), cut = size * p, g = size * .021;
  return `<svg width="${size}" height="${size}" style="flex:none"><defs><clipPath id="${k}"><circle cx="${size / 2}" cy="${size / 2}" r="${size / 2}"/></clipPath></defs><g clip-path="url(#${k})"><rect width="${cut - g}" height="${size}" fill="${left}"/><rect x="${cut + g}" width="${size}" height="${size}" fill="${right}"/></g></svg>`; }
function chart(w, h, t, seed = 9) { const v = series(seed, 34, .44, .62, .05); const lo = .36, hi = .7;
  const pts = v.map((y, i) => [i * w / (v.length - 1), h - (y - lo) / (hi - lo) * h]); const id = uid(); const last = pts[pts.length - 1];
  return `<svg width="${w}" height="${h + 6}" style="overflow:visible;display:block"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${t.chart}" stop-opacity="${t.chartFill}"/><stop offset="1" stop-color="${t.chart}" stop-opacity="0"/></linearGradient></defs>
    ${[.25, .5, .75].map((g) => `<line x1="0" x2="${w}" y1="${h * g}" y2="${h * g}" stroke="${t.grid}" stroke-dasharray="${t.gridDash}"/>`).join('')}
    <path d="${smooth(pts)} L${w},${h} L0,${h}Z" fill="url(#${id})"/><path d="${smooth(pts)}" fill="none" stroke="${t.chart}" stroke-width="2.4" stroke-linecap="round"/>
    <circle cx="${last[0]}" cy="${last[1]}" r="11" fill="${t.chart}" fill-opacity=".18"/><circle cx="${last[0]}" cy="${last[1]}" r="5" fill="${t.chart}" stroke="${t.dotRing}" stroke-width="2"/></svg>`; }
function spark(w, h, seed, up, t) { const v = series(seed, 14, up ? .4 : .6, up ? .62 : .42, .06); const pts = v.map((y, i) => [i * w / 13, h - (y - .3) / .4 * h]);
  return `<svg width="${w}" height="${h}" style="display:block;flex:none"><path d="${smooth(pts)}" fill="none" stroke="${up ? t.up : t.down}" stroke-width="1.8" stroke-linecap="round"/></svg>`; }
const sb = (t) => `<div class="sb" style="color:${t.ink}"><span>9:41</span><span class="isl"></span><span class="sig">${['','',''].map((_, i) => `<i style="height:${5 + i * 2.5}px;background:${t.ink}"></i>`).join('')}<b style="border-color:${t.ink}"><em style="background:${t.ink}"></em></b></span></div>`;
const ico = {
  home: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linejoin="round"><path d="M4 10.5 12 4l8 6.5V20h-5v-6H9v6H4z"/></svg>`,
  live: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round"><path d="M3 12h4l2.5-6 5 12 2.5-6h4"/></svg>`,
  port: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8"><circle cx="12" cy="12" r="8"/><path d="M12 4v8h8"/></svg>`,
  act: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round"><path d="M5 7h14M5 12h14M5 17h9"/></svg>`,
  search: (c) => `<svg width="21" height="21" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/></svg>`,
};
function nav(t) { return `<div class="nav"><div class="navbar" style="${t.navStyle}">${[['home', 'Home', 1], ['live', 'Live'], ['port', 'Portfolio'], ['act', 'Activity']].map(([k, l, on]) => `<div class="ni" style="${on ? t.navOn : ''}">${ico[k](on ? t.navOnInk : (t.navInk3 || t.ink3))}<span style="color:${on ? t.navOnInk : (t.navInk3 || t.ink3)}">${l}</span></div>`).join('')}</div><div class="navsearch" style="${t.navStyle}">${ico.search(t.navInk || t.ink)}</div></div>`; }

const mk = [['fed', 'Fed cuts rates in January?', 62, '+14'], ['btc', 'Bitcoin above $120K by March?', 31, '−8'], ['lal', 'Lakers beat the Celtics tonight?', 71, '+6'], ['osc', 'Oppenheimer wins best picture?', 44, '+2']];

function home(t) {
  const c = t.cardInk ? forInk(t) : t;
  return `<div class="ph" style="${t.bg}">${t.glow || ''}<div class="rel">${sb(t)}
  <div class="pad row sp" style="margin-top:10px">${mark(30, .62, t.markL, t.markR)}<div class="row" style="gap:8px"><div class="chip" style="${t.chip}">＋ Deposit</div><div class="avatar" style="background:${t.avatar}"></div></div></div>
  <div class="pad" style="margin-top:22px"><div class="lab" style="color:${t.ink2}">Portfolio</div>
    <div class="row" style="align-items:baseline;gap:10px;margin-top:2px"><div class="bal" style="color:${t.ink}">$1,284<span style="color:${t.ink3}">.20</span></div><div class="pos" style="color:${t.up}">▲ $46.10 today</div></div></div>
  <div class="pad" style="margin-top:18px"><div class="card feat" style="${t.card}">
    <div class="row" style="gap:12px">${art('fed', 44, 13)}<div style="flex:1;min-width:0"><div class="kick" style="color:${c.accentText}">Trending · Economy</div><div class="q" style="color:${c.ink}">Fed cuts rates in January?</div></div></div>
    <div class="row" style="align-items:flex-end;justify-content:space-between;margin-top:14px"><div><div class="big" style="color:${c.ink}">62%</div><div class="lab" style="color:${c.up}">▲ 14 this week</div></div>${chart(176, 58, c, 4)}</div>
    <div class="row" style="gap:8px;margin-top:14px"><div class="yn" style="${t.yes}">Yes 62¢</div><div class="yn" style="${t.no}">No 39¢</div></div></div></div>
  <div class="pad row sp" style="margin-top:22px"><div class="h3" style="color:${t.ink}">Moving now</div><div class="lab" style="color:${t.accentText}">See all</div></div>
  <div class="pad">${mk.slice(1).map(([a, q, p, d], i) => `<div class="li" style="${i ? `border-top:1px solid ${t.rule}` : ''}">${art(a, 42, 12)}<div style="flex:1;min-width:0"><div class="q2" style="color:${t.ink}">${q}</div><div class="lab" style="color:${t.ink3}">${['$4.2M', '$880K', '$1.9M'][i]} traded</div></div>${spark(44, 22, 7 + i, d[0] === '+', t)}<div style="text-align:right;width:52px"><div class="pct" style="color:${t.ink}">${p}%</div><div class="lab" style="color:${d[0] === '+' ? t.up : t.down}">${d}</div></div></div>`).join('')}</div>
  </div>${nav(t)}</div>`;
}

function market(t) {
  const c = t.cardInk ? forInk(t) : t;
  return `<div class="ph" style="${t.bg}">${t.glow || ''}<div class="rel">${sb(t)}
  <div class="pad row sp" style="margin-top:8px"><div class="cb" style="${t.glass}">${'‹'}</div><div class="row" style="gap:8px"><div class="cb" style="${t.glass}">☆</div><div class="cb" style="${t.glass}">⋯</div></div></div>
  <div class="pad row" style="gap:12px;margin-top:16px">${art('fed', 48, 14)}<div><div class="lab" style="color:${t.ink2}">Economy · Resolves Jan 29</div><div class="lab" style="color:${t.ink3}">$12.4M traded · 38K traders</div></div></div>
  <div class="pad"><div class="title" style="color:${t.ink}">Will the Fed cut rates in January?</div></div>
  <div class="pad row" style="align-items:flex-end;gap:12px;margin-top:14px"><div class="hero" style="color:${t.heroInk}">62<span style="color:${t.ink3}">%</span></div><div style="padding-bottom:12px"><div class="lab" style="color:${t.ink2}">chance of Yes</div><div class="pos" style="color:${t.up}">▲ 14 this week</div></div></div>
  <div class="pad" style="margin-top:10px">${chart(354, 160, t, 11)}</div>
  <div class="pad row" style="gap:6px;margin-top:14px">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div class="rp" style="${r === '1W' ? t.rangeOn : `color:${t.ink3}`}">${r}</div>`).join('')}</div>
  <div class="pad" style="margin-top:16px"><div class="card" style="${t.card};padding:4px 16px">${[['Volume', '$12.4M'], ['Ends', 'Jan 29 · 37 days'], ['Rules', 'Resolves Yes if the Fed lowers the target range']].map(([a, b], i) => `<div class="row sp" style="padding:12px 0;${i ? `border-top:1px solid ${c.rule}` : ''}"><span class="lab" style="color:${c.ink2};font-size:14px">${a}</span><span style="color:${c.ink};font-size:14px;text-align:right;max-width:210px">${b}</span></div>`).join('')}</div></div>
  </div><div class="dock" style="${t.dock}"><div class="db" style="${t.yesBig}"><span>Buy Yes</span><b>62¢</b></div><div class="db" style="${t.noBig}"><span>Buy No</span><b>39¢</b></div></div></div>`;
}

function trade(t) {
  const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'];
  return `<div class="ph" style="${t.bg}">${t.glow || ''}<div class="scrim"></div>
  <div class="sheet" style="${t.sheet}">
    <div class="grab" style="background:${t.ink3}"></div>
    <div class="pad row sp" style="margin-top:6px"><div class="cb sm" style="${t.glass}">✕</div><div class="h3" style="color:${t.ink}">Buy Yes</div><div style="width:36px"></div></div>
    <div class="pad row" style="gap:10px;margin-top:14px">${art('fed', 34, 10)}<div style="flex:1;min-width:0"><div class="q2" style="color:${t.ink}">Fed cuts rates in January?</div></div></div>
    <div class="pad"><div class="row sp" style="margin-top:12px;padding:10px 14px;border-radius:16px;${t.inset}"><span style="color:${t.ink2};font-size:14px">Buy at <b style="color:${t.ink};font-weight:500">62¢</b></span><span style="color:${t.up};font-size:14px">62% chance</span></div></div>
    <div class="c" style="margin-top:18px"><div class="lab" style="color:${t.ink3}">You spend</div><div class="amt" style="color:${t.ink}">$25</div>
      <div class="win"><span style="color:${t.ink2}">To win</span> <b style="color:${t.ink}">$40.32</b> <b style="color:${t.up}">+$15.32</b></div></div>
    <div class="pad row" style="gap:8px;margin-top:16px">${['$5', '$10', '$25', 'Max'].map((c) => `<div class="pc" style="${c === '$25' ? t.chipOn : t.chipOff}">${c}</div>`).join('')}</div>
    <div class="pad row sp" style="margin-top:10px"><span class="lab" style="color:${t.ink3}">$842.60 available</span><span class="lab" style="color:${t.ink3}">Fee $0.12</span></div>
    <div class="keys">${keys.map((k) => `<div class="key" style="color:${t.ink}">${k}</div>`).join('')}</div>
    <div class="pad"><div class="buy" style="${t.buyBtn}">Buy Yes · $25</div><div class="risk" style="color:${t.ink3}">Prediction markets carry risk. You could lose what you spend.</div></div>
  </div></div>`;
}

const { themes, forInk } = require('./finish-themes');

function board(t) {
  const h = home(t), m = market(t), tr = trade(t.sheetInk ? forInk(t) : t);
  return `<div class="row3"><div class="meta"><div class="key">${t.key}</div><h2>${t.name}</h2><p>${t.line}</p></div>${h}${m}${tr}</div>`;
}

const html = `<!doctype html><html><head><style>
@font-face{font-family:AT;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0}body{background:#0C0C0F;font-family:AT;color:#F4F4F6;padding:70px 64px 40px;width:1840px;-webkit-font-smoothing:antialiased}
.top .k{color:#A797FF;font:500 15px AT}.top h1{font:600 66px/1 AD;letter-spacing:-.035em;margin-top:12px}.top p{color:#9A9AA4;font-size:18px;line-height:1.5;margin-top:14px;max-width:980px}
.row3{display:flex;gap:40px;align-items:flex-start;margin-top:64px}.meta{width:300px;flex:none;padding-top:8px}.meta .key{width:44px;height:44px;border-radius:22px;background:#A797FF;color:#0B0B0D;font:600 22px AD;display:flex;align-items:center;justify-content:center}
.meta h2{font:600 38px/1.05 AD;letter-spacing:-.03em;margin-top:18px}.meta p{color:#9A9AA4;font-size:16px;line-height:1.55;margin-top:12px}
.ph{width:390px;height:844px;border-radius:56px;overflow:hidden;position:relative;flex:none;box-shadow:0 0 0 1.5px #24242A,0 50px 90px rgba(0,0,0,.55)}.rel{position:relative}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 32px 0;height:52px;font:600 16px AT}.isl{width:122px;height:35px;background:#000;border-radius:20px}
.sig{display:flex;align-items:flex-end;gap:2px}.sig i{width:3px;border-radius:1px;display:block}.sig b{margin-left:6px;width:24px;height:12px;border:1.4px solid;border-radius:4px;padding:1.5px;display:block;opacity:.9}.sig em{display:block;height:100%;width:80%;border-radius:1.5px}
.pad{padding:0 20px}.row{display:flex;align-items:center}.sp{justify-content:space-between}.c{text-align:center}
.chip{height:36px;border-radius:18px;padding:0 14px;display:flex;align-items:center;font:500 14px AT}.avatar{width:36px;height:36px;border-radius:18px}
.lab{font-size:13px}.bal{font:600 46px/1 AD;letter-spacing:-.045em}.pos{font:500 14px AT}
.card{border-radius:28px;padding:18px}.kick{font:500 12.5px AT}.q{font:500 17px/1.25 AT;margin-top:3px}.big{font:600 44px/1 AD;letter-spacing:-.04em}
.yn{flex:1;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.h3{font:600 20px AD;letter-spacing:-.02em}.li{display:flex;align-items:center;gap:12px;padding:13px 0}.q2{font:500 15px/1.25 AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.pct{font:600 18px AD;letter-spacing:-.01em}
.nav{position:absolute;left:14px;right:14px;bottom:26px;display:flex;gap:10px}.navbar{flex:1;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:space-around;padding:0 6px}
.ni{display:flex;flex-direction:column;align-items:center;gap:2px;padding:6px 12px;border-radius:24px}.ni span{font:500 10.5px AT}.navsearch{width:64px;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:center}
.cb{width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;font-size:20px}.cb.sm{width:36px;height:36px;font-size:15px}
.title{font:600 30px/1.08 AD;letter-spacing:-.03em;margin-top:12px}.hero{font:600 96px/.85 AD;letter-spacing:-.06em}.hero span{font-size:.36em;margin-left:2px}
.rp{flex:1;height:34px;border-radius:17px;display:flex;align-items:center;justify-content:center;font:500 13.5px AT}
.dock{position:absolute;left:12px;right:12px;bottom:26px;border-radius:34px;padding:8px;display:flex;gap:8px}.db{flex:1;height:58px;border-radius:29px;display:flex;align-items:center;justify-content:space-between;padding:0 22px;font:500 16px AT}.db b{font:600 19px AD}
.scrim{position:absolute;inset:0;background:rgba(0,0,0,.35)}.sheet{position:absolute;left:0;right:0;top:56px;bottom:0;border-radius:36px 36px 0 0}.grab{width:38px;height:5px;border-radius:3px;margin:8px auto 0;opacity:.5}
.amt{font:600 76px/1 AD;letter-spacing:-.05em;margin-top:4px}.win{font:500 16px AT;margin-top:8px}.win b{font-weight:500}
.pc{flex:1;height:42px;border-radius:21px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.keys{display:grid;grid-template-columns:repeat(3,1fr);padding:8px 20px 0}.key{height:54px;display:flex;align-items:center;justify-content:center;font:500 24px AT}
.buy{height:58px;border-radius:29px;display:flex;align-items:center;justify-content:center;font:600 18px AD;margin-top:8px}.risk{font-size:11.5px;text-align:center;margin-top:8px}
</style></head><body>
<div class="top"><div class="k">Pulse design directions · round four · finishes</div><h1>Same Pulse, four finishes.</h1><p>The same three screens in each: Home, a market, and the new easy trade sheet (price in plain words, what you'd win as you type, $5 · $10 · $25 · Max, one button). Pick a finish; the flow stays simple in all four.</p></div>
${themes.map(board).join('')}
</body></html>`;
(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1840, height: 400 }, deviceScaleFactor: SCALE });
  await p.setContent(html); await p.evaluate(() => document.fonts.ready); await p.screenshot({ path: path.join(OUT, 'pulse-finishes.png'), fullPage: true }); await b.close(); console.log('ok'); })();
