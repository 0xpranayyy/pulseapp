// Portfolio options board: three layouts for the Portfolio tab, drawn with
// the founder's own numbers from a device screenshot, plus the share card
// in its three styles. Browser mockups, not the app: the SwiftUI screen
// follows option A; spacing and type can differ in small details.
//
//   OUT=dir SCALE=2 node portfolio-options.js
//   writes portfolio-options.png and share-card-styles.png

const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const OUT = process.env.OUT || path.resolve(__dirname, '../../docs');
const SCALE = Number(process.env.SCALE || 2);
const FONTS = path.resolve(__dirname, 'fonts');

// ---------- Data: sample positions matching the screenshot's totals ----------
const CASH = 15.85;
const positions = [
  { title: 'Inter Milano vs. Lazio Rome', outcome: 'Yes', leg: 'Inter Milano', shares: 10.02, paid: 0.72, now: 0.48,
    img: 'https://polymarket-upload.s3.us-east-2.amazonaws.com/soccer%20ball-bba4025f77.png' },
  { title: 'Liverpool FC vs. Tottenham Hotspur FC', outcome: 'Yes', leg: 'Draw', shares: 25, paid: 0.28, now: 0.0004,
    img: 'https://polymarket-upload.s3.us-east-2.amazonaws.com/carabao-cup-semifinal-tottenham-vs-liverpool-to-advance-mN6kWQz_rFwi.png' },
  { title: 'AS Roma vs. Juventus FC', outcome: 'No', leg: 'Both teams to score', shares: 20, paid: 0.66, now: 0.0001,
    img: 'https://polymarket-upload.s3.us-east-2.amazonaws.com/Serie-A-Logo.png' },
];
for (const p of positions) { p.value = p.shares * p.now; p.cost = p.shares * p.paid; p.pnl = p.value - p.cost; }
const invested = 4.82, unrealised = -22.65, realised = -0.46, ceiling = 65.11, pnl = -23.10, ret = -0.824;
const total = CASH + invested;

const money = (v, sign) => (sign ? (v < 0 ? '−' : '+') : (v < 0 ? '−' : '')) + '$' + Math.abs(v).toFixed(2);
const cents = p => { const c = p * 100; return (c < 1 && c > 0 ? c.toFixed(1) : Math.round(c)) + '¢'; };

// ---------- Theme ----------
const themes = {
  dark: { canvas: '#0B0B0D', card: '#161619', sunken: '#1F1F24', hair: '#34343B', ink: '#F4F4F6', ink2: '#A3A3AD',
    ink3: '#8A8A94', onAccent: '#111113', lilac: '#A797FF', yes: '#4ADE80', no: '#FF6B6F', yesTint: '#10291A',
    yesBar: '#16A34A', noBar: '#E5484D' },
  light: { canvas: '#FFFFFF', card: '#F5F5F7', sunken: '#EBEBEF', hair: '#D4D4D9', ink: '#111113', ink2: '#5C5C64',
    ink3: '#6B6B74', onAccent: '#FFFFFF', lilac: '#B9A9FF', yes: '#15803D', no: '#BE2A30', yesTint: '#E3F3E8',
    yesBar: '#15803D', noBar: '#D1343A' },
};

const mark = (size, ink, accent, split = 0.62) => {
  const gap = size * 0.042, r = size / 2, x = size * split;
  return `<svg width="${size}" height="${size}" viewBox="0 0 ${size} ${size}"><defs><clipPath id="c${size}${split}"><circle cx="${r}" cy="${r}" r="${r}"/></clipPath></defs>
  <g clip-path="url(#c${size}${split})"><rect x="0" y="0" width="${x - gap / 2}" height="${size}" fill="${ink}"/>
  <rect x="${x + gap / 2}" y="0" width="${size}" height="${size}" fill="${accent}"/></g></svg>`;
};

const icon = {
  plus: c => `<svg width="15" height="15" viewBox="0 0 16 16"><path d="M8 2v12M2 8h12" stroke="${c}" stroke-width="2" stroke-linecap="round"/></svg>`,
  out: c => `<svg width="14" height="14" viewBox="0 0 16 16"><path d="M4 12L12 4M6 4h6v6" stroke="${c}" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  down: c => `<svg width="11" height="11" viewBox="0 0 16 16"><path d="M4 4l8 8M12 6v6H6" stroke="${c}" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  chev: c => `<svg width="8" height="13" viewBox="0 0 8 13"><path d="M1.5 1.5l5 5-5 5" stroke="${c}" stroke-width="1.8" fill="none" stroke-linecap="round"/></svg>`,
  sync: c => `<svg width="16" height="16" viewBox="0 0 16 16"><path d="M13 6a5 5 0 0 0-9-1.5M3 10a5 5 0 0 0 9 1.5M3 2v3h3M13 14v-3h-3" stroke="${c}" stroke-width="1.6" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  share: c => `<svg width="15" height="15" viewBox="0 0 16 16"><path d="M8 1.5v9M4.5 5 8 1.5 11.5 5M3 8.5V14h10V8.5" stroke="${c}" stroke-width="1.6" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
};

const fontFaces = `
@font-face { font-family: AlloDisplay; src: url(file://${FONTS}/AlloDisplay-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloDisplay; src: url(file://${FONTS}/AlloDisplay-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloText; src: url(file://${FONTS}/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(file://${FONTS}/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloText; src: url(file://${FONTS}/AlloText-SemiBold.woff2); font-weight: 600; }`;

const css = (t) => `
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
.phone { width: 393px; height: 852px; border-radius: 54px; overflow: hidden; position: relative; flex: none;
  background: ${t.canvas}; color: ${t.ink}; font-family: AlloText; box-shadow: 0 0 0 1px rgba(255,255,255,.08), 0 30px 70px rgba(0,0,0,.5); }
.status { height: 54px; display: flex; justify-content: space-between; align-items: center; padding: 6px 34px 0 40px;
  font-weight: 600; font-size: 16px; }
.scroll { padding: 18px 20px 120px; display: flex; flex-direction: column; }
.title { font-family: AlloDisplay; font-weight: 600; font-size: 34px; letter-spacing: -0.5px; margin: 4px 0 18px; }
.label { font-size: 14px; font-weight: 500; color: ${t.ink3}; }
.hero { font-family: AlloDisplay; font-weight: 600; font-size: 64px; letter-spacing: -2px; line-height: 1; margin: 6px 0 10px;
  font-variant-numeric: tabular-nums; }
.chip { display: inline-flex; align-items: center; gap: 6px; font-size: 14px; font-weight: 500; font-variant-numeric: tabular-nums; }
.pill { padding: 0 8px; height: 22px; border-radius: 11px; display: inline-flex; align-items: center; }
.panel { background: ${t.card}; border-radius: 22px; padding: 16px; }
.btn { flex: 1; height: 46px; border-radius: 23px; display: flex; align-items: center; justify-content: center; gap: 8px;
  font-weight: 600; font-size: 14px; }
.row { display: flex; }
.dots { height: 1.5px; background-image: radial-gradient(circle, ${t.hair} 0.9px, transparent 1px); background-size: 5px 1.5px; }
.stat .k { font-size: 14px; color: ${t.ink3}; } .stat .v { font-size: 16px; font-weight: 600; margin-top: 2px; font-variant-numeric: tabular-nums; }
.h2 { font-family: AlloDisplay; font-weight: 600; font-size: 22px; }
.filters { display: flex; gap: 8px; margin-top: 12px; }
.filter { height: 34px; padding: 0 14px; border-radius: 17px; background: ${t.card}; display: flex; align-items: center;
  font-size: 14px; font-weight: 500; color: ${t.ink2}; white-space: nowrap; }
.filter.on { background: ${t.ink}; color: ${t.onAccent}; }
.pos { padding: 16px 0; }
.art { width: 40px; height: 40px; border-radius: 11px; background: ${t.sunken} center/cover; flex: none; }
.ptitle { font-size: 16px; line-height: 1.25; }
.psub { font-size: 14px; color: ${t.ink3}; margin-top: 2px; }
.track { height: 12px; position: relative; margin-top: 12px; }
.track .base { position: absolute; top: 4px; left: 0; right: 0; height: 4px; border-radius: 2px; background: ${t.sunken}; }
.track .fill { position: absolute; top: 4px; left: 0; height: 4px; border-radius: 2px; }
.track .pin { position: absolute; top: 0; width: 2.5px; height: 12px; border-radius: 2px; background: ${t.ink}; }
.facts { display: flex; gap: 12px; margin-top: 10px; }
.fact { flex: 1; } .fact .k { font-size: 12px; font-weight: 500; color: ${t.ink3}; }
.fact .v { font-size: 14px; font-weight: 500; color: ${t.ink2}; font-variant-numeric: tabular-nums; margin-top: 2px; }
.acts { display: flex; gap: 8px; margin-top: 14px; align-items: center; }
.act { flex: 1; height: 40px; border-radius: 20px; display: flex; align-items: center; justify-content: center; gap: 6px; font-size: 14px; font-weight: 500; }
.round { width: 40px; height: 40px; border-radius: 20px; background: ${t.card}; display: flex; align-items: center; justify-content: center; }
.tabbar { position: absolute; left: 16px; right: 16px; bottom: 26px; height: 64px; border-radius: 32px;
  background: ${t === themes.dark ? 'rgba(40,40,46,.78)' : 'rgba(245,245,247,.86)'}; backdrop-filter: blur(20px);
  box-shadow: 0 0 0 0.5px ${t.hair}, 0 10px 30px rgba(0,0,0,.25); display: flex; align-items: center; justify-content: space-around; padding: 0 8px; }
.tab { font-size: 11px; font-weight: 500; color: ${t.ink2}; display: flex; flex-direction: column; align-items: center; gap: 4px; width: 64px; }
.tab.on { color: ${t.ink}; background: ${t.sunken}; border-radius: 22px; padding: 7px 0; }
.tab i { width: 22px; height: 22px; border: 1.8px solid currentColor; border-radius: 7px; display: block; }
.fade { position: absolute; left: 0; right: 0; bottom: 0; height: 130px; background: linear-gradient(transparent, ${t.canvas} 70%); }
`;

// Every rule under one theme's wrapper, so light and dark phones share a page.
const scoped = (t, scope) => css(t).replace(/(^|\})\s*([^{}@]+)\{/g, (m, end, sel) =>
  `${end}\n${sel.split(',').map(x => x.trim() === '*' ? '*' : `.${scope} ${x.trim()}`).join(', ')} {`);

const status = () => `<div class="status"><span>12:03</span><span style="letter-spacing:2px">●●● ◔ ▭</span></div>`;
const tabbar = () => `<div class="fade"></div><div class="tabbar">${['Home', 'Portfolio', 'Live', 'Activity', 'Search']
  .map(n => `<div class="tab ${n === 'Portfolio' ? 'on' : ''}"><i></i>${n}</div>`).join('')}</div>`;

const posRow = (t, p, i, compact) => {
  const up = p.pnl >= 0, tint = p.outcome === 'Yes' ? t.yesBar : t.noBar;
  return `${i ? '<div class="dots"></div>' : ''}<div class="pos">
    <div class="row" style="gap:12px;align-items:flex-start">
      <div class="art" style="background-image:url('${p.img}')"></div>
      <div style="flex:1;min-width:0"><div class="ptitle">${p.title}</div>
        <div class="psub"><span style="color:${p.outcome === 'Yes' ? t.yes : t.no};font-weight:500">${p.outcome}</span> · ${p.leg}</div></div>
      <div style="text-align:right"><div style="font-size:16px;font-weight:500">${money(p.value)}</div>
        <div style="font-size:14px;color:${up ? t.yes : t.no}">${money(p.pnl, true)}</div></div>
      <div style="padding-top:5px">${icon.chev(t.ink3)}</div>
    </div>
    <div style="padding-left:52px">
      <div class="track"><div class="base"></div><div class="fill" style="width:${Math.max(4, p.now * 100)}%;background:${tint}"></div>
        <div class="pin" style="left:calc(${p.paid * 100}% - 1px)"></div></div>
      ${compact ? '' : `<div class="facts"><div class="fact"><div class="k">Shares</div><div class="v">${p.shares.toFixed(2)}</div></div>
        <div class="fact"><div class="k">Paid → now</div><div class="v">${cents(p.paid)} → ${cents(p.now)}</div></div>
        <div class="fact"><div class="k">Pays if right</div><div class="v">${money(p.shares)}</div></div></div>`}
    </div>
    ${i === 0 && !compact ? `<div class="acts"><div class="act" style="background:${t.ink};color:${t.onAccent}">− Sell</div>
      <div class="act" style="background:${t.card}">+ Buy more</div><div class="round">${icon.share(t.ink)}</div></div>` : ''}
  </div>`;
};

const autoRedeem = t => `<div class="panel row" style="align-items:center;gap:12px;margin-top:16px;padding:12px">
  <div style="width:32px;height:32px;border-radius:16px;background:${t.sunken};display:flex;align-items:center;justify-content:center">${icon.sync(t.ink2)}</div>
  <div style="flex:1"><div style="font-size:14px;font-weight:500">Auto-redeem</div><div style="font-size:12px;color:${t.ink3};margin-top:2px">Winnings are collected for you</div></div>
  <div style="height:36px;padding:0 12px;border-radius:18px;background:${t.sunken};display:flex;align-items:center;font-size:14px;font-weight:600">On ⌃⌄</div></div>`;

const pnlChip = t => `<div class="chip" style="color:${t.no}">${icon.down(t.no)} ${money(pnl, true)}
  <span class="pill" style="background:${t.no}1F">${(ret * 100).toFixed(1)}%</span><span style="color:${t.ink3}">all time</span></div>`;

const filters = t => `<div class="filters">${['Open', 'Redeemable', 'Lost', 'Mergeable', 'Closed']
  .map((f, i) => `<div class="filter ${i ? '' : 'on'}">${f}</div>`).join('')}</div>`;

const results = t => `<div style="margin-top:24px"><div class="dots"></div><div class="row" style="padding:12px 0;gap:12px">
  <div class="stat" style="flex:1"><div class="k">Unrealised</div><div class="v" style="color:${t.no}">${money(unrealised, true)}</div></div>
  <div class="stat" style="flex:1"><div class="k">Realised</div><div class="v" style="color:${t.no}">${money(realised, true)}</div></div>
  <div class="stat" style="flex:1"><div class="k">If all win</div><div class="v">${money(ceiling)}</div></div></div><div class="dots"></div></div>`;

const buttons = (t, h = 46) => `<div class="row" style="gap:8px">
  <div class="btn" style="height:${h}px;background:${t.ink};color:${t.onAccent}">${icon.plus(t.onAccent)} Deposit</div>
  <div class="btn" style="height:${h}px;background:${t.sunken}">${icon.out(t.ink)} Withdraw</div></div>`;

// A — built: one total, money panel, results row, positions.
const optionA = t => {
  const cashShare = CASH / total;
  return `<div class="phone">${status()}<div class="scroll">
  <div class="title">Portfolio</div>
  <div class="label">Total value</div><div class="hero">${money(total)}</div>${pnlChip(t)}
  <div class="panel" style="margin-top:24px;padding:16px">
    <div class="row" style="align-items:flex-start">
      <div style="flex:1"><div class="label" style="display:flex;align-items:center;gap:6px"><span style="width:7px;height:7px;border-radius:4px;background:${t.ink}"></span>Cash</div>
        <div style="font-size:20px;font-weight:600;margin-top:4px">${money(CASH)}</div></div>
      <div style="width:1px;height:44px;background:${t.hair};margin:0 16px"></div>
      <div style="flex:1"><div class="label" style="display:flex;align-items:center;gap:6px"><span style="width:7px;height:7px;border-radius:4px;background:${t.lilac}"></span>In positions</div>
        <div style="font-size:20px;font-weight:600;margin-top:4px">${money(invested)}</div></div>
    </div>
    <div class="row" style="gap:3px;margin:16px 0">
      <div style="height:6px;border-radius:3px;background:${t.ink};width:${cashShare * 100}%"></div>
      <div style="height:6px;border-radius:3px;background:${t.lilac};flex:1"></div></div>
    ${buttons(t)}
  </div>
  ${results(t)}
  <div class="row" style="justify-content:space-between;align-items:baseline;margin-top:28px"><div class="h2">Positions</div><div style="font-size:14px;font-weight:500;color:${t.ink3}">3</div></div>
  ${filters(t)}
  ${positions.map((p, i) => posRow(t, p, i)).join('')}
  ${autoRedeem(t)}
  </div>${tabbar()}</div>`;
};

// B — a single hero card holding the money, results as three tiles.
const optionB = t => `<div class="phone">${status()}<div class="scroll">
  <div class="title">Portfolio</div>
  <div style="border-radius:28px;padding:20px;background:linear-gradient(160deg, ${t === themes.dark ? '#26213F' : '#EEE9FF'}, ${t === themes.dark ? '#15131F' : '#F7F5FF'});
    box-shadow:0 0 0 1px ${t.hair}55">
    <div class="row" style="justify-content:space-between;align-items:center"><div class="label">Total value</div>${mark(26, t.ink, t.lilac, total ? CASH / total : .5)}</div>
    <div class="hero" style="font-size:56px">${money(total)}</div>${pnlChip(t)}
    <div class="row" style="gap:8px;margin:18px 0 16px">
      <div style="flex:1;padding:10px 12px;border-radius:14px;background:${t.canvas}66"><div class="label" style="font-size:12px">Cash</div><div style="font-size:17px;font-weight:600">${money(CASH)}</div></div>
      <div style="flex:1;padding:10px 12px;border-radius:14px;background:${t.canvas}66"><div class="label" style="font-size:12px">In positions</div><div style="font-size:17px;font-weight:600">${money(invested)}</div></div>
    </div>
    ${buttons(t, 44)}
  </div>
  <div class="row" style="gap:8px;margin-top:12px">
    ${[['Unrealised', money(unrealised, true), t.no], ['Realised', money(realised, true), t.no], ['If all win', money(ceiling), t.ink]]
      .map(([k, v, c]) => `<div class="panel stat" style="flex:1;padding:12px;border-radius:16px"><div class="k" style="font-size:12px">${k}</div><div class="v" style="color:${c}">${v}</div></div>`).join('')}
  </div>
  <div class="row" style="justify-content:space-between;align-items:baseline;margin-top:26px"><div class="h2">Positions</div><div style="font-size:14px;font-weight:500;color:${t.ink3}">3</div></div>
  ${filters(t)}
  ${positions.map((p, i) => posRow(t, p, i)).join('')}
  </div>${tabbar()}</div>`;

// C — compact: positions get the screen; results fold into one line.
const optionC = t => `<div class="phone">${status()}<div class="scroll">
  <div class="row" style="justify-content:space-between;align-items:center;margin:4px 0 14px">
    <div class="title" style="margin:0">Portfolio</div>
    <div class="row" style="gap:8px"><div class="round" style="background:${t.ink}">${icon.plus(t.onAccent)}</div><div class="round">${icon.out(t.ink)}</div></div></div>
  <div class="label">Total value</div><div class="hero" style="font-size:52px">${money(total)}</div>${pnlChip(t)}
  <div class="row" style="gap:16px;margin-top:14px;font-size:14px;color:${t.ink2}">
    <span><b style="color:${t.ink};font-weight:600">${money(CASH)}</b> cash</span>
    <span><b style="color:${t.ink};font-weight:600">${money(invested)}</b> in positions</span>
    <span><b style="color:${t.ink};font-weight:600">${money(ceiling)}</b> if all win</span></div>
  <div class="row" style="justify-content:space-between;align-items:baseline;margin-top:26px"><div class="h2">Positions</div><div style="font-size:14px;font-weight:500;color:${t.ink3}">3</div></div>
  ${filters(t)}
  ${positions.map((p, i) => posRow(t, p, i, true)).join('')}
  ${autoRedeem(t)}
  </div>${tabbar()}</div>`;

// ---------- Share card styles ----------
const shareCard = (style) => {
  const mk = {
    market: { top: '#6FA9A3', bottom: '#3D7A74', text: '#fff', sec: 'rgba(255,255,255,.72)', stub: 'rgba(14,52,48,.32)', rule: 'rgba(255,255,255,.34)',
      mi: '#fff', ma: '#123E39', pill: '#fff', pillText: '#123E39', frame: 'rgba(255,255,255,.16)' },
    ink: { top: '#1C1C21', bottom: '#0F0F12', text: '#fff', sec: 'rgba(255,255,255,.6)', stub: 'rgba(255,255,255,.05)', rule: 'rgba(255,255,255,.22)',
      mi: '#fff', ma: '#A797FF', pill: '#A797FF', pillText: '#14121F', frame: 'rgba(255,255,255,.1)' },
    paper: { top: '#FBF9F4', bottom: '#F3EFE9', text: '#17141C', sec: 'rgba(23,20,28,.58)', stub: 'rgba(23,20,28,.04)', rule: 'rgba(23,20,28,.2)',
      mi: '#17141C', ma: '#B9A9FF', pill: '#17141C', pillText: '#fff', frame: 'rgba(23,20,28,.08)' },
  }[style];
  const amounts = style === 'paper';
  const stub = amounts
    ? [['Shares', '10.02'], ['Pays if it wins', '$10.02'], ['Date', '22 Dec 2026']]
    : [['22 Dec 2026', 'Each share pays $1 if it wins']];
  return `<div style="width:360px;height:468px;position:relative;border-radius:30px;overflow:hidden;color:${mk.text};font-family:AlloText;
      background:linear-gradient(${mk.top},${mk.bottom});box-shadow:0 0 0 1px ${mk.frame},0 24px 48px rgba(0,0,0,.35);
      -webkit-mask: radial-gradient(circle 13px at 0 356px, transparent 12.5px, #000 13px) left/51% 100% no-repeat, radial-gradient(circle 13px at 100% 356px, transparent 12.5px, #000 13px) right/51% 100% no-repeat;">
    <div style="position:absolute;inset:0;background:radial-gradient(circle at 0 0, rgba(255,255,255,${style === 'paper' ? 0 : .16}), transparent 360px)"></div>
    <div style="position:absolute;left:0;right:0;bottom:0;height:112px;background:${mk.stub}"></div>
    <div style="position:absolute;left:22px;right:22px;top:355px;height:1.5px;background-image:radial-gradient(circle, ${mk.rule} 1px, transparent 1.2px);background-size:6px 1.5px"></div>
    <div style="position:relative;padding:26px 26px 0;height:356px;display:flex;flex-direction:column">
      <div class="row" style="align-items:center;gap:8px">${mark(22, mk.mi, mk.ma)}<span style="font-family:AlloDisplay;font-weight:600;font-size:19px">Pulse</span>
        <span style="margin-left:auto;font-size:12px;font-weight:600;height:24px;padding:0 10px;border-radius:12px;display:flex;align-items:center;background:${mk.text === '#fff' ? 'rgba(255,255,255,.14)' : 'rgba(23,20,28,.08)'}">Bought</span></div>
      <div class="row" style="gap:14px;margin-top:30px;align-items:flex-start">
        <div style="width:48px;height:48px;border-radius:13px;flex:none;background:#fff url('${positions[0].img}') center/70% no-repeat;box-shadow:0 0 0 1px ${mk.text}24"></div>
        <div style="font-family:AlloDisplay;font-weight:600;font-size:21px;line-height:1.2">Inter Milano vs. Lazio Rome, Inter Milano</div></div>
      <div style="margin-top:auto;padding-bottom:24px" class="row">
        <div style="flex:1"><span style="display:inline-flex;height:30px;padding:0 12px;border-radius:15px;align-items:center;font-size:14px;font-weight:600;background:${mk.pill};color:${mk.pillText}">Yes</span>
          <div style="font-size:13px;font-weight:500;color:${mk.sec};margin-top:10px">Bought at</div>
          <div style="font-family:AlloDisplay;font-weight:600;font-size:64px;line-height:1;letter-spacing:-1.5px">48¢</div></div>
        <div style="align-self:flex-end;padding-bottom:10px">${mark(92, mk.mi, mk.ma, 0.48)}</div></div>
    </div>
    <div class="row" style="position:relative;padding:26px 26px 0;gap:0">
      ${stub.map(([k, v], i) => `${i ? `<div style="width:1px;height:38px;background:${mk.rule};margin:0 16px"></div>` : ''}<div style="${i === stub.length - 1 ? 'flex:1' : ''}">
        <div style="font-size:12px;font-weight:500;color:${mk.sec}">${k}</div><div style="font-size:17px;font-weight:600;margin-top:4px">${v}</div></div>`).join('')}
    </div></div>`;
};

const caption = (title, note) => `<div style="color:#fff;font-family:AlloText;margin-bottom:14px"><div style="font-family:AlloDisplay;font-weight:600;font-size:22px">${title}</div>
  <div style="font-size:14px;color:#9a9aa3;margin-top:4px;max-width:393px">${note}</div></div>`;

const page = (body) => `<!doctype html><html><head><meta charset="utf-8"><style>${fontFaces}${scoped(themes.dark, 'dark')}${scoped(themes.light, 'light')}
  .row { display: flex; }
  body { background:#050506; display:flex; gap:36px; padding:40px; align-items:flex-start; }</style></head><body>${body}</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const shoot = async (html, file, width, height) => {
    const tmp = path.join(os.tmpdir(), `pulse-${Date.now()}.html`);
    fs.writeFileSync(tmp, html);
    const pg = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: SCALE });
    await pg.goto('file://' + tmp, { waitUntil: 'networkidle' });
    await pg.evaluate(() => document.fonts.ready);
    await pg.screenshot({ path: path.join(OUT, file) });
    await pg.close();
    fs.unlinkSync(tmp);
  };
  const col = (title, note, phone) => `<div>${caption(title, note)}${phone}</div>`;
  const dark = h => `<div class="dark">${h}</div>`;
  const lightPhone = `<div class="light">${optionA(themes.light)}</div>`;
  await shoot(page(
    col('A · Panel (built)', 'One total. Cash and positions together in one panel with Deposit and Withdraw. Results row, then positions.', dark(optionA(themes.dark))) +
    col('A · Light', 'The same screen in light mode.', lightPhone) +
    col('B · Hero card', 'The money in one tinted card with the Pulse mark; results as three small tiles.', dark(optionB(themes.dark))) +
    col('C · Compact', 'Positions get the screen. Deposit and Withdraw as two round buttons by the title.', dark(optionC(themes.dark)))
  ), 'portfolio-options.png', 4 * 393 + 3 * 36 + 80, 852 + 160);
  await shoot(page(
    ['market', 'ink', 'paper'].map(s => `<div>${caption(s === 'market' ? 'Market' : s === 'ink' ? 'Ink' : 'Paper', s === 'market'
      ? 'Colour from the market\'s picture.' : s === 'ink' ? 'Dark, with the brand lilac.' : 'Light, with "Show amounts" on.')}${shareCard(s)}</div>`).join('')
  ), 'share-card-styles.png', 3 * 360 + 2 * 36 + 80, 468 + 160);
  await browser.close();
  console.log('wrote', OUT);
})();
