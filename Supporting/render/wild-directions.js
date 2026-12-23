// Four bold directions, all built from the Pulse mark, lilac + ink and Allo.
// Discussion only. OUT=dir SCALE=2 node wild-directions.js → OUT/pulse-wild-directions.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
const C = { bg: '#09090B', panel: '#131316', well: '#1B1B1F', rule: '#232328', hair: '#2E2E35', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#76767F',
  lilac: '#A797FF', deep: '#6F5FD9', yesInk: '#4ADE80', noInk: '#FF6B6F', yesTint: '#0F2618', noTint: '#2E1417',
  pInk: '#111113', pInk2: '#5C5C64', pInk3: '#8A8A93', pLilac: '#B9A9FF', pDeep: '#5B4BC4', paper: '#FBFAF7', pRule: '#E4E2DC' };
let uid = 0; const id = () => 'i' + (uid++);

function rnd(seed) { let s = seed; return () => { s = (s * 9301 + 49297) % 233280; return s / 233280; }; }
function series(seed, n, a, b, vol) { const r = rnd(seed); const o = []; for (let i = 0; i < n; i++) { const t = i / (n - 1); o.push(a + (b - a) * t + (r() - .5) * vol); } return o; }
function smooth(p) { let d = `M${p[0][0]},${p[0][1]}`; for (let i = 0; i < p.length - 1; i++) { const a = p[i - 1] || p[i], b = p[i], c = p[i + 1], e = p[i + 2] || c;
  d += ` C${(b[0] + (c[0] - a[0]) / 6).toFixed(1)},${(b[1] + (c[1] - a[1]) / 6).toFixed(1)} ${(c[0] - (e[0] - b[0]) / 6).toFixed(1)},${(c[1] - (e[1] - b[1]) / 6).toFixed(1)} ${c[0]},${c[1]}`; } return d; }
// The mark itself, cut at p.
function mark(size, p, { left = C.ink, right = C.lilac, gap = 0.042, ring } = {}) {
  const k = id(), cut = size * p, g = size * gap / 2;
  return `<svg width="${size}" height="${size}" style="overflow:visible"><defs><clipPath id="${k}"><circle cx="${size / 2}" cy="${size / 2}" r="${size / 2}"/></clipPath></defs>
    ${ring || ''}<g clip-path="url(#${k})"><rect width="${cut - g}" height="${size}" fill="${left}"/><rect x="${cut + g}" width="${size}" height="${size}" fill="${right}"/></g></svg>`;
}
const sb = (lt) => `<div class="sb" style="color:${lt ? C.pInk : C.ink}"><span>9:41</span><span class="isl"></span><span style="font-size:11px">▮▮▮ ◠ ▭</span></div>`;

// ================= A. ORBIT: the logo is the interface
function timeRing(cx, cy, r0, vals) {
  const n = vals.length; const pts = vals.map((v, i) => { const a = -Math.PI / 2 + i / n * Math.PI * 1.86; const r = r0 + 8 + v * 34; return [cx + Math.cos(a) * r, cy + Math.sin(a) * r]; });
  const ticks = Array.from({ length: 60 }, (_, i) => { const a = -Math.PI / 2 + i / 60 * Math.PI * 2; const r1 = r0 + 4, r2 = r0 + (i % 5 ? 7 : 11); return `<line x1="${cx + Math.cos(a) * r1}" y1="${cy + Math.sin(a) * r1}" x2="${cx + Math.cos(a) * r2}" y2="${cy + Math.sin(a) * r2}" stroke="${C.hair}" stroke-width="1"/>`; }).join('');
  const last = pts[n - 1];
  return `${ticks}<path d="${smooth(pts)}" fill="none" stroke="${C.lilac}" stroke-width="2" stroke-linecap="round"/><circle cx="${last[0]}" cy="${last[1]}" r="5" fill="${C.lilac}"/><circle cx="${last[0]}" cy="${last[1]}" r="13" fill="${C.lilac}" fill-opacity=".18"/>`;
}
const orbitHome = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:12px"><div class="t28">Pulse</div><div class="chipd">For you ▾</div></div>
  <div class="grid2">${[['Fed cuts in January', .62], ['BTC above $120K', .31], ['Lakers tonight', .71], ['Taylor Swift engaged', .44], ['GPT-6 this year', .18], ['Rain in London', .86]].map(([t, p], i) => `
    <div class="cell">${mark(120, p, { ring: i === 0 ? `<circle cx="60" cy="60" r="67" fill="none" stroke="${C.lilac}" stroke-opacity=".5" stroke-dasharray="2 4"/>` : '' })}
    <div class="num" style="margin-top:12px">${Math.round(p * 100)}%</div><div class="mute s c">${t}</div></div>`).join('')}</div>
</div>`;
const orbitMarket = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40">‹</div><div class="gl r40">☆</div></div>
  <div class="pad c" style="margin-top:14px"><div class="mute s">Economy · Resolves Jan 29</div><div class="t24" style="margin-top:6px">Will the Fed cut rates in January?</div></div>
  <div style="position:relative;width:390px;height:390px;margin-top:6px">
    <svg width="390" height="390" style="position:absolute;inset:0">${timeRing(195, 195, 120, series(9, 40, .2, .75, .25))}</svg>
    <div style="position:absolute;left:75px;top:75px">${mark(240, .62)}</div>
    <div class="glowdot" style="left:${75 + 240 * .62 - 3}px;top:62px"></div>
  </div>
  <div class="c"><div class="hero2">62<span class="pct">%</span></div><div class="mute s">Turn the ring to go back in time · <span class="up">▲ 14 this week</span></div></div>
  <div class="dock"><div class="db yes"><span>Yes</span><b>62¢</b></div><div class="db no"><span>No</span><b>39¢</b></div></div>
</div>`;

// ================= B. SIGNAL: the market as a heartbeat
function ecg(w, h, seed, beats, color = C.lilac) {
  const r = rnd(seed); const n = 90; const base = []; for (let i = 0; i < n; i++) base.push(h * .55 + (r() - .5) * 8 - i * .12);
  let d = ''; const step = w / (n - 1);
  for (let i = 0; i < n; i++) { const x = i * step, y = base[i]; d += (i ? ' L' : 'M') + x.toFixed(1) + ',' + y.toFixed(1);
    const b = beats.find((bb) => bb[0] === i); if (b) { const a = b[1]; d += ` L${x + 2},${y - a} L${x + 4.5},${y + a * .55} L${x + 7},${y}`; } }
  return `<path d="${d}" fill="none" stroke="${color}" stroke-width="2" stroke-linejoin="round"/>`;
}
const signalHome = `<div class="ph">${sb()}
  <div class="pad" style="margin-top:22px"><div class="mute s">Your pulse today</div><div class="t52">+$46.10</div></div>
  <div style="margin-top:6px"><svg width="390" height="120">${ecg(390, 120, 3, [[30, 26], [52, 14], [71, 40], [84, 18]])}<circle cx="389" cy="${120 * .55 - 89 * .12}" r="5" fill="${C.lilac}"/></svg></div>
  ${[['Fed cuts in January?', 62, 4, [[20, 14], [44, 30], [70, 18]], '+14'], ['BTC above $120K?', 31, 9, [[12, 10], [60, 24]], '−8'], ['Lakers beat Celtics?', 71, 14, [[30, 20], [50, 12], [66, 34], [80, 16]], '+6'], ['GPT-6 this year?', 18, 21, [[40, 8]], '+1']].map(([q, p, s, b, d]) => `
    <div class="sigrow"><div style="flex:1;min-width:0"><div class="q">${q}</div><svg width="200" height="34">${ecg(200, 34, s, b.map(([i, a]) => [i, a * .5]))}</svg></div><div style="text-align:right"><div class="num">${p}%</div><div class="s ${d[0] === '+' ? 'up' : 'dn'}">${d}</div></div></div>`).join('')}
</div>`;
const signalMarket = `<div class="ph" style="background:radial-gradient(120% 60% at 90% 45%,rgba(167,151,255,.16),transparent 60%),${C.bg}">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40">‹</div><div class="livepill"><i></i>Live · 214 trades/min</div><div class="gl r40">☆</div></div>
  <div class="pad" style="margin-top:20px"><div class="t24">Will the Fed cut rates in January?</div></div>
  <div class="pad row" style="margin-top:18px;align-items:flex-end;gap:12px"><div class="hero3">62</div><div style="padding-bottom:14px"><div class="mute s">% chance of Yes</div><div class="up s">▲ 3 in the last hour</div></div></div>
  <div style="position:relative;height:260px;margin-top:18px">
    <svg width="390" height="260" style="position:absolute">
      ${[.25, .5, .75].map((t) => `<line x1="0" x2="390" y1="${260 * t}" y2="${260 * t}" stroke="${C.rule}"/>`).join('')}
      ${ecg(340, 260, 7, [[8, 24], [19, 10], [27, 50], [41, 18], [55, 76], [63, 14], [72, 32], [80, 20], [86, 44]])}
      <circle cx="340" cy="${260 * .55 - 89 * .12}" r="7" fill="${C.lilac}"/><circle cx="340" cy="${260 * .55 - 89 * .12}" r="22" fill="${C.lilac}" fill-opacity=".2"/>
    </svg>
    <div class="beatlab" style="left:${55 * 340 / 89 - 30}px;top:8px">$48K on Yes</div>
  </div>
  <div class="pad mute s" style="margin-top:8px">Every trade is a beat. The bigger the trade, the bigger the beat.</div>
  <div class="dock"><div class="db yes"><span>Yes</span><b>62¢</b></div><div class="db no"><span>No</span><b>39¢</b></div></div>
</div>`;

// ================= C. BROADSHEET: light, editorial, numbers as type
const bsHome = `<div class="ph" style="background:${C.paper};color:${C.pInk}">${sb(1)}
  <div class="pad" style="margin-top:14px"><div class="row sp" style="font-size:12px;color:${C.pInk3}"><span>Tuesday 23 December</span><span>Edition 9:41</span></div>
  <div class="mast">Pulse</div><div class="dbl"></div></div>
  <div class="pad" style="margin-top:16px"><div style="font-size:12.5px;color:${C.pDeep}">Lead · Economy</div>
    <div class="row" style="align-items:flex-start;gap:14px;margin-top:6px"><div class="bsnum">62</div><div style="padding-top:12px"><div class="bshead">The Fed is now expected to cut in January.</div><div style="color:${C.pInk2};font-size:13.5px;margin-top:6px;line-height:1.4">Up 14 points this week on $12.4M traded.</div></div></div>
    <div class="hl" style="margin-top:12px"><i style="width:62%"></i></div></div>
  <div class="cols">${[['Crypto', 31, 'Bitcoin closes the year above $120K', '−8'], ['NBA · Live', 71, 'Lakers lead the Celtics in the fourth', '+6'], ['Tech', 18, 'GPT-6 ships before 2027', '+1'], ['World', 48, 'Le Pen leads the French race', '+2']].map(([k, n, h, d]) => `
    <div class="colc"><div style="font-size:11.5px;color:${C.pInk3}">${k}</div><div class="row" style="align-items:baseline;gap:6px"><div class="bsnum2">${n}</div><span style="font-size:12px;color:${d[0] === '+' ? '#15803D' : '#BE2A30'}">${d}</span></div><div style="font-size:14px;line-height:1.3">${h}</div></div>`).join('')}</div>
</div>`;
const bsMarket = `<div class="ph" style="background:${C.paper};color:${C.pInk}">${sb(1)}
  <div class="pad row sp" style="margin-top:8px"><div class="glp r40">‹</div><div style="font:600 18px AD">Pulse</div><div class="glp r40">☆</div></div>
  <div class="pad" style="margin-top:18px"><div style="font-size:12.5px;color:${C.pDeep}">Economy · Resolves 29 January</div>
    <div class="bstitle">Will the Fed cut rates in January?</div></div>
  <div class="pad" style="margin-top:4px"><div class="bigbs">62<span>%</span></div><div class="hl" style="height:14px"><i style="width:62%"></i></div>
    <div class="row sp" style="font-size:12px;color:${C.pInk3};margin-top:6px"><span>Yes 62¢</span><span>No 39¢</span></div></div>
  <div class="pad" style="margin-top:18px"><div class="row" style="gap:10px">${[['1D', series(2, 12, .58, .62, .04)], ['1W', series(4, 12, .48, .62, .05)], ['1M', series(6, 12, .4, .62, .08)]].map(([l, v]) => {
    const pts = v.map((y, i) => [i * 86 / 11, 50 - (y - .35) * 120]); return `<div class="sm"><div style="font-size:11.5px;color:${C.pInk3}">${l}</div><svg width="86" height="54"><path d="${smooth(pts)}" fill="none" stroke="${C.pDeep}" stroke-width="1.8"/></svg></div>`; }).join('')}</div></div>
  <div class="pad" style="margin-top:14px"><div class="rule2"></div><div class="row sp" style="padding:10px 0;font-size:14px"><span style="color:${C.pInk2}">Volume</span><b style="font:600 16px AD">$12.4M</b></div><div class="rule2"></div><div class="row sp" style="padding:10px 0;font-size:14px"><span style="color:${C.pInk2}">Traders</span><b style="font:600 16px AD">38,214</b></div><div class="rule2"></div></div>
  <div class="dock" style="background:rgba(255,255,255,.75);border-color:rgba(0,0,0,.06);box-shadow:0 16px 40px rgba(0,0,0,.12)"><div class="db" style="background:#E3F3E8;color:#15803D"><span>Yes</span><b>62¢</b></div><div class="db" style="background:#FBE7E6;color:#BE2A30"><span>No</span><b>39¢</b></div></div>
</div>`;

// ================= D. MARKET MAP + FULL-SCREEN CUT
function tile(x, y, w, h, t, p, big) {
  const g = 3, cut = w * p, k = `t${x}_${y}`;
  const words = (fill) => `<text x="12" y="${big ? 30 : 22}" fill="${fill}" font-size="${big ? 15 : 12}" font-weight="500" font-family="AT">${t}</text>
    <text x="12" y="${h - 12}" fill="${fill}" font-size="${big ? 40 : h > 90 ? 26 : 19}" font-family="AD" font-weight="600" letter-spacing="-1">${Math.round(p * 100)}%</text>`;
  return `<g transform="translate(${x},${y})"><defs><clipPath id="${k}"><rect width="${w}" height="${h}" rx="${big ? 22 : 16}"/></clipPath>
    <clipPath id="${k}a"><rect width="${cut}" height="${h}"/></clipPath><clipPath id="${k}b"><rect x="${cut}" width="${w}" height="${h}"/></clipPath></defs>
    <g clip-path="url(#${k})"><rect width="${cut - g / 2}" height="${h}" fill="${big ? 'url(#lg)' : C.lilac}"/><rect x="${cut + g / 2}" width="${w}" height="${h}" fill="${C.well}"/>
    <g clip-path="url(#${k}a)">${words(C.bg)}</g><g clip-path="url(#${k}b)">${words(C.ink)}</g></g></g>`;
}
const mapHome = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:12px"><div class="t28">Today's market</div><div class="chipd">$214M ▾</div></div>
  <div class="pad mute s" style="margin-top:4px">Size is money traded. Lilac is the chance of Yes.</div>
  <div class="pad" style="margin-top:14px"><svg width="354" height="560"><defs><linearGradient id="lg" x1="0" x2="1"><stop offset="0" stop-color="${C.deep}"/><stop offset="1" stop-color="${C.lilac}"/></linearGradient></defs>
    ${tile(0, 0, 354, 210, 'Fed cuts rates in January', .62, 1)}
    ${tile(0, 216, 214, 150, 'Bitcoin above $120K', .31)}${tile(220, 216, 134, 150, 'Lakers tonight', .71)}
    ${tile(0, 372, 120, 188, 'Le Pen wins', .48)}${tile(126, 372, 120, 108, 'GPT-6 in 2026', .18)}${tile(252, 372, 102, 108, 'Rain London', .86)}
    ${tile(126, 486, 76, 74, 'Oil', .55)}${tile(208, 486, 70, 74, 'Gold', .4)}${tile(284, 486, 70, 74, 'ETH', .27)}</svg></div>
</div>`;
const mapMarket = `<div class="ph" style="background:${C.well}">
  <div style="position:absolute;left:0;top:0;bottom:0;width:${390 * .62 - 3}px;background:linear-gradient(160deg,${C.deep},${C.lilac})"></div>
  <div style="position:absolute;top:0;bottom:0;left:${390 * .62 - 3}px;width:6px;background:${C.bg}"></div>
  <div style="position:relative">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40" style="background:rgba(0,0,0,.18)">‹</div><div class="gl r40">☆</div></div>
  <div class="pad" style="margin-top:24px;color:${C.bg}"><div style="font-size:13.5px;opacity:.7">Economy · Resolves Jan 29</div><div class="t30" style="max-width:220px;color:${C.bg}">Will the Fed cut rates in January?</div></div>
  <div style="position:absolute;left:18px;top:420px;color:${C.bg}"><div class="hero4">62</div><div style="font:500 17px AT">Yes · 62¢</div><div style="font-size:13px;opacity:.7;margin-top:2px">Tap this side to buy Yes</div></div>
  <div style="position:absolute;left:${390 * .62 + 16}px;top:500px"><div class="hero5">38</div><div style="font:500 15px AT">No · 39¢</div><div class="mute" style="font-size:12px;margin-top:2px">Tap to buy No</div></div>
  <div style="position:absolute;left:${390 * .48}px;top:260px;width:0;border-left:2px dashed rgba(255,255,255,.55);height:470px"></div>
  <div style="position:absolute;left:${390 * .48 - 44}px;top:745px;font-size:11.5px;color:rgba(255,255,255,.8)">a week ago</div>
  <div class="hint">The whole screen is the mark. The cut glides with every trade.</div></div>
</div>`;

const dirs = [
  ['A', 'Orbit', 'The logo is the interface. Every market is the mark itself, cut at its odds. Its history wraps around it as a time ring you turn to scrub.', orbitHome, orbitMarket],
  ['B', 'Signal', 'Pulse, literally. Prices are a live heartbeat, and every trade is a beat sized by its dollars. Your day is your own pulse line.', signalHome, signalMarket],
  ['C', 'Broadsheet', 'A daily paper for the future. Light, editorial, numbers set as headlines, a lilac highlighter for the odds. Calm and premium.', bsHome, bsMarket],
  ['D', 'Market map', 'The whole market on one screen: each tile is a cut, sized by money traded. Open one and the entire screen becomes the mark: tap a side to buy it.', mapHome, mapMarket],
];

const html = `<!doctype html><html><head><style>
@font-face{font-family:AT;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0}body{background:#040405;font-family:AT;color:${C.ink};padding:64px 56px;width:1940px;-webkit-font-smoothing:antialiased}
.kick{color:${C.lilac};font:500 15px AT}.h1{font:600 60px/1 AD;letter-spacing:-.035em;margin-top:12px}.lede{color:#9A9AA4;font-size:18px;line-height:1.5;margin-top:14px;max-width:900px}
.dirs{display:grid;grid-template-columns:repeat(4,1fr);gap:40px;margin-top:52px}.dir h2{font:600 28px AD;letter-spacing:-.02em}.dir h2 span{color:${C.lilac};margin-right:10px}.dir p.d{color:#9A9AA4;font-size:15px;line-height:1.5;margin:8px 0 22px;min-height:68px}
.ph{width:390px;height:844px;background:${C.bg};border-radius:54px;overflow:hidden;position:relative;box-shadow:0 0 0 1.5px #202026,0 40px 80px rgba(0,0,0,.6);margin-bottom:26px}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 32px 0;height:52px;font:600 16px AT}.isl{width:122px;height:35px;background:#000;border-radius:20px}
.pad{padding:0 18px}.row{display:flex;align-items:center}.sp{justify-content:space-between}.c{text-align:center}.mute{color:${C.ink2}}.s{font-size:13.5px}.up{color:${C.yesInk}}.dn{color:${C.noInk}}
.t28{font:600 28px AD;letter-spacing:-.02em}.t24{font:600 23px/1.15 AD;letter-spacing:-.02em}.t30{font:600 30px/1.08 AD;letter-spacing:-.025em;margin-top:8px}.t52{font:600 52px/1 AD;letter-spacing:-.045em;color:${C.yesInk}}
.num{font:600 20px AD;letter-spacing:-.02em}.q{font:500 15px AT}
.chipd{height:34px;border-radius:17px;background:${C.panel};border:1px solid #1E1E23;padding:0 14px;display:flex;align-items:center;font-size:13.5px;color:${C.ink2}}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:26px 10px;padding:26px 18px 0}.cell{display:flex;flex-direction:column;align-items:center}
.gl{background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.12);display:flex;align-items:center;justify-content:center;color:${C.ink}}.glp{background:rgba(0,0,0,.04);border:1px solid rgba(0,0,0,.06);display:flex;align-items:center;justify-content:center;color:${C.pInk}}
.r40{width:42px;height:42px;border-radius:21px;font-size:19px}
.hero2{font:600 84px/.9 AD;letter-spacing:-.06em}.pct{font-size:.4em;color:${C.ink3};margin-left:3px}
.glowdot{position:absolute;width:6px;height:6px;border-radius:3px;background:${C.lilac};box-shadow:0 0 14px 4px rgba(167,151,255,.6)}
.dock{position:absolute;left:12px;right:12px;bottom:26px;display:flex;gap:8px;padding:8px;border-radius:34px;background:rgba(20,20,24,.72);border:1px solid rgba(255,255,255,.1);backdrop-filter:blur(30px)}
.db{flex:1;height:56px;border-radius:28px;display:flex;align-items:center;justify-content:space-between;padding:0 22px;font:500 16px AT}.db b{font:600 18px AD}
.db.yes{background:${C.yesTint};color:${C.yesInk};box-shadow:inset 0 0 0 1px rgba(74,222,128,.3)}.db.no{background:${C.noTint};color:${C.noInk};box-shadow:inset 0 0 0 1px rgba(255,107,111,.3)}
.sigrow{display:flex;align-items:center;gap:12px;padding:12px 18px;border-top:1px solid ${C.rule}}
.livepill{height:34px;border-radius:17px;background:rgba(167,151,255,.14);color:${C.lilac};display:flex;align-items:center;gap:8px;padding:0 14px;font:500 13.5px AT}.livepill i{width:7px;height:7px;border-radius:4px;background:${C.lilac};box-shadow:0 0 10px ${C.lilac}}
.hero3{font:600 120px/.85 AD;letter-spacing:-.06em;text-shadow:0 0 40px rgba(167,151,255,.45)}
.beatlab{position:absolute;font-size:11.5px;color:${C.lilac};background:rgba(167,151,255,.12);padding:4px 8px;border-radius:10px}
.mast{font:600 64px/1 AD;letter-spacing:-.05em;margin-top:6px}.dbl{height:5px;border-top:2px solid ${C.pInk};border-bottom:1px solid ${C.pInk};margin-top:8px}
.bsnum{font:600 96px/.82 AD;letter-spacing:-.06em}.bshead{font:600 21px/1.15 AD;letter-spacing:-.015em}
.hl{height:8px;background:#EDEBE5;border-radius:4px;overflow:hidden}.hl i{display:block;height:100%;background:linear-gradient(90deg,${C.pDeep},${C.pLilac});border-radius:4px}
.cols{display:grid;grid-template-columns:1fr 1fr;margin:20px 18px 0;border-top:1px solid ${C.pInk}}.colc{padding:12px 12px 14px 0;border-bottom:1px solid ${C.pRule}}.colc:nth-child(2n){padding-left:12px;border-left:1px solid ${C.pRule}}
.bsnum2{font:600 40px/1 AD;letter-spacing:-.04em;margin:4px 0}
.bstitle{font:600 34px/1.04 AD;letter-spacing:-.03em;margin-top:8px}.bigbs{font:600 150px/.82 AD;letter-spacing:-.07em;margin:14px 0 10px}.bigbs span{font-size:.3em;color:${C.pInk3};letter-spacing:-.02em}
.sm{flex:1;background:#F3F1EC;border-radius:16px;padding:10px 12px 4px}.rule2{height:1px;background:${C.pRule}}
.hero4{font:600 150px/.82 AD;letter-spacing:-.07em}.hero5{font:600 72px/.85 AD;letter-spacing:-.05em;color:${C.ink3}}
.hint{position:absolute;left:18px;right:18px;top:790px;text-align:center;font-size:12px;color:rgba(255,255,255,.7)}
</style></head><body>
<div class="kick">Pulse design directions · round two</div><div class="h1">Four ways to go further.</div>
<div class="lede">Each one is built only from what Pulse already owns: the cut mark, lilac and ink, and Allo. Same brand, four very different personalities. Mix and match is possible, for example A's market page with B's live games.</div>
<div class="dirs">${dirs.map(([k, n, d, a, b]) => `<div class="dir"><h2><span>${k}</span>${n}</h2><p class="d">${d}</p>${a}${b}</div>`).join('')}</div>
</body></html>`;

(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1940, height: 400 }, deviceScaleFactor: SCALE });
  await p.setContent(html); await p.evaluate(() => document.fonts.ready); await p.screenshot({ path: path.join(OUT, 'pulse-wild-directions.png'), fullPage: true }); await b.close(); console.log('ok'); })();
