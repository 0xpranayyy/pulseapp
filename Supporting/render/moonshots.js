// Five moonshots for prediction markets, all in Pulse's own language.
// Discussion only. OUT=dir SCALE=2 node moonshots.js → OUT/pulse-moonshots.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
const C = { bg: '#09090B', panel: '#131316', well: '#1B1B1F', rule: '#232328', hair: '#2E2E35', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#76767F',
  lilac: '#A797FF', deep: '#6F5FD9', yesInk: '#4ADE80', noInk: '#FF6B6F', yes: '#16A34A' };
let n = 0; const uid = () => 'u' + (n++);
function rnd(seed) { let s = seed; return () => { s = (s * 9301 + 49297) % 233280; return s / 233280; }; }
const sb = () => `<div class="sb"><span>9:41</span><span class="isl"></span><span style="font-size:11px">▮▮▮ ◠ ▭</span></div>`;
function mark(size, p, { left = C.ink, right = C.lilac, gap = .042 } = {}) {
  const k = uid(), cut = size * p, g = size * gap / 2;
  return `<svg width="${size}" height="${size}"><defs><clipPath id="${k}"><circle cx="${size / 2}" cy="${size / 2}" r="${size / 2}"/></clipPath></defs><g clip-path="url(#${k})"><rect width="${cut - g}" height="${size}" fill="${left}"/><rect x="${cut + g}" width="${size}" height="${size}" fill="${right}"/></g></svg>`;
}

// ===== 1. Conviction: drag the cut to what you believe.
const S = 300, mk = .62, me = .75;
const conviction = `<div class="ph">${sb()}
  <div class="pad row sp" style="margin-top:8px"><div class="gl r40">‹</div><div class="pill">Conviction mode</div><div class="gl r40">☆</div></div>
  <div class="pad c" style="margin-top:16px"><div class="mute s">Economy · Resolves Jan 29</div><div class="t24">Will the Fed cut rates in January?</div></div>
  <div style="position:relative;width:390px;height:360px;margin-top:10px">
    <svg width="390" height="360" style="position:absolute;inset:0"><defs>
      <clipPath id="cv"><circle cx="195" cy="180" r="${S / 2}"/></clipPath>
      <pattern id="hatch" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="8" height="8" fill="${C.lilac}"/><rect width="3" height="8" fill="#C9BEFF"/></pattern>
      <filter id="gw" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="14"/></filter></defs>
      <circle cx="${45 + S * (mk + me) / 2}" cy="180" r="70" fill="${C.lilac}" opacity=".35" filter="url(#gw)"/>
      <g clip-path="url(#cv)">
        <rect x="45" y="30" width="${S * mk - 5}" height="${S}" fill="${C.ink}"/>
        <rect x="${45 + S * mk + 1}" y="30" width="${S * (me - mk) - 2}" height="${S}" fill="url(#hatch)"/>
        <rect x="${45 + S * me + 4}" y="30" width="${S}" height="${S}" fill="${C.well}"/>
      </g>
      <line x1="${45 + S * mk}" x2="${45 + S * mk}" y1="14" y2="346" stroke="${C.ink}" stroke-opacity=".6" stroke-dasharray="3 4"/>
      <line x1="${45 + S * me + 1}" x2="${45 + S * me + 1}" y1="10" y2="350" stroke="${C.lilac}" stroke-width="3" stroke-linecap="round"/>
      <circle cx="${45 + S * me + 1}" cy="10" r="13" fill="${C.lilac}"/><path d="M${45 + S * me - 5} 10 l-3 0 M${45 + S * me + 7} 10 l3 0" stroke="${C.bg}" stroke-width="2.4" stroke-linecap="round"/>
      <text x="${45 + S * mk - 8}" y="24" fill="${C.ink2}" font-size="11.5" text-anchor="end" font-family="AT">Market 62%</text>
    </svg></div>
  <div class="c"><div class="mute s">You think</div><div class="hero">75<span class="pct">%</span></div><div class="s"><span class="lil">13 points of edge</span><span class="mute"> · the market says 62%</span></div></div>
  <div class="pad" style="margin-top:16px"><div class="tk"><div class="row sp"><span class="mute s">Pulse suggests</span><b class="num">Buy Yes · $40</b></div><div class="row sp" style="margin-top:6px"><span class="mute s">If you're right, worth on average</span><b class="num up">+$8.40</b></div></div></div>
  <div class="pad" style="margin-top:12px"><div class="hold"><div class="fill" style="width:30%"></div><span>Hold to back your belief</span></div></div>
</div>`;

// ===== 2. Constellation: how events move together.
const nodes = [['Fed cuts in Jan', .62, 196, 360, 92, 1], ['Gold above $3K', .71, 82, 248, 52], ['BTC above $120K', .31, 306, 236, 58], ['Mortgages under 6%', .44, 96, 486, 46], ['S&P new high', .58, 300, 470, 54], ['Recession in 2026', .22, 200, 600, 40], ['Oil above $90', .35, 318, 640, 34], ['Dollar weakens', .66, 70, 640, 36]];
const edges = [[0, 1, ''], [0, 2, ''], [0, 3, '+0.9'], [0, 4, ''], [0, 5, '−0.5'], [4, 6, ''], [3, 7, '']];
const stars = (() => { const r = rnd(41); return Array.from({ length: 70 }, () => `<circle cx="${r() * 390}" cy="${r() * 844}" r="${r() * 1.1 + .2}" fill="#fff" opacity="${r() * .5 + .1}"/>`).join(''); })();
const constellation = `<div class="ph" style="background:radial-gradient(90% 60% at 50% 42%,#17132B,${C.bg} 70%)">
  <svg width="390" height="844" style="position:absolute;inset:0">${stars}
    ${edges.map(([a, b, l]) => { const A = nodes[a], B = nodes[b]; const mx = A[2] + (B[2] - A[2]) * .62, my = A[3] + (B[3] - A[3]) * .62; return `<line x1="${A[2]}" y1="${A[3]}" x2="${B[2]}" y2="${B[3]}" stroke="${a === 0 ? C.lilac : C.hair}" stroke-opacity="${a === 0 ? .55 : .8}" stroke-width="${a === 0 ? 1.5 : 1}"/>${l ? `<rect x="${mx - 18}" y="${my - 10}" width="36" height="20" rx="10" fill="#1E1A33"/><text x="${mx}" y="${my + 4}" fill="${l[0] === '−' ? C.noInk : C.lilac}" font-size="11" text-anchor="middle" font-family="AT">${l}</text>` : ''}`; }).join('')}
    <circle cx="196" cy="360" r="70" fill="${C.lilac}" opacity=".16"/><circle cx="196" cy="360" r="58" fill="none" stroke="${C.lilac}" stroke-opacity=".4" stroke-dasharray="2 4"/>
  </svg>
  ${nodes.map(([t, p, x, y, s, main]) => `<div style="position:absolute;left:${x - s / 2}px;top:${y - s / 2}px">${mark(s, p, { left: main ? C.ink : '#C9C9D1', right: main ? C.lilac : '#8F82D6' })}</div>
    <div style="position:absolute;left:${x - 70}px;width:140px;top:${y + s / 2 + 6}px;text-align:center;font-size:${main ? 13 : 11}px;color:${main ? C.ink : C.ink2}">${t} <b style="font-family:AD">${Math.round(p * 100)}%</b></div>`).join('')}
  <div style="position:relative">${sb()}<div class="pad" style="margin-top:12px"><div class="t28">Constellation</div><div class="mute s">How events move together, from real trading.</div></div></div>
  <div class="sheet"><div class="mute s">When the Fed cut gets likelier</div><div class="row sp" style="margin-top:8px"><span>Mortgages under 6%</span><b class="up">moves with it</b></div><div class="row sp" style="margin-top:6px"><span>Recession in 2026</span><b class="dn">moves against it</b></div></div>
</div>`;

// ===== 3. The future: a timeline of what happens next.
const items = [['Tonight', [['Lakers beat the Celtics', .71, 'Live']]], ['Friday', [['Jobs report above 150K', .54, '']]], ['Jan 29', [['Fed cuts rates', .62, ''], ['Apple above $250', .4, '']]], ['March', [['Oscars: best picture', .33, '']]], ['2026', [['GPT-6 released', .18, ''], ['Recession', .22, '']]], ['2028', [['Next US president', .29, '']]]];
let ty = 150; const tl = items.map(([d, ms], gi) => { const fade = 1 - gi * .11; const block = `<div style="position:absolute;left:18px;top:${ty}px;width:354px;opacity:${fade}">
  <div class="row" style="gap:12px"><div class="node ${gi === 0 ? 'now' : ''}"></div><div style="font:600 ${gi === 0 ? 20 : 17}px AD;${gi === 0 ? `color:${C.lilac}` : ''}">${d}</div></div>
  ${ms.map(([q, p, tag]) => `<div class="fcard">${mark(34, p)}<div style="flex:1"><div class="q">${q}</div>${tag ? `<div class="s" style="color:${C.noInk}">● ${tag}</div>` : ''}</div><div class="num">${Math.round(p * 100)}%</div></div>`).join('')}</div>`;
  ty += 46 + ms.length * 66 + gi * 4; return block; }).join('');
const future = `<div class="ph">${sb()}
  <div class="pad" style="margin-top:12px"><div class="t28">What happens next</div><div class="mute s">Every market, on the day it resolves.</div></div>
  <div style="position:absolute;left:31px;top:162px;bottom:0;width:2px;background:linear-gradient(${C.lilac},${C.lilac} 10%,${C.hair} 30%,transparent)"></div>
  ${tl}
  <div style="position:absolute;left:0;right:0;bottom:0;height:190px;background:linear-gradient(transparent,${C.bg} 70%)"></div>
  <div class="c mute s" style="position:absolute;left:0;right:0;bottom:26px">Scroll into the future ↓</div>
</div>`;

// ===== 4. Lock screen: the market lives outside the app.
const lock = `<div class="ph" style="background:radial-gradient(130% 80% at 20% 0%,#3A2F7A,#120F22 55%,#07060C)">
  <div style="position:absolute;left:50%;top:12px;transform:translateX(-50%);width:300px;height:76px;border-radius:38px;background:#000;display:flex;align-items:center;gap:12px;padding:0 18px">${mark(40, .71)}<div style="flex:1"><div style="font-size:12px;color:${C.ink2}">Lakers v Celtics · Q4 2:14</div><div style="font:600 18px AD">104 – 98 · <span class="lil">71%</span></div></div><div class="up s">▲4</div></div>
  <div class="c" style="margin-top:118px"><div style="font-size:17px;color:rgba(255,255,255,.75)">Tuesday 23 December</div><div style="font:600 104px/1 AD;letter-spacing:-.04em">9:41</div></div>
  <div class="row" style="gap:12px;padding:0 26px;margin-top:10px;justify-content:center">
    <div class="wdg">${mark(30, .62)}<div><div style="font:600 17px AD">62%</div><div style="font-size:10.5px;color:${C.ink2}">Fed Jan</div></div></div>
    <div class="wdg"><div style="font:600 17px AD" class="up">+$46</div><div style="font-size:10.5px;color:${C.ink2}">Today</div></div>
    <div class="wdg">${mark(30, .31)}<div><div style="font:600 17px AD">31%</div><div style="font-size:10.5px;color:${C.ink2}">BTC</div></div></div></div>
  <div class="la"><div class="row sp"><div class="row" style="gap:8px">${mark(22, .5)}<span style="font:500 14px AT">Pulse · Live</span></div><span class="s" style="color:${C.noInk}">● Q4 2:14</span></div>
    <div class="row sp" style="margin-top:12px;align-items:flex-end"><div><div class="mute s">Lakers</div><div style="font:600 44px/.9 AD;letter-spacing:-.04em">104</div></div><div style="text-align:right"><div class="mute s">Celtics</div><div style="font:600 44px/.9 AD;letter-spacing:-.04em;color:${C.ink3}">98</div></div></div>
    <div class="cutbar" style="margin-top:12px"><i style="width:71%"></i><b style="left:57%"></b></div>
    <div class="row sp s" style="margin-top:8px"><span class="lil">You hold Lakers · +$30.80</span><span class="mute">Reaves 3 moved it +4</span></div></div>
  <div class="row sp" style="position:absolute;left:46px;right:46px;bottom:40px"><div class="lsb">⚡</div><div class="lsb">◉</div></div>
</div>`;

// ===== 5. Reels: one market at a time, full screen.
const bubbles = [['$2,400 Yes', 64, 520, 1], ['$180 No', 210, 470, .7], ['$950 Yes', 120, 410, .55], ['$40 Yes', 250, 360, .4], ['$5,100 Yes', 80, 300, .28]];
const reels = `<div class="ph" style="background:linear-gradient(175deg,#2D4BB8 0%,#1B2E78 45%,#0B1235 100%)">
  <div style="position:absolute;right:0;top:0;bottom:0;width:58px;background:rgba(0,0,0,.22)"></div>
  <div style="position:absolute;right:14px;width:30px;top:110px;height:600px;border-radius:15px;overflow:hidden;background:rgba(255,255,255,.12)"><div style="position:absolute;left:0;right:0;bottom:0;height:62%;background:linear-gradient(${C.lilac},${C.ink})"></div><div style="position:absolute;left:0;right:0;bottom:62%;height:4px;margin-bottom:-2px;background:#0B1235"></div></div>
  <div style="position:absolute;right:52px;top:${110 + 600 * .38 - 14}px;font:600 22px AD;text-align:right">62%<div style="font:400 11px AT;color:rgba(255,255,255,.7)">Yes</div></div>
  <div style="position:relative">${sb()}<div class="pad row" style="margin-top:8px;gap:8px"><div class="rtag">For you</div><div class="rtag" style="background:none;color:rgba(255,255,255,.6)">Following</div></div></div>
  <div style="position:absolute;left:22px;top:150px;width:110px;height:110px;border-radius:55px;background:radial-gradient(circle at 35% 30%,#7C93F0,#20338A);box-shadow:0 20px 50px rgba(0,0,0,.4)"></div>
  ${bubbles.map(([t, x, y, o]) => `<div class="bub" style="left:${x}px;top:${y}px;opacity:${o}">${t}</div>`).join('')}
  <div style="position:absolute;left:22px;right:80px;bottom:150px"><div style="font-size:13.5px;color:rgba(255,255,255,.75)">Economy · 38K traders · $12.4M</div><div style="font:600 34px/1.05 AD;letter-spacing:-.03em;margin-top:8px">Will the Fed cut rates in January?</div><div class="s" style="margin-top:8px;color:rgba(255,255,255,.8)"><span class="up">▲ 14 this week</span> · resolves Jan 29</div></div>
  <div class="row" style="position:absolute;left:18px;right:72px;bottom:62px;gap:8px"><div class="rb" style="color:${C.yesInk}">Yes 62¢</div><div class="rb" style="color:${C.noInk}">No 39¢</div></div>
  <div class="c" style="position:absolute;left:0;right:58px;bottom:26px;font-size:12px;color:rgba(255,255,255,.6)">Swipe up for the next market</div>
</div>`;

const shots = [
  ['01', 'Conviction', 'Don\'t pick a side, say what you believe. Drag the cut to 75%: the gap to the market is your edge, and Pulse turns it into the trade. Nobody trades like this today.', conviction],
  ['02', 'Constellation', 'Markets aren\'t alone. See how events move together, from real trading: a Fed cut pulls mortgages and gold with it. A map of cause and effect.', constellation],
  ['03', 'What happens next', 'The future as a timeline. Every market sits on the day it resolves, from tonight to 2028. Scroll forward in time.', future],
  ['04', 'Outside the app', 'The market lives on your Lock Screen and Dynamic Island: the cut moves, the score updates, and your position shows. No other prediction app feels native like this.', lock],
  ['05', 'Reels', 'One market at a time, full screen in the market\'s own colour. Live trades float up, the cut climbs the edge, swipe for the next one.', reels],
];

const html = `<!doctype html><html><head><style>
@font-face{font-family:AT;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0}body{background:#040405;font-family:AT;color:${C.ink};padding:64px 56px;width:2262px;-webkit-font-smoothing:antialiased}
.kick{color:${C.lilac};font:500 15px AT}.h1{font:600 64px/1 AD;letter-spacing:-.035em;margin-top:12px}.lede{color:#9A9AA4;font-size:18px;line-height:1.5;margin-top:14px;max-width:980px}
.row5{display:flex;justify-content:space-between;margin-top:52px}.col{width:390px}.col h2{font:600 26px AD;letter-spacing:-.02em;margin-top:24px}.col h2 span{color:${C.lilac};font-size:15px;margin-right:10px;vertical-align:4px}.col p{color:#9A9AA4;font-size:15px;line-height:1.5;margin-top:8px}
.ph{width:390px;height:844px;background:${C.bg};border-radius:54px;overflow:hidden;position:relative;box-shadow:0 0 0 1.5px #202026,0 40px 80px rgba(0,0,0,.6)}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 32px 0;height:52px;font:600 16px AT}.isl{width:122px;height:35px;background:#000;border-radius:20px}
.pad{padding:0 18px}.row{display:flex;align-items:center}.sp{justify-content:space-between}.c{text-align:center}.mute{color:${C.ink2}}.s{font-size:13.5px}.up{color:${C.yesInk}}.dn{color:${C.noInk}}.lil{color:${C.lilac}}
.t24{font:600 23px/1.15 AD;letter-spacing:-.02em;margin-top:6px}.t28{font:600 28px AD;letter-spacing:-.02em}.num{font:600 18px AD;letter-spacing:-.01em}.q{font:500 15px AT}
.gl{background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.12);display:flex;align-items:center;justify-content:center}.r40{width:42px;height:42px;border-radius:21px;font-size:19px}
.pill{height:34px;border-radius:17px;background:rgba(167,151,255,.14);color:${C.lilac};padding:0 14px;display:flex;align-items:center;font:500 13.5px AT}
.hero{font:600 88px/.9 AD;letter-spacing:-.06em}.pct{font-size:.4em;color:${C.ink3};margin-left:3px}
.tk{background:${C.panel};border:1px solid #1C1C21;border-radius:22px;padding:14px 16px}
.hold{height:58px;border-radius:29px;background:#1C1838;position:relative;overflow:hidden;display:flex;align-items:center;justify-content:center;font:500 16px AT}.hold .fill{position:absolute;left:0;top:0;bottom:0;background:linear-gradient(90deg,${C.deep},${C.lilac});box-shadow:10px 0 28px rgba(167,151,255,.5)}.hold span{position:relative}
.sheet{position:absolute;left:12px;right:12px;bottom:24px;border-radius:28px;padding:16px 18px;background:rgba(20,18,32,.72);border:1px solid rgba(255,255,255,.1);backdrop-filter:blur(28px);font-size:14.5px}
.node{width:12px;height:12px;border-radius:6px;background:${C.bg};border:2px solid ${C.hair};margin-left:6px}.node.now{border-color:${C.lilac};background:${C.lilac};box-shadow:0 0 0 6px rgba(167,151,255,.2),0 0 18px ${C.lilac}}
.fcard{display:flex;align-items:center;gap:12px;margin:10px 0 0 30px;background:${C.panel};border:1px solid #1C1C21;border-radius:20px;padding:12px 14px}
.wdg{width:100px;height:62px;border-radius:20px;background:rgba(255,255,255,.1);backdrop-filter:blur(20px);display:flex;align-items:center;justify-content:center;gap:8px}
.la{position:absolute;left:12px;right:12px;bottom:118px;border-radius:30px;padding:16px 18px;background:rgba(18,16,30,.62);border:1px solid rgba(255,255,255,.12);backdrop-filter:blur(30px)}
.cutbar{position:relative;height:16px;border-radius:8px;background:${C.well};overflow:hidden}.cutbar i{position:absolute;left:0;top:0;bottom:0;background:linear-gradient(90deg,${C.deep},${C.lilac});border-right:3px solid #121022}.cutbar b{position:absolute;top:0;bottom:0;border-left:2px dashed rgba(255,255,255,.6)}
.lsb{width:50px;height:50px;border-radius:25px;background:rgba(255,255,255,.14);display:flex;align-items:center;justify-content:center;font-size:20px}
.rtag{height:32px;border-radius:16px;background:rgba(255,255,255,.16);padding:0 14px;display:flex;align-items:center;font:500 14px AT}
.bub{position:absolute;padding:7px 12px;border-radius:16px;background:rgba(255,255,255,.16);backdrop-filter:blur(10px);font:500 13px AT}
.rb{flex:1;height:52px;border-radius:26px;background:rgba(255,255,255,.14);border:1px solid rgba(255,255,255,.2);backdrop-filter:blur(20px);display:flex;align-items:center;justify-content:center;font:600 17px AD}
</style></head><body>
<div class="kick">Pulse design directions · round three · moonshots</div><div class="h1">Change how people trade the future.</div>
<div class="lede">Not new skins: new ways to use a prediction market, each still drawn with nothing but the cut mark, lilac and ink, and Allo. Every one is buildable on iOS 26 with data Pulse already has, apart from Constellation, which needs a correlation feed we'd compute from Polymarket's price history.</div>
<div class="row5">${shots.map(([k, t, d, ph]) => `<div class="col">${ph}<h2><span>${k}</span>${t}</h2><p>${d}</p></div>`).join('')}</div>
</body></html>`;

(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 2262, height: 400 }, deviceScaleFactor: SCALE });
  await p.setContent(html); await p.evaluate(() => document.fonts.ready); await p.screenshot({ path: path.join(OUT, 'pulse-moonshots.png'), fullPage: true }); await b.close(); console.log('ok'); })();
