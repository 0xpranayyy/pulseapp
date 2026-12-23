// Premium UI ideas board: today vs proposed, for discussion only.
// OUT=dir node premium-ideas.js → OUT/premium-ideas.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

const C = { canvas: '#0B0B0D', card: '#161619', well: '#1E1E22', line: '#2A2A30', hair: '#34343B', ink: '#F4F4F6',
  ink2: '#A3A3AD', ink3: '#8A8A94', lilac: '#A797FF', yes: '#16A34A', yesInk: '#4ADE80', yesTint: '#10291A',
  no: '#E5484D', noInk: '#FF6B6F', noTint: '#35161A' };

// A smooth line through points, as an SVG path (Catmull-Rom → Bézier).
function smooth(pts) {
  let d = `M${pts[0][0]},${pts[0][1]}`;
  for (let i = 0; i < pts.length - 1; i++) {
    const p0 = pts[i - 1] || pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] || p2;
    const c1 = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6];
    const c2 = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6];
    d += ` C${c1[0].toFixed(1)},${c1[1].toFixed(1)} ${c2[0].toFixed(1)},${c2[1].toFixed(1)} ${p2[0]},${p2[1]}`;
  }
  return d;
}
function series(seed, n, base, amp, drift) {
  let s = seed, v = base; const out = [];
  for (let i = 0; i < n; i++) { s = (s * 9301 + 49297) % 233280; v += (s / 233280 - 0.5) * amp + drift; out.push(v); }
  return out;
}
function chart(w, h) {
  const n = 40, xs = (i) => 8 + i * (w - 52) / (n - 1), ys = (v) => h - 14 - (v - 0.1) * (h - 28) / 0.25;
  const lead = series(7, n, 0.24, 0.035, 0.0016), b = series(3, n, 0.2, 0.025, 0.0004), c = series(11, n, 0.24, 0.03, -0.0011);
  const P = (arr) => arr.map((v, i) => [xs(i), +ys(Math.max(0.11, Math.min(0.34, v))).toFixed(1)]);
  const L = P(lead), Bp = P(b), Cp = P(c);
  const sx = xs(27), sy = L[27][1];
  return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">
    <defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${C.lilac}" stop-opacity=".28"/><stop offset="1" stop-color="${C.lilac}" stop-opacity="0"/></linearGradient></defs>
    ${[0.15, 0.2, 0.25, 0.3].map((v) => `<line x1="8" x2="${w - 44}" y1="${ys(v)}" y2="${ys(v)}" stroke="${C.line}" stroke-dasharray="2 4"/><text x="${w - 36}" y="${ys(v) + 4}" fill="${C.ink3}" font-size="11">${Math.round(v * 100)}%</text>`).join('')}
    <path d="${smooth(Cp)}" fill="none" stroke="#5C5C66" stroke-width="1.6"/>
    <path d="${smooth(Bp)}" fill="none" stroke="#8C8C96" stroke-width="1.6"/>
    <path d="${smooth(L)} L${L[n - 1][0]},${h} L${L[0][0]},${h} Z" fill="url(#g)"/>
    <path d="${smooth(L)}" fill="none" stroke="${C.lilac}" stroke-width="2.4" stroke-linecap="round"/>
    <line x1="${sx}" x2="${sx}" y1="6" y2="${h - 6}" stroke="${C.ink}" stroke-opacity=".35"/>
    <circle cx="${sx}" cy="${sy}" r="5.5" fill="${C.canvas}" stroke="${C.lilac}" stroke-width="2.5"/>
    <g transform="translate(${sx - 46},2)"><rect width="92" height="22" rx="11" fill="${C.well}"/><text x="46" y="15" fill="${C.ink}" font-size="11.5" text-anchor="middle">Dec 22 · 06:00</text></g>
    <circle cx="${L[n - 1][0]}" cy="${L[n - 1][1]}" r="4" fill="${C.lilac}"/><circle cx="${L[n - 1][0]}" cy="${L[n - 1][1]}" r="10" fill="${C.lilac}" fill-opacity=".2"/>
  </svg>`;
}

const status = `<div class="sb"><span>9:41</span><span class="isl"></span><span>●●● ◔ ▮</span></div>`;

const market = `<div class="ph">${status}
  <div class="row pad" style="justify-content:space-between;margin-top:6px"><div class="glass r40">‹</div><div class="glass" style="width:92px;height:40px;border-radius:20px;display:flex;justify-content:space-around;align-items:center">☆<span>···</span></div></div>
  <div class="pad" style="margin-top:14px"><div class="row" style="gap:8px;color:${C.ink2};font-size:13px"><div class="art" style="background:#3B2F5C"></div>Tech & science · $3.7M traded</div>
  <div style="font:600 23px/1.2 AlloD;margin-top:10px">Which AI companies default before 2028?</div>
  <div class="row" style="align-items:baseline;gap:10px;margin-top:14px"><span class="hero">30%</span><span style="color:${C.ink2};font-size:14px">Nscale<br><span style="color:${C.noInk}">▾ 2 pts today</span></span></div>
  <div class="row" style="gap:8px;margin-top:4px;color:${C.ink2};font-size:13px"><span class="sw" style="background:${C.lilac}"></span>Nscale 30%<span class="sw" style="background:#8C8C96;margin-left:8px"></span>Applied Digital 23%<span class="sw" style="background:#5C5C66;margin-left:8px"></span>+2</div></div>
  <div style="margin:8px 0 0 12px">${chart(370, 210)}</div>
  <div class="seg pad"><span>1H</span><span>6H</span><b>1D</b><span>1W</span><span>1M</span><span>All</span></div>
  <div class="pad" style="margin-top:14px">
    ${[['Nscale', 30, 1], ['Applied Digital', 23, 0], ['Lambda', 21, 0]].map(([n, p, on]) => `<div class="oc ${on ? 'on' : ''}"><div><div style="font-size:16px">${n}</div><div class="bar"><i style="width:${p * 2.6}%;background:${on ? C.lilac : C.ink2}"></i></div></div><div style="font:600 20px AlloD">${p}%</div></div>`).join('')}
  </div>
  <div class="dock"><div class="buy yes">Buy Yes<small>30¢</small></div><div class="buy no">Buy No<small>71¢</small></div></div>
</div>`;

const trade = `<div class="ph">${status}
  <div class="grab"></div>
  <div class="pad row" style="gap:10px;margin-top:8px"><div class="art" style="width:40px;height:40px;background:#3B2F5C"></div><div><div style="font-size:15px">Nscale</div><div style="color:${C.ink2};font-size:13px">Which AI companies default before 2028?</div></div></div>
  <div class="pad" style="margin-top:14px"><div class="tabs"><b style="background:${C.yesTint};color:${C.yesInk}">Yes 30¢</b><span>No 71¢</span></div></div>
  <div style="text-align:center;margin-top:26px;color:${C.ink2};font-size:14px">You spend</div>
  <div style="text-align:center;font:600 64px/1.1 AlloD;letter-spacing:-2px">$25<span class="caret"></span></div>
  <div style="text-align:center;color:${C.ink2};font-size:14px;margin-top:2px">≈ <span style="color:${C.ink}">82.6 shares</span> · avg 30.3¢</div>
  <div class="pad" style="margin-top:18px"><div class="payout"><div><small>If Nscale wins</small><b style="color:${C.yesInk}">$82.60</b></div><div><small>Profit</small><b>+$57.60</b></div><div><small>Return</small><b>3.3×</b></div></div></div>
  <div class="pad row" style="gap:8px;margin-top:14px">${['$10', '$25', '$50', 'Max'].map((a, i) => `<div class="chip ${i == 1 ? 'on' : ''}">${a}</div>`).join('')}</div>
  <div class="pad keys">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'].map((k) => `<div>${k}</div>`).join('')}</div>
  <div class="pad" style="margin-top:6px"><div class="hold"><i></i><span>Hold to buy</span></div><div style="text-align:center;color:${C.ink3};font-size:12px;margin-top:8px">Fee $0.05 · Signed on this iPhone</div></div>
</div>`;

const browse = `<div class="ph">${status}
  <div class="pad" style="font:600 32px AlloD;margin-top:18px">Search</div>
  <div class="pad"><div class="search">⌕ <span>Search markets</span></div></div>
  <div class="pad row" style="gap:8px;margin-top:12px">${['Trending', 'New', 'Politics', 'Sports', 'Crypto'].map((t, i) => `<div class="chip ${i == 0 ? 'on' : ''}" style="flex:none;padding:0 14px">${t}</div>`).join('')}</div>
  ${[['Which AI companies default before 2028?', 'Tech & science · $748K · 1y left', '#3B2F5C', [['Nscale', 30, 2], ['Applied Digital', 23, 0], ['CoreWeave', 21, -1]]],
     ['French Presidential Election Winner', 'World · $672K · 3mo left', '#2F3B5C', [['Marine Le Pen', 48, 1], ['Jordan Bardella', 27, 0]]]].map(([q, m, col, rows]) => `
    <div class="pad" style="margin-top:18px"><div class="mk">
      <div class="row" style="gap:12px"><div class="art" style="width:44px;height:44px;background:${col}"></div><div><div style="font-size:16px;line-height:1.25">${q}</div><div style="color:${C.ink3};font-size:12.5px;margin-top:3px">${m}</div></div></div>
      ${rows.map(([n, p, d]) => `<div class="mr"><span style="flex:1">${n}</span>${d ? `<span style="font-size:12px;color:${d > 0 ? C.yesInk : C.noInk};margin-right:8px">${d > 0 ? '▲' : '▼'}${Math.abs(d)}</span>` : ''}<span class="pc">${p}%</span><span class="yn">Yes ${p}¢</span></div>`).join('')}
    </div></div>`).join('')}
</div>`;

const orders = `<div class="ph">${status}
  <div class="pad" style="font:600 32px AlloD;margin-top:18px">Activity</div>
  <div class="pad"><div class="tabs"><b>Open orders · 3</b><span>History</span></div></div>
  ${[['Will Bitcoin dip to $40,000 in December?', 'Buy Yes', 9, 20, 0, 12, C.yesInk], ['Will JD Vance win the 2028 election?', 'Buy Yes', 2, 50, 24.5, 2.4, C.yesInk], ['US x Iran ceasefire through Dec 31?', 'Sell Yes', 88, 20, 0, 84, C.noInk]].map(([q, side, px, size, filled, mkt, col]) => {
    const pct = filled / size, r = 17, circ = 2 * Math.PI * r;
    return `<div class="pad" style="margin-top:12px"><div class="ord">
      <svg width="44" height="44"><circle cx="22" cy="22" r="${r}" fill="none" stroke="${C.hair}" stroke-width="4"/><circle cx="22" cy="22" r="${r}" fill="none" stroke="${C.lilac}" stroke-width="4" stroke-linecap="round" stroke-dasharray="${circ * pct} ${circ}" transform="rotate(-90 22 22)"/><text x="22" y="26" text-anchor="middle" fill="${C.ink}" font-size="11">${Math.round(pct * 100)}%</text></svg>
      <div style="flex:1;min-width:0"><div style="font-size:15px;line-height:1.25">${q}</div>
      <div style="font-size:13px;margin-top:4px"><span style="color:${col}">${side}</span><span style="color:${C.ink2}"> · ${size} at ${px}¢ · ${filled ? filled + ' filled' : 'waiting'}</span></div>
      <div class="ladder"><i style="left:${Math.min(92, px)}%"></i><b style="left:${Math.min(92, mkt)}%"></b></div>
      <div style="color:${C.ink3};font-size:11.5px;margin-top:4px">Market ${mkt}¢ · you're ${+Math.abs(mkt - px).toFixed(1)}¢ ${px < mkt ? 'below' : 'above'} it</div></div>
      <div class="x">✕</div></div></div>`; }).join('')}
  <div class="pad" style="color:${C.ink3};font-size:12.5px;margin-top:14px;text-align:center">Swipe left to cancel · Hold to change price</div>
</div>`;

const notes = [
  ['Market page', ['One colour story: the leading outcome is lilac, the rest step down in grey, instead of four unrelated hues.', 'Smooth line with a soft fill and a scrub cursor (date chip, haptic ticks, the big % follows your finger).', 'Outcomes become selectable rows; the buy dock floats on glass and never covers them.']],
  ['Trade sheet', ['Amount on its own keypad, no system keyboard.', 'The payout updates as you type: what you win, profit, and return.', 'Hold to buy: a press that fills, with a rising haptic and the receipt at the end. Harder to mis-tap than a button.']],
  ['Browsing', ['Rows lose the full red/green split bars and paired Yes/No pills on every line.', 'One price chip per outcome and a small move arrow; green and red only where they mean something.', 'Calmer cards, more markets per screen.']],
  ['Open orders', ['A fill ring instead of a Size/Filled/Remaining table.', 'A tiny price ladder: where your order sits against the market right now.', 'Swipe to cancel, hold to reprice.']],
];

const html = `<!doctype html><html><head><style>
@font-face{font-family:AlloT;src:url(${font('AlloText-Regular.woff2')})}
@font-face{font-family:AlloT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}
@font-face{font-family:AlloD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box}body{margin:0;background:#050506;font-family:AlloT;color:${C.ink};padding:48px 40px}
h1{font:600 34px AlloD;margin:0 0 6px}p.sub{color:#8A8A94;margin:0 0 34px;font-size:16px}
.grid{display:flex;gap:34px}.col{width:390px}
.ph{width:390px;height:844px;background:${C.canvas};border-radius:52px;overflow:hidden;position:relative;border:2px solid #232328}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 30px 0;font:600 16px AlloT;height:50px}.isl{width:120px;height:34px;background:#000;border-radius:20px}
.pad{padding:0 18px}.row{display:flex;align-items:center}
.glass{background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.12);backdrop-filter:blur(20px);color:${C.ink}}
.r40{width:40px;height:40px;border-radius:20px;display:flex;align-items:center;justify-content:center;font-size:22px}
.art{width:22px;height:22px;border-radius:7px}
.hero{font:600 60px/1 AlloD;letter-spacing:-2px}
.sw{width:8px;height:8px;border-radius:4px;display:inline-block}
.seg{display:flex;justify-content:space-between;color:${C.ink3};font-size:13.5px;margin-top:4px}.seg b{background:${C.well};color:${C.ink};padding:5px 12px;border-radius:14px;font-weight:500}.seg span{padding:5px 8px}
.oc{display:flex;justify-content:space-between;align-items:center;padding:12px 14px;border-radius:18px;margin-bottom:6px}.oc>div:first-child{flex:1;margin-right:16px}
.oc.on{background:${C.card};box-shadow:inset 0 0 0 1px rgba(167,151,255,.35)}
.bar{height:4px;background:${C.hair};border-radius:2px;margin-top:8px}.bar i{display:block;height:100%;border-radius:2px}
.dock{position:absolute;left:14px;right:14px;bottom:28px;display:flex;gap:10px;padding:8px;border-radius:32px;background:rgba(22,22,25,.72);border:1px solid rgba(255,255,255,.1);backdrop-filter:blur(24px)}
.buy{flex:1;height:52px;border-radius:26px;display:flex;align-items:center;justify-content:center;gap:8px;font:500 16px AlloT}.buy small{font-size:15px;opacity:.85}
.buy.yes{background:${C.yesTint};color:${C.yesInk};box-shadow:inset 0 0 0 1px rgba(74,222,128,.28)}.buy.no{background:${C.noTint};color:${C.noInk};box-shadow:inset 0 0 0 1px rgba(255,107,111,.28)}
.grab{width:40px;height:5px;border-radius:3px;background:${C.hair};margin:4px auto 0}
.tabs{display:flex;background:${C.card};border-radius:16px;padding:4px}.tabs>*{flex:1;text-align:center;padding:9px 0;border-radius:12px;font-size:14px;font-weight:500}.tabs span{color:${C.ink2}}.tabs b{background:${C.well}}
.caret{display:inline-block;width:3px;height:52px;background:${C.lilac};margin-left:4px;vertical-align:-6px;border-radius:2px}
.payout{display:flex;background:${C.card};border-radius:20px;padding:14px 16px}.payout>div{flex:1}.payout small{display:block;color:${C.ink2};font-size:12px;margin-bottom:4px}.payout b{font:600 18px AlloD}
.chip{flex:1;height:36px;border-radius:18px;background:${C.card};display:flex;align-items:center;justify-content:center;font-size:14px;color:${C.ink2}}.chip.on{background:${C.ink};color:${C.canvas}}
.keys{display:grid;grid-template-columns:repeat(3,1fr);gap:2px;margin-top:12px}.keys div{height:50px;display:flex;align-items:center;justify-content:center;font:500 24px AlloT}
.hold{height:58px;border-radius:29px;background:${C.yes};position:relative;overflow:hidden;display:flex;align-items:center;justify-content:center;font:500 17px AlloT}.hold i{position:absolute;left:0;top:0;bottom:0;width:38%;background:rgba(255,255,255,.22)}.hold span{position:relative}
.search{height:46px;border-radius:23px;background:${C.card};display:flex;align-items:center;gap:10px;padding:0 16px;color:${C.ink3};font-size:16px;margin-top:12px}
.mk{background:${C.card};border-radius:26px;padding:16px}.mr{display:flex;align-items:center;margin-top:12px;font-size:15px}
.pc{font:600 16px AlloD;width:46px;text-align:right;margin-right:10px}.yn{font-size:13px;background:${C.well};padding:6px 10px;border-radius:14px;color:${C.ink}}
.ord{display:flex;gap:12px;background:${C.card};border-radius:22px;padding:14px;align-items:flex-start}
.ladder{position:relative;height:4px;background:${C.hair};border-radius:2px;margin-top:10px}.ladder i{position:absolute;top:-3px;width:10px;height:10px;border-radius:5px;background:${C.lilac};margin-left:-5px}.ladder b{position:absolute;top:-5px;width:2px;height:14px;background:${C.ink};margin-left:-1px}
.x{width:28px;height:28px;border-radius:14px;background:${C.well};display:flex;align-items:center;justify-content:center;font-size:12px;color:${C.ink2}}
.note{margin-top:22px}.note h3{font:600 20px AlloD;margin:0 0 10px}.note li{color:#B4B4BD;font-size:15px;line-height:1.45;margin-bottom:6px}.note ul{padding-left:18px;margin:0}
</style></head><body>
<h1>Pulse: premium pass. Ideas for discussion</h1><p class="sub">Proposed, not built. Real brand colours and type, sample data.</p>
<div class="grid">${[market, trade, browse, orders].map((ph, i) => `<div class="col">${ph}<div class="note"><h3>${notes[i][0]}</h3><ul>${notes[i][1].map((t) => `<li>${t}</li>`).join('')}</ul></div></div>`).join('')}</div>
</body></html>`;

(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 4 * 390 + 3 * 34 + 80, height: 1000 }, deviceScaleFactor: SCALE });
  await p.setContent(html); await p.evaluate(() => document.fonts.ready);
  await p.screenshot({ path: path.join(OUT, 'premium-ideas.png'), fullPage: true }); await b.close();
  console.log('ok');
})();
