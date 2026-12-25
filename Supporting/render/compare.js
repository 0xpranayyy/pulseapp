// Side-by-side: Pulse before Quiet (docs/design/early/redesign/*.png, kept as the
// "before" set) against the "Quiet" direction — the founder's nav bar from Figma
// (icons only, a single glass pill, a pebble mark) carried through every
// screen with the same live markets. Writes docs/design/early/compare.png, plus the
// Quiet screens alone as docs/design/early/quiet.png and docs/design/early/quiet/<screen>.png.
// Mockups in a browser, not the app (glass is approximated in CSS); the
// app follows them, but a screen can differ in its details.
//
//   SCALE=2 node compare.js     (OUT=dir to redirect)

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright');
const { MARK } = require('./pebble');

const ROOT = path.resolve(__dirname, '../..');

// ---------- Live data: the most traded open markets ----------
const curl = (url) => JSON.parse(execFileSync('curl', ['-s', '--compressed', url], { maxBuffer: 1 << 26 }).toString());
const events = curl('https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false&limit=40');
const open = (e) => (e.markets || []).filter(m => m.active && !m.closed && m.outcomePrices);
const yesOf = (m) => parseFloat(JSON.parse(m.outcomePrices)[0]);
const lead = (e) => open(e).sort((a, b) => yesOf(b) - yesOf(a))[0];
const contested = events.filter(e => { const m = lead(e); return m && yesOf(m) > 0.15 && yesOf(m) < 0.85; });
const hero = contested[0], heroMarket = lead(hero);
let history = [];
try {
  history = curl(`https://data-api.polymarket.com/v2/prices-history?tokenId=${JSON.parse(heroMarket.clobTokenIds)[0]}&interval=1m&bucketSeconds=21600`).data.map(p => p.price);
} catch { /* no chart */ }

const pct = p => p < 0.01 ? '<1%' : p > 0.99 ? '>99%' : Math.round(p * 100) + '%';
const cents = p => Math.min(99, Math.max(1, Math.round(p * 100))) + '¢';
const money = v => { const a = Math.abs(v);
  if (a >= 1e9) return '$' + (a / 1e9).toFixed(1) + 'B';
  if (a >= 1e6) return '$' + (a / 1e6).toFixed(1) + 'M';
  if (a >= 1e3) return '$' + (a / 1e3).toFixed(1) + 'K';
  return '$' + a.toFixed(0); };
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');

// ---------- The Quiet palette ----------
const Q = { canvas: '#FFFFFF', ink: '#111113', sec: '#8A8A90', ter: '#B9B9BF', dots: '#D4D4D9', yes: '#1F9D55', no: '#E5484D', yesInk: '#15803D', noInk: '#C42F35' };

// ---------- Icons (24 grid, 1.9 stroke, round) ----------
// The mark, from the same geometry as the app icon and the Home tab.
const line = (d, extra = '') => `<path d="${d}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" ${extra}/>`;
const ICON = {
  pebble: () => `<path d="${MARK}" fill="currentColor" fill-rule="evenodd"/>`,
  pie: (on) => on
    ? `<path d="M11 3.1 A9 9 0 1 0 20.9 13 L11 13 Z" fill="currentColor"/><path d="M13 1.8 A9.6 9.6 0 0 1 22.2 11 L13 11 Z" fill="currentColor"/>`
    : line('M11 3.1 A9 9 0 1 0 20.9 13 L11 13 Z') + line('M14 2.4 A9 9 0 0 1 21.6 10 L14 10 Z'),
  clock: (on) => on
    ? `<circle cx="12" cy="12" r="9.2" fill="currentColor"/><path d="M12 7.2 V12 L15.2 14" fill="none" stroke="${Q.canvas}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>`
    : `<circle cx="12" cy="12" r="8.6" fill="none" stroke="currentColor" stroke-width="1.9"/>` + line('M12 7.4 V12 L15 13.8'),
  search: () => `<circle cx="10.8" cy="10.8" r="6.6" fill="none" stroke="currentColor" stroke-width="1.9"/>` + line('M15.6 15.6 L20.4 20.4'),
  menu: () => line('M4 6.5 H20') + line('M4 12 H14') + line('M4 17.5 H17.5'),
  back: () => line('M14.5 5.5 L8 12 L14.5 18.5'),
  close: () => line('M6.5 6.5 L17.5 17.5') + line('M17.5 6.5 L6.5 17.5'),
  star: () => line('M12 3.6 L14.5 8.8 L20.2 9.6 L16.1 13.6 L17.1 19.3 L12 16.6 L6.9 19.3 L7.9 13.6 L3.8 9.6 L9.5 8.8 Z'),
  share: () => line('M12 14.5 V3.8') + line('M8 7.6 L12 3.6 L16 7.6') + line('M6.5 11 H5.5 V20.4 H18.5 V11 H17.5'),
};
const svg = (name, size = 24, on = false, colour = Q.ink) =>
  `<svg viewBox="0 0 24 24" width="${size}" height="${size}" style="color:${colour};display:block">${ICON[name](on)}</svg>`;

// ---------- Shared pieces ----------
const status = (ink = Q.ink) => `<div class="status" style="color:${ink}"><b>9:41</b><span class="dots"><i></i><i></i><i></i><span class="batt"></span></span></div>`;
const art = (e, s, r) => e.image ? `<img class="art" src="${e.image}" style="width:${s}px;height:${s}px;border-radius:${r}px">` : `<div class="art" style="width:${s}px;height:${s}px;border-radius:${r}px"></div>`;
const dots = `<div class="dotted"></div>`;

// The founder's tab bar: five ink icons on a white fade, no labels; the
// current tab sits in one glass pill. Home is the pebble mark itself.
function tabBar(on) {
  const items = ['pebble', 'pie', 'clock', 'search', 'menu'];
  return `<div class="qfade"></div><div class="qtabs">${items.map((n, i) =>
    `<div class="qtab">${i === on ? '<div class="qpill"></div>' : ''}<div style="position:relative">${svg(n, 26, i === on)}</div></div>`).join('')}</div>`;
}

const circle = (name) => `<div class="qcirc">${svg(name, 20)}</div>`;

function marketRow(e, rank) {
  const m = lead(e), multi = open(e).length > 1;
  return `<div class="qrow">
    ${art(e, 40, 11)}
    <div style="flex:1;min-width:0"><div class="clamp2" style="font-size:16px;line-height:1.28">${esc(e.title)}</div>
      <div style="font-size:13px;color:${Q.sec};margin-top:2px">${money(e.volume24hr || 0)} today</div></div>
    <div style="text-align:right;flex:none"><div class="num" style="font-size:17px;font-weight:500">${pct(yesOf(m))}</div>
      <div style="font-size:12px;color:${Q.sec};max-width:86px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(multi ? m.groupItemTitle : 'Yes')}</div></div>
  </div>`;
}

// ---------- Quiet screens ----------
function qHome() {
  const trending = events.filter(e => e !== hero && lead(e)).slice(0, 5);
  const hm = heroMarket;
  return `<div class="phone" style="background:${Q.canvas}">${status()}
    <div class="scroll" style="top:0"><div style="padding:62px 20px 0">
      <div style="display:flex;align-items:center;justify-content:space-between">
        <div class="display" style="font-size:32px;letter-spacing:-1px">Markets</div>
        <div class="num" style="font-size:15px;font-weight:500;color:${Q.sec}">$412.80</div></div>
      <div style="display:flex;gap:20px;margin-top:14px;font-size:15px;white-space:nowrap;overflow:hidden">
        ${['For you', 'Trending', 'Politics', 'Sports', 'Crypto', 'Economy'].map((x, i) => `<span style="${i === 0 ? 'font-weight:600' : `color:${Q.sec}`}">${x}</span>`).join('')}</div>
      <div style="margin-top:18px;position:relative;height:196px;border-radius:22px;overflow:hidden;background:#eee">
        ${hero.image ? `<img src="${hero.image}" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover">` : ''}</div>
      <div style="display:flex;align-items:baseline;justify-content:space-between;margin-top:12px;gap:10px">
        <div style="font-size:19px;font-weight:600;letter-spacing:-.3px">${esc(hero.title)}</div>
        <div class="num" style="font-size:19px;font-weight:600">${pct(yesOf(hm))}</div></div>
      <div style="font-size:14px;color:${Q.sec};margin-top:2px">${esc(hm.groupItemTitle || 'Yes')} · ${money(hero.volume24hr || 0)} today</div>
      <div style="display:flex;justify-content:space-between;align-items:baseline;margin:26px 0 4px">
        <div style="font-size:17px;font-weight:600">Trending</div><div style="font-size:13px;color:${Q.sec}">24h</div></div>
      ${trending.map((e, i) => (i ? dots : '') + marketRow(e)).join('')}
    </div></div>${tabBar(0)}<div class="homebar"></div></div>`;
}

function qChart(values, w, h) {
  if (values.length < 2) return '';
  const lo = Math.min(...values) - 0.02, hi = Math.max(...values) + 0.02;
  const x = i => (i / (values.length - 1)) * w, y = v => h - ((v - lo) / (hi - lo)) * h;
  const d = values.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(v).toFixed(1)}`).join(' ');
  const last = values[values.length - 1];
  return `<svg width="${w}" height="${h}" style="display:block;overflow:visible">
    <line x1="0" x2="${w}" y1="${y(values[0])}" y2="${y(values[0])}" stroke="${Q.dots}" stroke-width="1.5" stroke-dasharray="1.5 4" stroke-linecap="round"/>
    <path d="${d}" fill="none" stroke="${Q.ink}" stroke-width="1.8" stroke-linejoin="round"/>
    <circle cx="${w}" cy="${y(last)}" r="7" fill="${Q.ink}" opacity=".12"/><circle cx="${w}" cy="${y(last)}" r="3.6" fill="${Q.ink}"/></svg>`;
}

function qDetail() {
  const e = hero, m = heroMarket, p = yesOf(m), ch = m.oneDayPriceChange || 0;
  const stat = (l, v) => `<div style="display:flex;justify-content:space-between;padding:13px 0;font-size:15px"><span style="color:${Q.sec}">${l}</span><span class="num">${v}</span></div>`;
  return `<div class="phone" style="background:${Q.canvas}">${status()}
    <div style="position:absolute;top:54px;left:16px;right:16px;display:flex;gap:10px;z-index:3">${circle('back')}<div style="flex:1"></div>${circle('star')}${circle('share')}</div>
    <div class="scroll" style="top:0"><div style="padding:116px 20px 0">
      <div style="display:flex;align-items:center;gap:10px">${art(e, 34, 9)}<span style="font-size:13px;color:${Q.sec}">${money(e.volume24hr || 0)} today · ${open(e).length} outcomes</span></div>
      <div class="display" style="font-size:27px;line-height:1.12;letter-spacing:-.7px;margin-top:14px">${esc(e.title)}</div>
      <div style="font-size:15px;color:${Q.sec};margin-top:4px">${esc(m.groupItemTitle || 'Yes')}</div>
      <div style="display:flex;align-items:baseline;gap:10px;margin-top:14px">
        <span class="display num" style="font-size:68px;letter-spacing:-2px;line-height:1">${pct(p)}</span>
        <span class="num" style="font-size:14px;font-weight:500;color:${ch >= 0 ? Q.yesInk : Q.noInk}">${ch >= 0 ? '▲' : '▼'} ${Math.round(Math.abs(ch) * 100)} today</span></div>
      <div style="margin-top:22px">${qChart(history.slice(-120), 353, 132)}</div>
      <div style="display:flex;gap:4px;margin-top:16px;font-size:14px;font-weight:500">${['1H', '6H', '1D', '1W', '1M', 'All'].map((x, i) =>
        `<span style="flex:1;text-align:center;height:32px;line-height:32px;border-radius:16px;${i === 4 ? `background:${Q.ink};color:#fff` : `color:${Q.sec}`}">${x}</span>`).join('')}</div>
      <div style="margin-top:14px">${stat('Volume', money(e.volume || 0))}${dots}${stat('Ends', new Date(e.endDate || Date.now()).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' }))}${dots}${stat('Spread', '1¢')}</div>
    </div></div>
    <div class="qfade" style="height:170px"></div>
    <div style="position:absolute;left:20px;right:20px;bottom:34px;display:flex;gap:10px;z-index:6">
      <div class="qbtn" style="background:${Q.yes}">Yes <span class="num" style="opacity:.8;font-weight:500">${cents(p)}</span></div>
      <div class="qbtn" style="background:${Q.no}">No <span class="num" style="opacity:.8;font-weight:500">${cents(1 - p)}</span></div></div>
    <div class="homebar"></div></div>`;
}

function qTrade() {
  const e = hero, m = heroMarket, p = yesOf(m), spend = 50, shares = spend / p;
  const row = (l, v, c = Q.ink) => `<div style="display:flex;justify-content:space-between;padding:12px 0;font-size:15px"><span style="color:${Q.sec}">${l}</span><span class="num" style="color:${c}">${v}</span></div>`;
  return `<div class="phone" style="background:#2a2a2e">${status('#fff')}
    <div class="sheet" style="background:${Q.canvas}">
      <div style="width:36px;height:5px;border-radius:3px;background:#D9D9DE;margin:8px auto 0"></div>
      <div style="display:flex;align-items:center;padding:10px 16px 0;position:relative">${circle('close')}
        <div style="position:absolute;left:0;right:0;text-align:center;font-weight:600;font-size:16px;pointer-events:none">Buy Yes</div></div>
      <div style="padding:18px 20px 0">
        <div style="display:flex;align-items:center;gap:10px">${art(e, 30, 8)}<div class="clamp1" style="font-size:14px;color:${Q.sec}">${esc(e.title)} · ${esc(m.groupItemTitle || 'Yes')}</div></div>
        <div style="display:flex;justify-content:center;gap:22px;margin-top:22px;font-size:14px">
          ${['Market', 'Limit'].map((x, i) => `<span style="${i ? `color:${Q.sec}` : 'font-weight:600;border-bottom:2px solid #111;padding-bottom:5px'}">${x}</span>`).join('')}</div>
        <div class="display num" style="text-align:center;font-size:76px;letter-spacing:-2.6px;margin-top:22px;line-height:1">$${spend}<span class="caret"></span></div>
        <div style="text-align:center;font-size:13px;color:${Q.sec};margin-top:8px">$412.80 available</div>
        <div style="display:flex;gap:8px;justify-content:center;margin-top:18px">${['$10', '$25', '$50', '$100', 'Max'].map(x =>
          `<span class="num" style="height:34px;padding:0 14px;border-radius:17px;display:grid;place-items:center;font-size:14px;font-weight:500;${x === '$50' ? `background:${Q.ink};color:#fff` : 'background:#F2F2F4'}">${x}</span>`).join('')}</div>
        <div style="margin-top:22px">${row('Shares', shares.toFixed(1))}${dots}${row('Average price', cents(p))}${dots}${row('If Yes, you get', '$' + shares.toFixed(2) + `  <span style="color:${Q.yesInk}">+$${(shares - spend).toFixed(2)}</span>`)}${dots}${row('If No', '−$' + spend.toFixed(2), Q.noInk)}</div>
      </div>
      <div style="position:absolute;left:20px;right:20px;bottom:34px"><div class="qbtn" style="background:${Q.yes}">Buy Yes · $${spend.toFixed(2)}</div>
        <div style="text-align:center;font-size:12px;color:${Q.sec};margin-top:10px">Est. fees $0.13 · you'll confirm next</div></div>
      <div class="homebar"></div></div></div>`;
}

function qPortfolio() {
  const rows = contested.slice(1, 5).map((e, i) => {
    const m = lead(e), v = [184.2, 96.5, 61.3, 22.4][i], pnl = [21.4, -6.2, 11.7, 3.1][i], yes = i !== 1;
    return `<div class="qrow">${art(e, 40, 11)}
      <div style="flex:1;min-width:0"><div class="clamp2" style="font-size:16px;line-height:1.28">${esc(e.title)}</div>
        <div style="font-size:13px;color:${Q.sec};margin-top:2px"><span style="color:${yes ? Q.yesInk : Q.noInk};font-weight:500">${yes ? 'Yes' : 'No'}</span> · ${esc(m.groupItemTitle || '')}</div></div>
      <div style="text-align:right"><div class="num" style="font-size:16px;font-weight:500">$${v.toFixed(2)}</div>
        <div class="num" style="font-size:12px;color:${pnl >= 0 ? Q.yesInk : Q.noInk}">${pnl >= 0 ? '+' : '−'}$${Math.abs(pnl).toFixed(2)}</div></div></div>`;
  });
  const stat = (l, v, c = Q.ink) => `<div style="flex:1"><div style="font-size:12px;color:${Q.sec}">${l}</div><div class="num" style="font-size:16px;font-weight:500;color:${c};margin-top:2px">${v}</div></div>`;
  return `<div class="phone" style="background:${Q.canvas}">${status()}
    <div class="scroll" style="top:0"><div style="padding:62px 20px 0">
      <div style="font-size:15px;color:${Q.sec}">Portfolio</div>
      <div class="display num" style="font-size:60px;letter-spacing:-2px;line-height:1.05;margin-top:4px">$342.00</div>
      <div class="num" style="font-size:14px;color:${Q.yesInk};margin-top:4px">+$38.40 <span style="color:${Q.sec}">· +12.6% all time</span></div>
      <div style="display:flex;gap:12px;margin-top:22px;padding:14px 0;border-top:1.5px dotted ${Q.dots};border-bottom:1.5px dotted ${Q.dots}">
        ${stat('Unrealised', '+$31.20', Q.yesInk)}${stat('Realised', '+$7.20', Q.yesInk)}${stat('If all correct', '$611.80')}</div>
      <div style="display:flex;gap:20px;margin:20px 0 4px;font-size:15px">${['Open', 'Redeemable', 'Closed'].map((x, i) => `<span style="${i ? `color:${Q.sec}` : 'font-weight:600'}">${x}</span>`).join('')}</div>
      ${rows.join(dots)}
    </div></div>${tabBar(1)}<div class="homebar"></div></div>`;
}

function qOnboarding() {
  const live = events.filter(e => { const m = lead(e); return m && yesOf(m) > 0.05 && yesOf(m) < 0.95; }).slice(0, 3);
  return `<div class="phone" style="background:${Q.canvas}">${status()}
    <div style="position:absolute;left:20px;right:20px;top:150px;display:flex;flex-direction:column;align-items:center">
      ${svg('pebble', 96)}
      <div class="display" style="font-size:44px;letter-spacing:-1.6px;margin-top:18px">Pulse</div>
      <div style="font-size:17px;line-height:1.42;color:${Q.sec};text-align:center;margin-top:8px;max-width:300px">Trade what you think will happen. Every price is set by people putting money behind what they believe.</div>
    </div>
    <div style="position:absolute;left:20px;right:20px;top:500px">
      <div style="font-size:12px;color:${Q.sec};display:flex;align-items:center;gap:6px;margin-bottom:4px"><i style="width:6px;height:6px;border-radius:3px;background:${Q.ink}"></i>Live on Polymarket</div>
      ${live.map(e => `<div style="display:flex;justify-content:space-between;gap:12px;padding:11px 0;font-size:14px">
        <span class="clamp1">${esc(e.title)}</span><span class="num" style="font-weight:500">${pct(yesOf(lead(e)))}</span></div>`).join(dots)}
    </div>
    <div style="position:absolute;left:20px;right:20px;bottom:40px">
      <div class="qbtn" style="background:${Q.ink}">Get started</div>
      <div style="text-align:center;font-size:12px;color:${Q.sec};margin-top:12px">About a minute. No account needed to look around.</div></div>
    <div class="homebar"></div></div>`;
}

// ---------- Board ----------
const img = (name) => `file://${path.join(ROOT, 'docs/redesign', name + '.png')}`;
const current = (name) => `<div class="phone shot" style="background-image:url(${img(name)})"></div>`;

const TABLE = [
  ['Navigation', 'System tab bar with labels; ultraviolet marks the tab; search is a separate glass button.', 'Five ink icons, no labels, one glass pill marks the tab. Search sits in the row. Home is the Pulse mark itself.'],
  ['Mark', 'No mark in the interface; a waveform symbol on onboarding.', 'The pebble with a smile: the Home tab, the app icon and the welcome. One shape, everywhere.'],
  ['Colour', 'Ultraviolet accent, category colours, pastel onboarding.', 'Black on white. Colour comes only from market images and from Yes and No.'],
  ['Surfaces', 'Rows grouped on hairline cards; tinted, image-lit headers.', 'No cards. Rows sit on the page, divided by dotted rules; headers are type and a small image.'],
  ['Buttons', 'Tinted glass everywhere; ultraviolet for “go”.', 'Solid black for “go”; green and red only when buying Yes or No.'],
  ['Glass', 'Buttons, toolbars, tab bar, fields, sheets.', 'Only what floats: the tab pill and the round back, close and star buttons.'],
  ['Type', 'Allo Display, heavy and tight, for titles and figures.', 'Allo Text at regular weight for rows; Display kept for the big numbers only.'],
  ['Density', 'Rich: chips, stat cards, art, bars on every row.', 'Calmer: one figure per row, more air, fewer elements per screen.'],
];

const css = `
@font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
body { font-family: AlloText; background: #EDEDEA; color: ${Q.ink}; padding: 56px; width: 2245px; }
.display { font-family: AlloDisplay; font-weight: 600; } .num { font-variant-numeric: tabular-nums; }
h1 { font: 700 52px AlloDisplay; letter-spacing: -2px; } .sub { font-size: 18px; color: #5c5c64; margin: 10px 0 40px; max-width: 1200px; line-height: 1.45; }
h2 { font: 700 28px AlloDisplay; letter-spacing: -.8px; margin: 0 0 6px; } .h2sub { font-size: 15px; color: #6b6b73; margin-bottom: 20px; }
.band { display: flex; gap: 32px; margin-bottom: 52px; }
.phone { width: 393px; height: 852px; border-radius: 56px; overflow: hidden; position: relative; flex: none;
  box-shadow: 0 0 0 10px #111, 0 0 0 11px #3a3a3e, 0 30px 60px rgba(0,0,0,.18); font-size: 15px; color: ${Q.ink}; }
.shot { background-size: cover; background-position: top; }
.status { position: absolute; top: 0; left: 0; right: 0; height: 50px; padding: 17px 34px 0 46px; display: flex; justify-content: space-between; font-size: 17px; z-index: 5; }
.status .dots { display: flex; gap: 3px; align-items: center; } .status .dots i { width: 4px; height: 4px; border-radius: 2px; background: currentColor; }
.status .batt { width: 25px; height: 12px; border-radius: 4px; border: 1.5px solid currentColor; margin-left: 6px; }
.homebar { position: absolute; bottom: 8px; left: 50%; transform: translateX(-50%); width: 136px; height: 5px; border-radius: 3px; background: ${Q.ink}; z-index: 9; }
.scroll { position: absolute; left: 0; right: 0; bottom: 0; overflow: hidden; }
.art { object-fit: cover; flex: none; background: #ddd; }
.clamp1 { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.clamp2 { display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; }
.dotted { height: 0; border-top: 1.5px dotted ${Q.dots}; }
.qrow { display: flex; align-items: center; gap: 12px; padding: 13px 0; }
.qfade { position: absolute; left: 0; right: 0; bottom: 0; height: 150px; z-index: 5; pointer-events: none;
  background: linear-gradient(rgba(255,255,255,0), rgba(255,255,255,.88) 45%, #fff 75%); }
.qtabs { position: absolute; left: 14px; right: 14px; bottom: 30px; height: 58px; display: flex; z-index: 6; }
.qtab { flex: 1; display: grid; place-items: center; position: relative; }
.qpill { position: absolute; inset: 2px 4px; border-radius: 29px; background: rgba(255,255,255,.72);
  backdrop-filter: blur(12px) saturate(1.6); border: 1px solid rgba(0,0,0,.07);
  box-shadow: inset 0 1px 0 #fff, 0 6px 18px rgba(0,0,0,.08), 0 1px 3px rgba(0,0,0,.05); }
.qcirc { width: 42px; height: 42px; border-radius: 21px; display: grid; place-items: center; background: rgba(255,255,255,.8);
  border: 1px solid rgba(0,0,0,.07); box-shadow: inset 0 1px 0 #fff, 0 4px 12px rgba(0,0,0,.06); }
.qbtn { flex: 1; height: 54px; border-radius: 27px; color: #fff; display: flex; align-items: center; justify-content: center; gap: 8px; font-weight: 600; font-size: 17px;
  box-shadow: inset 0 1px 0 rgba(255,255,255,.25), 0 8px 20px rgba(0,0,0,.12); }
.sheet { position: absolute; left: 0; right: 0; top: 58px; bottom: 0; border-radius: 38px 38px 0 0; overflow: hidden; }
.caret { display: inline-block; width: 3px; height: 58px; border-radius: 2px; background: ${Q.ink}; margin-left: 4px; vertical-align: -6px; }
.col { display: flex; flex-direction: column; align-items: center; gap: 14px; } .col b { font: 600 15px AlloText; color: #55555c; }
.tag { display: inline-block; font: 600 12px AlloText; letter-spacing: 1px; text-transform: uppercase; padding: 6px 12px; border-radius: 99px; margin-bottom: 14px; }
.close { background: #fff; border-radius: 36px; padding: 36px; display: flex; gap: 40px; margin-bottom: 52px; }
.close > div { flex: 1; }
.bar { position: relative; height: 230px; border-radius: 28px; overflow: hidden; background: #fff; border: 1px solid #e4e4e8; }
table { width: 100%; border-collapse: collapse; background: #fff; border-radius: 28px; overflow: hidden; }
td, th { text-align: left; vertical-align: top; padding: 18px 24px; font-size: 16px; line-height: 1.45; border-bottom: 1.5px dotted ${Q.dots}; }
th { font: 600 13px AlloText; letter-spacing: 1px; text-transform: uppercase; color: #6b6b73; }
td:first-child { font-weight: 600; width: 180px; } td:nth-child(2) { color: #55555c; width: 46%; }
`;

const tabCloseup = `<div class="close">
  <div><div class="tag" style="background:#ECE8FF;color:#5B3FE6">Before</div>
    <div class="bar" style="background:url(${img('home')}) bottom/393px auto no-repeat;background-size:100% auto;background-position:0 100%"></div></div>
  <div><div class="tag" style="background:#111;color:#fff">Quiet — your nav, refined</div>
    <div class="bar" style="transform-origin:0 0">
      <div style="position:absolute;inset:0;padding:22px 30px;font-size:17px">
        ${events.slice(5, 8).map(e => `<div style="display:flex;justify-content:space-between;padding:12px 0;opacity:.9"><span class="clamp1" style="max-width:520px">${esc(e.title)}</span><span class="num">${pct(yesOf(lead(e)))}</span></div>`).join(dots)}</div>
      <div class="qfade" style="height:170px"></div>
      <div class="qtabs" style="left:40px;right:40px;bottom:22px;height:76px">${['pebble', 'pie', 'clock', 'search', 'menu'].map((n, i) =>
        `<div class="qtab">${i === 0 ? '<div class="qpill" style="border-radius:38px;inset:2px 16px"></div>' : ''}<div style="position:relative">${svg(n, 34, i === 0)}</div></div>`).join('')}</div>
    </div></div>
</div>`;

const screens = [['onboarding', qOnboarding(), 'Welcome'], ['home', qHome(), 'Home'], ['market', qDetail(), 'Market'], ['trade', qTrade(), 'Trade'], ['portfolio-dark', qPortfolio(), 'Portfolio']];

const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
  <h1>Pulse — before vs Quiet</h1>
  <p class="sub">The same live Polymarket markets on both sides. Top: Pulse before. Bottom: your Figma nav bar carried through every screen — ink icons, one glass pill, the pebble mark, dotted rules, colour only where it means something. Both are mockups rendered in a browser; glass is approximated. (Current Portfolio is shown in dark mode; Quiet’s dark mode is still to design.)</p>
  <h2>The tab bar</h2><div class="h2sub">Where the idea started.</div>
  ${tabCloseup}
  <h2>Before</h2><div class="h2sub">Allo, Ultraviolet, Liquid Glass — the previous design.</div>
  <div class="band">${screens.map(([n, , l]) => `<div class="col">${current(n)}<b>${l}</b></div>`).join('')}</div>
  <h2>Quiet</h2><div class="h2sub">Your direction, with the same content. Mockups: the app follows them, screen by screen.</div>
  <div class="band">${screens.map(([, s, l]) => `<div class="col">${s}<b>${l}</b></div>`).join('')}</div>
  <h2>Element by element</h2><div class="h2sub" style="margin-bottom:16px">What changed.</div>
  <table><tr><th></th><th>Before</th><th>Quiet</th></tr>${TABLE.map(([a, b, c]) => `<tr><td>${a}</td><td>${b}</td><td>${c}</td></tr>`).join('')}</table>
</body></html>`;

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pulse-compare-'));
  fs.cpSync(path.join(__dirname, 'fonts'), path.join(dir, 'fonts'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'index.html'), html);
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2245, height: 1000 }, deviceScaleFactor: Number(process.env.SCALE || 1) });
  await page.goto('file://' + path.join(dir, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  await page.waitForLoadState('networkidle').catch(() => {});
  await page.waitForTimeout(1000);
  const out = process.env.OUT || path.join(ROOT, 'docs', 'design', 'early');
  await page.screenshot({ path: path.join(out, 'compare.png'), fullPage: true });
  // The Quiet row on its own, and each of its screens.
  const quiet = (await page.$$('.band'))[1];
  await quiet.screenshot({ path: path.join(out, 'quiet.png') });
  fs.mkdirSync(path.join(out, 'quiet'), { recursive: true });
  const names = ['welcome', 'home', 'market', 'trade', 'portfolio'];
  const phones = await quiet.$$('.phone');
  for (let i = 0; i < phones.length; i++) {
    await phones[i].screenshot({ path: path.join(out, 'quiet', names[i] + '.png') });
  }
  await browser.close();
  fs.rmSync(dir, { recursive: true, force: true });
  console.log('wrote', path.join(out, 'compare.png'), '· hero:', hero.title);
})();
