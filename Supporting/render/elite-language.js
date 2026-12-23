// Pulse design language, "The cut": principles plus five screens drawn in it.
// Discussion only. OUT=dir SCALE=2 node elite-language.js → OUT/pulse-design-language.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

const C = { bg: '#09090B', panel: '#131316', well: '#1B1B1F', rule: '#232328', hair: '#2E2E35', ink: '#F4F4F6',
  ink2: '#A3A3AD', ink3: '#76767F', lilac: '#A797FF', lilacDeep: '#6F5FD9', glow: 'rgba(167,151,255,.18)',
  yes: '#16A34A', yesInk: '#4ADE80', yesTint: '#0F2618', noInk: '#FF6B6F', noTint: '#2E1417' };

// ---- The cut: a rounded slab split at p, with the mark's gap at the cut.
function slab({ w, h, p, r = h / 2, ghost, label = true, segs, sel = 0 }) {
  const gap = Math.max(3, h * 0.07);
  if (segs) {
    let x = 0; const total = segs.reduce((a, s) => a + s, 0);
    const parts = segs.map((s, i) => { const sw = (w - gap * (segs.length - 1)) * s / total; const el = `<rect x="${x.toFixed(1)}" y="0" width="${sw.toFixed(1)}" height="${h}" fill="${i === sel ? C.lilac : ['#E9E9EE', '#8D8D97', '#5E5E68', '#3E3E46', '#2C2C33'][Math.min(i, 4)]}" ${i === sel ? '' : `opacity="${i === 0 && sel !== 0 ? 1 : 1}"`}/>`; x += sw + gap; return el; });
    return `<svg width="${w}" height="${h}"><defs><clipPath id="c${w}${h}"><rect width="${w}" height="${h}" rx="${r}"/></clipPath></defs><g clip-path="url(#c${w}${h})">${parts.join('')}</g></svg>`;
  }
  const cut = w * p;
  return `<svg width="${w}" height="${h + (ghost != null ? 0 : 0)}" style="overflow:visible"><defs>
    <clipPath id="s${w}${h}${Math.round(p * 100)}"><rect width="${w}" height="${h}" rx="${r}"/></clipPath>
    <linearGradient id="l${h}" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="${C.lilacDeep}"/><stop offset="1" stop-color="${C.lilac}"/></linearGradient></defs>
    <g clip-path="url(#s${w}${h}${Math.round(p * 100)})">
      <rect width="${cut - gap / 2}" height="${h}" fill="url(#l${h})"/>
      <rect x="${cut + gap / 2}" width="${w - cut - gap / 2}" height="${h}" fill="${C.well}"/>
      <rect x="${cut + gap / 2}" width="${w - cut - gap / 2}" height="${h}" fill="none" stroke="${C.hair}"/>
    </g>
    ${ghost != null ? `<line x1="${w * ghost}" x2="${w * ghost}" y1="-6" y2="${h + 6}" stroke="${C.ink}" stroke-opacity=".55" stroke-dasharray="2 3"/>` : ''}
  </svg>`;
}

function series(seed, n, start, end, vol) {
  let s = seed; const out = [];
  for (let i = 0; i < n; i++) { s = (s * 9301 + 49297) % 233280; const t = i / (n - 1); out.push(start + (end - start) * t + (s / 233280 - 0.5) * vol * Math.sin(t * Math.PI + .3)); }
  return out;
}
function smooth(pts) {
  let d = `M${pts[0][0]},${pts[0][1]}`;
  for (let i = 0; i < pts.length - 1; i++) { const a = pts[i - 1] || pts[i], b = pts[i], c = pts[i + 1], e = pts[i + 2] || c;
    d += ` C${(b[0] + (c[0] - a[0]) / 6).toFixed(1)},${(b[1] + (c[1] - a[1]) / 6).toFixed(1)} ${(c[0] - (e[0] - b[0]) / 6).toFixed(1)},${(c[1] - (e[1] - b[1]) / 6).toFixed(1)} ${c[0]},${c[1]}`; }
  return d;
}
// History as lilac rising to the probability: the slab's cut, through time.
function field(w, h, vals, lo, hi, scrub) {
  const n = vals.length, X = (i) => i * w / (n - 1), Y = (v) => h - (v - lo) / (hi - lo) * h;
  const pts = vals.map((v, i) => [+X(i).toFixed(1), +Y(v).toFixed(1)]);
  const sx = X(scrub), sy = Y(vals[scrub]);
  return `<svg width="${w}" height="${h + 22}" style="overflow:visible"><defs><linearGradient id="f${w}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${C.lilac}" stop-opacity=".34"/><stop offset="1" stop-color="${C.lilac}" stop-opacity=".02"/></linearGradient></defs>
    ${[0.25, 0.5, 0.75].map((t) => `<line x1="0" x2="${w}" y1="${h * t}" y2="${h * t}" stroke="${C.rule}"/>`).join('')}
    <path d="${smooth(pts)} L${w},${h} L0,${h} Z" fill="url(#f${w})"/>
    <path d="${smooth(pts)}" fill="none" stroke="${C.lilac}" stroke-width="2"/>
    <line x1="${sx}" x2="${sx}" y1="0" y2="${h}" stroke="${C.ink}" stroke-opacity=".4"/>
    <circle cx="${sx}" cy="${sy}" r="5" fill="${C.bg}" stroke="${C.ink}" stroke-width="2"/>
    <circle cx="${w}" cy="${pts[n - 1][1]}" r="4" fill="${C.lilac}"/><circle cx="${w}" cy="${pts[n - 1][1]}" r="11" fill="${C.lilac}" fill-opacity=".18"/>
    ${['Dec 17', 'Dec 19', 'Dec 21', 'Now'].map((t, i) => `<text x="${i * w / 3}" y="${h + 17}" fill="${C.ink3}" font-size="11" text-anchor="${i === 0 ? 'start' : i === 3 ? 'end' : 'middle'}">${t}</text>`).join('')}
  </svg>`;
}
// The pulse line: a calm line that beats once at "now".
function pulseLine(w, h) {
  const n = 26, vals = series(5, n, 0.38, 0.6, 0.09);
  const pts = vals.map((v, i) => [i * (w - 46) / (n - 1), h - v * h * 0.8]);
  const lx = pts[n - 1][0], ly = pts[n - 1][1];
  const beat = ` L${lx + 8},${ly} L${lx + 13},${ly - 22} L${lx + 19},${ly + 14} L${lx + 24},${ly - 4} L${lx + 30},${ly}`;
  return `<svg width="${w}" height="${h}" style="overflow:visible"><path d="${smooth(pts)}${beat}" fill="none" stroke="${C.lilac}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/><circle cx="${lx + 30}" cy="${ly}" r="4" fill="${C.lilac}"/><circle cx="${lx + 30}" cy="${ly}" r="12" fill="${C.lilac}" fill-opacity=".16"/></svg>`;
}
const mark = (s) => `<svg width="${s}" height="${s}" viewBox="0 0 100 100"><defs><clipPath id="m${s}"><circle cx="50" cy="50" r="50"/></clipPath></defs><g clip-path="url(#m${s})"><rect width="59.9" height="100" fill="${C.ink}"/><rect x="64.1" width="36" height="100" fill="${C.lilac}"/></g></svg>`;
const sb = (light) => `<div class="sb ${light ? 'lt' : ''}"><span>9:41</span><span class="isl"></span><span class="sig">▮▮▮ ◠ ▭</span></div>`;
const ico = [
  `<svg width="22" height="22" viewBox="0 0 22 22"><defs><clipPath id="hm"><circle cx="11" cy="11" r="9"/></clipPath></defs><g clip-path="url(#hm)"><rect x="2" y="2" width="10.2" height="18" fill="currentColor"/><rect x="13" y="2" width="7" height="18" fill="currentColor" opacity=".5"/></g></svg>`,
  `<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.7"><rect x="3" y="3" width="7" height="7" rx="2"/><rect x="12" y="3" width="7" height="7" rx="2"/><rect x="3" y="12" width="7" height="7" rx="2"/><rect x="12" y="12" width="7" height="7" rx="2"/></svg>`,
  `<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="11" cy="11" r="3" fill="currentColor"/><path d="M5.3 5.3a8 8 0 0 0 0 11.4M16.7 5.3a8 8 0 0 1 0 11.4"/></svg>`,
  `<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.7"><rect x="3" y="5" width="16" height="13" rx="3"/><path d="M8 5V3.5h6V5M3 10.5h16"/></svg>`];
const nav = (on) => `<div class="nav">${['Home', 'Markets', 'Live', 'Portfolio'].map((t, i) => `<div class="${i === on ? 'on' : ''}">${ico[i]}<span>${t}</span></div>`).join('')}<div class="srch"><svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="10" cy="10" r="6"/><path d="M14.5 14.5 19 19" stroke-linecap="round"/></svg></div></div>`;

// ---------- Screens
const home = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:10px">${mark(26)}<div class="avatar"></div></div>
  <div class="pad" style="margin-top:26px"><div class="lab">Your account</div>
    <div class="row" style="align-items:flex-end;gap:12px"><div class="big">$1,284<span class="cents">.20</span></div></div>
    <div class="row" style="gap:8px;margin-top:6px"><span class="delta up">▲ $46.10</span><span class="mute">+3.7% today</span></div></div>
  <div class="pad" style="margin-top:18px">${pulseLine(354, 64)}</div>
  <div class="pad row sp" style="margin-top:30px"><div class="h2">Moving now</div><div class="mute">See all</div></div>
  ${[['Fed cuts rates in January?', 'Economy · $12.4M', 0.62, 0.48, '+14'], ['Bitcoin above $120K on Dec 31?', 'Crypto · $8.1M', 0.31, 0.39, '−8'], ['Lakers beat the Celtics tonight?', 'NBA · Live Q3', 0.57, 0.51, '+6']].map(([q, m, p, g, d], i) => `
    <div class="pad" style="margin-top:${i ? 10 : 14}px"><div class="card">
      <div class="row sp" style="align-items:flex-start"><div><div class="q">${q}</div><div class="mute s">${m}</div></div><div style="text-align:right"><div class="num">${Math.round(p * 100)}%</div><div class="s ${d[0] === '+' ? 'up' : 'dn'}">${d} pts</div></div></div>
      <div style="margin-top:14px">${slab({ w: 322, h: 10, p, ghost: g })}</div>
    </div></div>`).join('')}
  ${nav(0)}
</div>`;

const market = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40">‹</div><div class="gl pill2"><span>☆</span><span>⤴</span></div></div>
  <div class="pad" style="margin-top:18px"><div class="mute s">Economy · Resolves Jan 29</div>
    <div class="title">Will the Fed cut rates in January?</div></div>
  <div class="pad row" style="margin-top:20px;align-items:flex-end;gap:14px"><div class="hero">62<span class="pct">%</span></div><div style="padding-bottom:12px"><div class="up s">▲ 14 pts this week</div><div class="mute s">chance of Yes</div></div></div>
  <div class="pad" style="margin-top:10px">${slab({ w: 354, h: 56, p: 0.62, ghost: 0.48, r: 20 })}
    <div class="row sp mute xs" style="margin-top:8px"><span>Yes 62¢</span><span>Dashed: a week ago</span><span>No 39¢</span></div></div>
  <div class="pad" style="margin-top:22px">${field(354, 130, series(9, 26, 0.46, 0.62, 0.05), 0.38, 0.68, 18)}</div>
  <div class="pad row sp segs"><span>1D</span><b>1W</b><span>1M</span><span>All</span></div>
  <div class="pad row" style="gap:10px;margin-top:18px">
    <div class="stat"><span class="mute xs">Volume</span><b>$12.4M</b></div><div class="stat"><span class="mute xs">Traders</span><b>38.2K</b></div><div class="stat"><span class="mute xs">Spread</span><b>1¢</b></div></div>
  <div class="dock"><div class="dbtn yes"><span>Buy Yes</span><b>62¢</b></div><div class="dbtn no"><span>Buy No</span><b>39¢</b></div></div>
</div>`;

const trade = `<div class="ph sheet">${sb()}
  <div class="grab"></div>
  <div class="pad row sp" style="margin-top:14px"><div><div class="mute s">Fed cuts rates in January?</div><div class="q" style="margin-top:2px">Buy <span class="up">Yes</span> at 62¢</div></div><div class="gl r34">✕</div></div>
  <div class="pad" style="margin-top:14px">${slab({ w: 354, h: 8, p: 0.62 })}</div>
  <div style="text-align:center;margin-top:34px"><div class="mute s">You spend</div><div class="amt">$250<span class="caret"></span></div><div class="mute s">403.2 shares · avg 62.0¢</div></div>
  <div class="pad" style="margin-top:22px"><div class="ticket">
    <div class="row sp"><span class="mute s">If Yes wins you get</span><span class="num up">$403.20</span></div>
    <div class="perf"></div>
    <div class="row sp xs mute"><span>Profit <b class="ink">+$153.20</b></span><span>Return <b class="ink">1.61×</b></span><span>Fee <b class="ink">$0.42</b></span></div></div></div>
  <div class="pad row" style="gap:8px;margin-top:16px">${['$50', '$100', '$250', 'Max'].map((a, i) => `<div class="qa ${i === 2 ? 'on' : ''}">${a}</div>`).join('')}</div>
  <div class="pad keys">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '⌫'].map((k) => `<div>${k}</div>`).join('')}</div>
  <div class="pad"><div class="hold"><div class="fill"></div><span>Hold to buy Yes</span><svg class="ring" width="26" height="26"><circle cx="13" cy="13" r="10" fill="none" stroke="rgba(255,255,255,.3)" stroke-width="2.5"/><circle cx="13" cy="13" r="10" fill="none" stroke="#fff" stroke-width="2.5" stroke-dasharray="26 63" stroke-linecap="round" transform="rotate(-90 13 13)"/></svg></div></div>
</div>`;

const live = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40">‹</div><div class="livepill"><i></i>Q4 · 2:14</div><div class="gl r40">☆</div></div>
  <div class="pad row sp" style="margin-top:30px;align-items:flex-end">
    <div><div class="team"><span class="crest" style="background:#552583"></span>Lakers</div><div class="score">104</div></div>
    <div class="mute s" style="padding-bottom:18px">—</div>
    <div style="text-align:right"><div class="team" style="justify-content:flex-end">Celtics<span class="crest" style="background:#007A33"></span></div><div class="score dim">98</div></div></div>
  <div class="pad" style="margin-top:18px">${slab({ w: 354, h: 72, p: 0.71, ghost: 0.57, r: 24 })}
    <div class="row sp" style="margin-top:10px"><div><span class="num">71%</span><span class="mute s"> win</span></div><div class="mute xs">Tip-off 57%</div><div><span class="num dim">29%</span></div></div></div>
  <div class="pad" style="margin-top:26px"><div class="lab">Last plays</div>
    ${[['2:14', 'Reaves 3-pointer', 'LAL', '+4 pts', 1], ['2:41', 'Tatum free throws', 'BOS', '−1 pt', 0], ['3:05', 'James layup', 'LAL', '+2 pts', 1]].map(([t, d, tm, m, u]) => `<div class="play"><span class="mute xs w40">${t}</span><span style="flex:1">${d}</span><span class="xs ${u ? 'up' : 'dn'}">${m}</span></div>`).join('')}</div>
  <div class="dock"><div class="dbtn" style="background:#1F1A33;color:${C.lilac};box-shadow:inset 0 0 0 1px rgba(167,151,255,.35)"><span>Lakers</span><b>71¢</b></div><div class="dbtn" style="background:${C.well};color:${C.ink};box-shadow:inset 0 0 0 1px ${C.hair}"><span>Celtics</span><b>30¢</b></div></div>
</div>`;

const portfolio = `<div class="ph">${sb()}
  <div class="pad" style="margin-top:22px"><div class="title" style="font-size:30px">Portfolio</div></div>
  <div class="pad" style="margin-top:18px"><div class="lab">Positions worth</div><div class="big" style="font-size:46px">$842<span class="cents">.60</span></div>
    <div class="row" style="gap:10px;margin-top:4px"><span class="up s">▲ $96.40 unrealised</span><span class="mute s">· $441.60 cash</span></div></div>
  <div class="pad" style="margin-top:18px">${slab({ w: 354, h: 14, segs: [38, 24, 18, 12, 8], sel: 0, r: 7 })}
    <div class="row mute xs" style="gap:14px;margin-top:8px"><span><i class="dot" style="background:${C.lilac}"></i>Fed Jan</span><span><i class="dot" style="background:#E9E9EE"></i>Lakers</span><span><i class="dot" style="background:#8D8D97"></i>BTC</span><span>+2</span></div></div>
  <div class="pad row" style="gap:10px;margin-top:20px"><div class="act prim">＋ Deposit</div><div class="act">↗ Withdraw</div></div>
  ${[['Fed cuts rates in January?', 'Yes · 403 shares', 0.62, 0.48, '+$56.40', 1], ['Lakers beat the Celtics?', 'Lakers · 220 shares', 0.71, 0.57, '+$30.80', 1]].map(([q, s, p, e, pl, u], i) => `
    <div class="pad" style="margin-top:${i ? 10 : 18}px"><div class="card">
      <div class="row sp" style="align-items:flex-start"><div><div class="q">${q}</div><div class="mute s">${s}</div></div><div style="text-align:right"><div class="num">${Math.round(p * 100)}¢</div><div class="s ${u ? 'up' : 'dn'}">${pl}</div></div></div>
      <div style="margin-top:12px">${slab({ w: 322, h: 8, p, ghost: e })}</div>
      <div class="row sp mute xs" style="margin-top:6px"><span>Dashed: your entry ${Math.round(e * 100)}¢</span><span>Now ${Math.round(p * 100)}¢</span></div>
    </div></div>`).join('')}
  ${nav(3)}
</div>`;

const principles = [
  ['One shape', 'Every probability is drawn as the mark: a rounded slab, cut where the market is. The same cut is a chance, a game, a position, a portfolio.'],
  ['Where it was', 'A dashed line is always the past: a week ago, tip-off, your entry. You read the move at a glance, before any number.'],
  ['One headline', 'Each screen has one number set huge in Allo Display. Everything else is quiet: three text sizes, Medium at most.'],
  ['Ink and one light', 'Lilac means the market or you. Green and red only mean Yes and No, or up and down. Never decoration.'],
  ['Glass for chrome', 'Liquid Glass only floats: back, dock, nav. Content is matte with hairlines, so glass always means "touch me".'],
  ['Deliberate money', 'Money moves on a hold, with a haptic that rises. The receipt prints. Browsing is instant, spending is never accidental.'],
];

const html = `<!doctype html><html><head><style>
@font-face{font-family:AT;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0}body{background:#040405;font-family:AT;color:${C.ink};padding:64px 56px 64px;width:2400px;-webkit-font-smoothing:antialiased}
.top{display:flex;gap:56px;align-items:flex-start}.intro{width:520px}
.kick{color:${C.lilac};font:500 15px AT}.h1{font:600 64px/1.02 AD;letter-spacing:-.035em;margin-top:14px}.lede{color:#9A9AA4;font-size:18px;line-height:1.5;margin-top:18px}
.prin{display:grid;grid-template-columns:repeat(3,1fr);gap:18px;flex:1}.pc{background:#0D0D10;border:1px solid #1C1C21;border-radius:24px;padding:22px 22px 24px}
.pc .n{font:600 13px AD;color:${C.lilac}}.pc h3{font:600 21px AD;letter-spacing:-.01em;margin-top:10px}.pc p{color:#9A9AA4;font-size:14.5px;line-height:1.5;margin-top:8px}
.screens{display:flex;justify-content:space-between;margin-top:64px}.cap{margin-top:20px;width:390px}.cap h4{font:600 19px AD}.cap p{color:#8D8D97;font-size:14.5px;line-height:1.5;margin-top:6px}
.ph{width:390px;height:844px;background:${C.bg};border-radius:54px;overflow:hidden;position:relative;box-shadow:0 0 0 1.5px #202026,0 40px 80px rgba(0,0,0,.6)}
.sheet{background:#0E0E11}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 32px 0;height:52px;font:600 16px AT}.isl{width:122px;height:35px;background:#000;border-radius:20px}.sig{font-size:11px;letter-spacing:1px}
.pad{padding:0 18px}.row{display:flex;align-items:center}.sp{justify-content:space-between}
.lab{color:${C.ink3};font-size:13px;margin-bottom:6px}.mute{color:${C.ink2}}.s{font-size:13.5px}.xs{font-size:12px}.ink{color:${C.ink};font-weight:500}
.up{color:${C.yesInk}}.dn{color:${C.noInk}}.dim{color:${C.ink3}}
.big{font:600 52px/1 AD;letter-spacing:-.04em;font-variant-numeric:tabular-nums}.cents{font-size:.5em;color:${C.ink3};letter-spacing:-.02em;margin-left:2px}
.hero{font:600 112px/.86 AD;letter-spacing:-.06em}.pct{font-size:.42em;color:${C.ink3};margin-left:4px;letter-spacing:-.02em}
.title{font:600 26px/1.15 AD;letter-spacing:-.02em;margin-top:6px}.h2{font:600 19px AD}
.q{font:500 15.5px/1.3 AT}.num{font:600 20px AD;letter-spacing:-.02em;font-variant-numeric:tabular-nums}
.delta{font-size:14px}
.avatar{width:34px;height:34px;border-radius:17px;background:conic-gradient(from 200deg,${C.lilac},#2A2440,${C.lilac})}
.card{background:${C.panel};border-radius:24px;padding:16px;border:1px solid #1A1A1F}
.gl{background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.11);display:flex;align-items:center;justify-content:center;color:${C.ink}}
.r40{width:42px;height:42px;border-radius:21px;font-size:20px}.r34{width:34px;height:34px;border-radius:17px;font-size:13px;color:${C.ink2}}.pill2{height:42px;border-radius:21px;padding:0 16px;gap:18px}
.segs{margin-top:10px;color:${C.ink3};font-size:13.5px}.segs>*{padding:6px 14px;border-radius:14px}.segs b{background:${C.well};color:${C.ink};font-weight:500}
.stat{flex:1;background:${C.panel};border-radius:18px;padding:12px 14px;display:flex;flex-direction:column;gap:4px;border:1px solid #1A1A1F}.stat b{font:600 17px AD}
.dock{position:absolute;left:12px;right:12px;bottom:26px;display:flex;gap:8px;padding:8px;border-radius:34px;background:rgba(20,20,24,.7);border:1px solid rgba(255,255,255,.1);backdrop-filter:blur(30px);box-shadow:0 20px 40px rgba(0,0,0,.5)}
.dbtn{flex:1;height:56px;border-radius:28px;display:flex;align-items:center;justify-content:space-between;padding:0 20px;font:500 16px AT}.dbtn b{font:600 17px AD}
.dbtn.yes{background:${C.yesTint};color:${C.yesInk};box-shadow:inset 0 0 0 1px rgba(74,222,128,.3)}.dbtn.no{background:${C.noTint};color:${C.noInk};box-shadow:inset 0 0 0 1px rgba(255,107,111,.3)}
.nav{position:absolute;left:14px;right:14px;bottom:24px;display:flex;align-items:center;gap:8px}
.nav>div:not(.srch){flex:1}.nav{background:none}.nav::before{content:'';position:absolute;left:0;right:66px;top:0;bottom:0;border-radius:32px;background:rgba(22,22,26,.72);border:1px solid rgba(255,255,255,.1);backdrop-filter:blur(30px)}
.nav>div{position:relative;height:62px;display:flex;flex-direction:column;align-items:center;justify-content:center;font-size:19px;color:${C.ink3};gap:2px}.nav span{font-size:10.5px}
.nav>.on{color:${C.ink}}.nav>.on::before{content:'';position:absolute;inset:6px 4px;border-radius:26px;background:rgba(255,255,255,.09);z-index:-1}
.srch{width:58px;height:58px!important;flex:none!important;border-radius:29px;background:rgba(22,22,26,.72);border:1px solid rgba(255,255,255,.1);color:${C.ink}!important;font-size:22px!important}
.grab{width:40px;height:5px;border-radius:3px;background:#34343B;margin:6px auto 0}
.amt{font:600 72px/1.05 AD;letter-spacing:-.05em;margin:4px 0}.caret{display:inline-block;width:3px;height:56px;background:${C.lilac};margin-left:6px;vertical-align:-4px;border-radius:2px;box-shadow:0 0 12px ${C.lilac}}
.ticket{background:${C.panel};border-radius:22px;padding:16px 18px;border:1px solid #1A1A1F}.perf{height:1px;margin:14px -18px;background:repeating-linear-gradient(90deg,#34343B 0 5px,transparent 5px 10px)}
.qa{flex:1;height:38px;border-radius:19px;background:${C.panel};display:flex;align-items:center;justify-content:center;font:500 14px AT;color:${C.ink2};border:1px solid #1A1A1F}.qa.on{background:${C.ink};color:${C.bg};border-color:${C.ink}}
.keys{display:grid;grid-template-columns:repeat(3,1fr);margin-top:8px}.keys div{height:48px;display:flex;align-items:center;justify-content:center;font:500 25px AT}
.hold{height:60px;border-radius:30px;background:#123A22;position:relative;overflow:hidden;display:flex;align-items:center;justify-content:center;font:500 17px AT;color:#fff;margin-top:4px}
.hold .fill{position:absolute;left:0;top:0;bottom:0;width:42%;background:linear-gradient(90deg,#15803D,${C.yes});box-shadow:8px 0 24px rgba(74,222,128,.45)}.hold span{position:relative}.ring{position:absolute;right:16px}
.livepill{height:34px;border-radius:17px;background:${C.noTint};color:${C.noInk};display:flex;align-items:center;gap:8px;padding:0 14px;font:500 14px AT}.livepill i{width:7px;height:7px;border-radius:4px;background:${C.noInk};box-shadow:0 0 8px ${C.noInk}}
.team{display:flex;align-items:center;gap:8px;font:500 16px AT;color:${C.ink2}}.crest{width:22px;height:22px;border-radius:11px;display:inline-block}
.score{font:600 92px/.95 AD;letter-spacing:-.06em;font-variant-numeric:tabular-nums;margin-top:6px}
.play{display:flex;align-items:center;gap:10px;padding:13px 0;border-bottom:1px solid ${C.rule};font-size:15px}.w40{width:40px}
.dot{display:inline-block;width:7px;height:7px;border-radius:4px;margin-right:5px}
.act{flex:1;height:50px;border-radius:25px;background:${C.panel};border:1px solid #1A1A1F;display:flex;align-items:center;justify-content:center;font:500 15.5px AT}.act.prim{background:${C.ink};color:${C.bg};border-color:${C.ink}}
</style></head><body>
<div class="top"><div class="intro"><div class="kick">Pulse design language · proposal</div><div class="h1">The cut.</div>
<div class="lede">Pulse's mark is a circle cut where the odds are. This language makes that cut the only shape in the app, so every screen reads the same way: how big the lilac is, and where the dashed line was.</div></div>
<div class="prin">${principles.map(([t, p], i) => `<div class="pc"><div class="n">0${i + 1}</div><h3>${t}</h3><p>${p}</p></div>`).join('')}</div></div>
<div class="screens">${[[home, 'Home', 'Your money as one headline and a line that beats at now. Markets moving are cuts with a ghost of yesterday.'],
  [market, 'Market', 'The chance huge, the cut under it, a week-ago ghost. The chart is the same lilac, rising to the price through time.'],
  [trade, 'Trade', 'Its own keypad, a perforated ticket of what you win, and hold to buy: the bar fills, the haptic rises, the receipt prints.'],
  [live, 'Live game', 'The score is the headline. The cut is the win chance, the ghost is tip-off, and each play says how far it moved the market.'],
  [portfolio, 'Portfolio', 'One cut split into your positions. Each position shows your entry as the ghost, so profit reads as distance.']]
  .map(([s, t, p]) => `<div>${s}<div class="cap"><h4>${t}</h4><p>${p}</p></div></div>`).join('')}</div>
</body></html>`;

(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 2400, height: 400 }, deviceScaleFactor: SCALE });
  await p.setContent(html); await p.evaluate(() => document.fonts.ready);
  await p.screenshot({ path: path.join(OUT, 'pulse-design-language.png'), fullPage: true }); await b.close(); console.log('ok');
})();
