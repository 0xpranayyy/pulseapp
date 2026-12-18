// A browser reproduction of the current design, for review without a Mac.
//
// It is not the app. Colours are parsed out of Brand.swift and
// MarketCategory.swift, so the render cannot drift from the tokens; type is
// the bundled Allo; markets and the price line are live from Polymarket.
// Liquid Glass is approximated with backdrop blur, a white wash and a
// specular rim: the same idea, without the refraction iOS adds on device.
//
//   cd Supporting/render && SCALE=2 node redesign.js
//
// Writes docs/redesign.png (every screen) and docs/redesign/<screen>.png.
// OUT=<dir> writes there instead; SCALE sets the device pixel ratio.
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '../..');
const read = p => fs.readFileSync(path.join(ROOT, p), 'utf8');

// ---------- Tokens, parsed ----------

const brandSrc = read('PulseCore/Sources/PulseCore/Design/Brand.swift');
const T = { light: {}, dark: {} };
for (const m of brandSrc.matchAll(/static let (\w+) = Color\.adaptive\(light: "(\w{6})", dark: "(\w{6})"\)/g)) {
  T.light[m[1]] = '#' + m[2];
  T.dark[m[1]] = '#' + m[3];
}
const spectrum = [...brandSrc.match(/spectrum: \[Color\] = \[([\s\S]*?)\]/)[1]
  .matchAll(/"(\w{6})"/g)].map(m => '#' + m[1]);
for (const k of ['canvas', 'card', 'ink', 'accent', 'yes', 'no', 'hairline']) {
  if (!T.light[k]) throw new Error('Brand.' + k + ' not found: has Brand.swift changed shape?');
}

const catSrc = read('PulseCore/Sources/PulseCore/Models/MarketCategory.swift');
const CATS = ['sport', 'crypto', 'politics', 'economy', 'tech', 'culture', 'world', 'other'];
const blockAfter = (marker) => catSrc.slice(catSrc.indexOf(marker));
const hexes = (marker) => {
  const block = blockAfter(marker);
  return Object.fromEntries(CATS.map(c => [c, '#' + block.match(new RegExp(`case \\.${c}: "(\\w{6})"`))[1]]));
};
const FILL = hexes('fillHex');
const PANEL = hexes('panelHex');
const TITLE = Object.fromEntries(CATS.map(c => [c, catSrc.match(new RegExp(`case \\.${c}: "([^"]+)"`))[1]]));
const KEYWORDS = {};
for (const m of catSrc.matchAll(/\.(\w+): \[([^\]]+)\]/g)) {
  if (CATS.includes(m[1])) KEYWORDS[m[1]] = [...m[2].matchAll(/"([^"]+)"/g)].map(x => x[1]);
}
function categoryOf(event) {
  const tags = (event.tags || []).map(t => t.slug);
  for (const tag of tags) for (const c of CATS) if ((KEYWORDS[c] || []).includes(tag)) return c;
  return 'other';
}

// ---------- Live data ----------

const curl = (url) => JSON.parse(execFileSync('curl', ['-s', '--compressed', url], { maxBuffer: 1 << 26 }).toString());
const events = curl('https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false&limit=40');
const open = (e) => (e.markets || []).filter(m => m.active && !m.closed && m.outcomePrices);
const yesOf = (m) => parseFloat(JSON.parse(m.outcomePrices)[0]);
function lead(e) {
  return open(e).sort((a, b) => yesOf(b) - yesOf(a))[0];
}
// A featured market wants a live question, not a near-certainty.
const contested = events.filter(e => { const m = lead(e); return m && yesOf(m) > 0.15 && yesOf(m) < 0.85; });
const hero = contested[0];
const heroMarket = lead(hero);
const token = JSON.parse(heroMarket.clobTokenIds)[0];
let history = [];
try {
  history = curl(`https://data-api.polymarket.com/v2/prices-history?tokenId=${token}&interval=1m&bucketSeconds=21600`).data
    .map(p => p.price);
} catch { /* the chart falls back to the tug alone */ }

// ---------- Formatting ----------

const pct = p => p < 0.01 ? '<1%' : p > 0.99 ? '>99%' : Math.round(p * 100) + '%';
const cents = p => Math.min(99, Math.max(1, Math.round(p * 100))) + '¢';
const money = v => { const a = Math.abs(v);
  if (a >= 1e9) return '$' + (a / 1e9).toFixed(1) + 'B';
  if (a >= 1e6) return '$' + (a / 1e6).toFixed(1) + 'M';
  if (a >= 1e3) return '$' + (a / 1e3).toFixed(1) + 'K';
  return '$' + Math.round(a); };
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
const titleOf = (e) => e.title.replace(/\?$/, '?');

// ---------- Pieces ----------

const I = {
  house: '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z"/>',
  pie: '<path d="M11 3a9 9 0 1 0 10 10H11z"/><path d="M13 1.5V11h9.5A9.5 9.5 0 0 0 13 1.5z"/>',
  clock: '<path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm1 5v5.4l3.6 2.1-1 1.7L11 13.5V7z"/>',
  person: '<circle cx="12" cy="7.5" r="4.5"/><path d="M3 21c0-4.4 4-7.5 9-7.5s9 3.1 9 7.5z"/>',
  search: '<path d="M10.5 3a7.5 7.5 0 0 1 6 12l4.7 4.7-1.5 1.5-4.7-4.7A7.5 7.5 0 1 1 10.5 3zm0 2.2a5.3 5.3 0 1 0 0 10.6 5.3 5.3 0 0 0 0-10.6z"/>',
  back: '<path d="M15.5 4 7.5 12l8 8" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
  close: '<path d="M6 6l12 12M18 6 6 18" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/>',
  star: '<path d="m12 3 2.8 5.7 6.2.9-4.5 4.4 1 6.2L12 17.3 6.5 20.2l1-6.2L3 9.6l6.2-.9z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/>',
  more: '<circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/>',
  sort: '<path d="M4 7h16M7 12h10M10 17h4" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>',
  pulse: '<path d="M2 12h4l2.5-6 4 13 3-9 1.5 2H22" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7.5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
};
const icon = (name, size = 22, extra = '') => `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="currentColor" ${extra}>${I[name]}</svg>`;

const status = (ink) => `<div class="status" style="color:${ink}"><b>9:41</b>
  <span class="dots"><i></i><i></i><i></i><span class="batt"></span></span></div>`;

function tabBar(t, on) {
  const tabs = [['house', 'Home'], ['pie', 'Portfolio'], ['clock', 'Activity'], ['person', 'Profile']];
  return `<div class="tabbar">
    <div class="glass tabs">${tabs.map(([i, l], n) => `
      <div class="tab ${n === on ? 'on' : ''}" style="color:${n === on ? t.accent : t.ink}">
        ${n === on ? `<div class="tab-lens"></div>` : ''}${icon(i, 22)}<span>${l}</span></div>`).join('')}
    </div>
    <div class="glass searchtab" style="color:${t.ink}">${icon('search', 22)}</div>
  </div>`;
}

const art = (e, size, r) => e.image
  ? `<img class="art" src="${e.image}" style="width:${size}px;height:${size}px;border-radius:${r}px">`
  : `<div class="art" style="width:${size}px;height:${size}px;border-radius:${r}px"></div>`;

function tug(p, t, h = 10, knot = false) {
  return `<div class="tug" style="height:${h}px">
    <div style="flex:${p};background:${t.yes}"></div>
    <div style="flex:${1 - p};background:${t.no}"></div>
    ${knot ? `<div class="knot" style="left:calc(${p * 100}% - 7px)"></div>` : ''}
  </div>`;
}

function changeChip(c, t, filled = false) {
  if (c == null || Math.abs(c) < 0.005) return '';
  const up = c >= 0, pts = Math.round(Math.abs(c) * 100);
  return filled
    ? `<span class="chip" style="background:${up ? t.yes : t.no};color:#fff">${up ? '▲' : '▼'} ${pts} today</span>`
    : `<span class="num" style="color:${up ? t.yesInk : t.noInk};font-size:12px;font-weight:600">${up ? '▲' : '▼'} ${pts}</span>`;
}

function compactRow(e, t, rank) {
  const c = categoryOf(e), m = lead(e);
  const multi = open(e).length > 1;
  const right = multi
    ? `<div style="text-align:right"><div class="num" style="font-weight:600;font-size:15px;color:${t.ink}">${pct(yesOf(m))}</div>
         <div style="font-size:12px;color:${t.inkTertiary};max-width:86px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(m.groupItemTitle || 'Yes')}</div></div>`
    : `<div style="text-align:right"><div class="num" style="font-weight:600;font-size:15px;color:${t.ink}">${pct(yesOf(m))}</div>${changeChip(m.oneDayPriceChange, t)}</div>`;
  return `<div class="crow">
    ${rank ? `<div class="num" style="width:16px;color:${t.inkTertiary};font-size:13px;font-weight:500">${rank}</div>` : ''}
    ${art(e, 44, 12)}
    <div style="flex:1;min-width:0">
      <div class="clamp2" style="font-weight:500;font-size:16px;line-height:1.25;color:${t.ink}">${esc(titleOf(e))}</div>
      <div style="display:flex;align-items:center;gap:5px;margin-top:3px;font-size:12px;font-weight:500;color:${t.inkTertiary}">
        <i class="dot" style="background:${FILL[c]}"></i>${TITLE[c]} · ${money(e.volume24hr || e.volume || 0)} vol</div>
    </div>${right}</div>`;
}

const rowGroup = (rows, t) => `<div class="card" style="background:${t.card};border-color:${t.hairline}">
  ${rows.join(`<div style="height:1px;background:${t.hairline};margin-left:76px"></div>`)}</div>`;

// ---------- Screens ----------

function onboarding() {
  const s = spectrum;
  return `<div class="phone" style="background:${s[6]}">
    <div class="mesh" style="background:
      radial-gradient(60% 45% at 18% 22%, ${s[3]}cc, transparent 70%),
      radial-gradient(55% 40% at 85% 30%, ${s[5]}aa, transparent 70%),
      radial-gradient(70% 50% at 55% 55%, ${s[4]}bb, transparent 70%),
      radial-gradient(80% 60% at 30% 70%, ${s[1]}cc, transparent 75%),
      linear-gradient(180deg, ${s[0]}, ${s[2]} 60%, ${s[6]})"></div>
    <div class="shade"></div>
    ${status('#fff')}
    <div style="position:absolute;top:62px;left:20px;right:20px;display:flex;align-items:center;gap:14px">
      <div class="rail">${[1, 0, 0, 0, 0].map(on => `<i style="background:${on ? '#fff' : 'rgba(255,255,255,.22)'}"></i>`).join('')}</div>
      <div style="color:rgba(255,255,255,.75);font-weight:600;font-size:15px">Skip</div>
    </div>
    <div style="position:absolute;left:20px;top:250px;display:flex;align-items:center;gap:15px">
      <div class="glass tinted" style="--tint:${T.light.accent};width:52px;height:52px;border-radius:16px;display:grid;place-items:center;color:#fff">${icon('pulse', 26)}</div>
      <div class="display" style="font-size:38px;color:#fff;letter-spacing:-1.6px">Pulse</div>
    </div>
    <div style="position:absolute;left:20px;right:20px;bottom:168px">
      <div class="display" style="font-size:44px;line-height:1.02;letter-spacing:-1.6px;color:#fff">Trade what you think will happen.</div>
      <div style="margin-top:14px;font-size:17px;line-height:1.4;color:rgba(255,255,255,.75)">Elections, sport, crypto, the news. Every price is set by people putting money behind what they believe.</div>
    </div>
    <div style="position:absolute;left:20px;right:20px;bottom:56px">
      <div class="glass btn" style="--tint:#ffffff;background:rgba(255,255,255,.92);color:#120A2E">Get started</div>
      <div style="text-align:center;margin-top:14px;font-size:12px;font-weight:500;color:rgba(255,255,255,.7)">Takes about a minute. Browsing needs no account.</div>
    </div>
    <div class="homebar" style="background:#fff"></div>
  </div>`;
}

function home() {
  const t = T.light;
  const feat = contested.slice(0, 3);
  const trending = events.filter(e => !feat.includes(e)).slice(0, 5);
  const card = (e, w) => {
    const c = categoryOf(e), m = lead(e), multi = open(e).length > 1;
    return `<div class="card feat" style="width:${w}px;background:${t.card};border-color:${t.hairline}">
      <div class="feat-art" style="background:${PANEL[c]}">
        ${e.image ? `<img src="${e.image}">` : ''}
        <div class="fade" style="background:linear-gradient(180deg, ${PANEL[c]}26 0%, ${PANEL[c]}b3 45%, ${PANEL[c]} 85%)"></div>
        <div class="feat-copy">
          <div style="display:flex;justify-content:space-between;font-size:11px;font-weight:600;letter-spacing:1.1px;opacity:.9">
            <span>${TITLE[c].toUpperCase()}</span><span class="num" style="letter-spacing:0">${money(e.volume24hr || 0)}</span></div>
          <div style="flex:1"></div>
          <div class="display clamp3" style="font-size:22px;line-height:1.12;letter-spacing:-.6px">${esc(titleOf(e))}</div>
          <div style="display:flex;align-items:baseline;gap:8px;margin-top:6px">
            <span class="display num" style="font-size:40px;letter-spacing:-.6px">${pct(yesOf(m))}</span>
            ${multi ? `<span style="font-size:14px;font-weight:600;opacity:.85">${esc(m.groupItemTitle)}</span>` : changeChip(m.oneDayPriceChange, t, true)}
          </div>
        </div>
      </div>
      <div style="padding:16px">
        ${multi ? `<div style="display:flex;justify-content:space-between;font-size:14px;font-weight:500;color:${t.inkSecondary}">
          <span>${open(e).length} outcomes</span><span style="color:${t.accent}">→</span></div>` : tug(yesOf(m), t)}
      </div>
    </div>`;
  };
  return `<div class="phone" style="background:${t.canvas}">
    ${status(t.ink)}
    <div class="scroll" style="top:0">
      <div style="padding:58px 20px 0">
        <div class="display" style="font-size:34px;letter-spacing:-.6px;color:${t.ink}">Markets</div>
      </div>
      <div style="display:flex;gap:12px;padding:14px 20px 0;overflow:hidden">${feat.map(e => card(e, 318)).join('')}</div>
      <div class="sechead" style="color:${t.ink}">Trending<span style="color:${t.inkTertiary}">Most traded in 24 hours</span></div>
      <div style="padding:0 20px">${rowGroup(trending.map((e, i) => compactRow(e, t, i + 1)), t)}</div>
    </div>
    <div class="edge-top" style="background:linear-gradient(${t.canvas}, ${t.canvas}00)"></div>
    <div class="edge-bottom" style="background:linear-gradient(${t.canvas}00, ${t.canvas})"></div>
    ${tabBar(t, 0)}
    <div class="homebar" style="background:${t.ink}"></div>
  </div>`;
}

function chart(values, t, w, h) {
  if (values.length < 2) return '';
  const min = Math.min(...values), max = Math.max(...values), pad = Math.max(0.02, (max - min) * 0.15);
  const lo = min - pad, hi = max + pad;
  const pts = values.map((v, i) => [(i / (values.length - 1)) * w, h - ((v - lo) / (hi - lo)) * h]);
  const d = pts.map((p, i) => (i ? 'L' : 'M') + p[0].toFixed(1) + ',' + p[1].toFixed(1)).join('');
  const up = values[values.length - 1] >= values[0];
  const colour = up ? t.yesInk : t.noInk;
  const [ex, ey] = pts[pts.length - 1];
  return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="overflow:visible;display:block">
    <defs><linearGradient id="area" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="${colour}" stop-opacity=".18"/><stop offset="1" stop-color="${colour}" stop-opacity="0"/></linearGradient></defs>
    ${[0.25, 0.5, 0.75].map(f => `<line x1="0" x2="${w}" y1="${h * f}" y2="${h * f}" stroke="${t.hairline}" stroke-dasharray="2 4"/>`).join('')}
    <path d="${d}L${w},${h}L0,${h}Z" fill="url(#area)"/>
    <path d="${d}" fill="none" stroke="${colour}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round"/>
    <circle cx="${ex}" cy="${ey}" r="9" fill="${colour}" opacity=".18"/><circle cx="${ex}" cy="${ey}" r="4.5" fill="${colour}" stroke="${t.card}" stroke-width="2"/>
  </svg>`;
}

function detail() {
  const t = T.light, e = hero, m = heroMarket, c = categoryOf(e), p = yesOf(m);
  const label = m.groupItemTitle || 'Yes';
  return `<div class="phone" style="background:${t.canvas}">
    <div class="stage" style="background:${PANEL[c]}">
      ${e.image ? `<img src="${e.image}">` : ''}
      <div class="fade" style="background:linear-gradient(180deg, ${PANEL[c]}33, ${PANEL[c]}d9 70%, ${PANEL[c]})"></div>
      <div class="fade" style="top:auto;bottom:-1px;height:30px;background:linear-gradient(${PANEL[c]}00, ${t.canvas})"></div>
    </div>
    ${status('#fff')}
    <div style="position:absolute;top:54px;left:16px;right:16px;display:flex;align-items:center;gap:8px;z-index:3">
      <div class="glass circ" style="color:#fff">${icon('back', 20)}</div><div style="flex:1"></div>
      <div class="glass pillgroup" style="color:#fff"><span>${icon('star', 20)}</span><span>${icon('pulse', 20)}</span></div>
      <div class="glass circ" style="color:#fff">${icon('more', 20)}</div>
    </div>
    <div class="scroll" style="top:0">
      <div style="padding:112px 20px 0;color:#fff">
        <div style="display:flex;align-items:center;gap:12px">
          ${art(e, 72, 18)}
          <div>
            <div style="font-size:11px;font-weight:600;letter-spacing:1.1px;opacity:.85">${TITLE[c].toUpperCase()}</div>
            <div class="glass live" style="margin-top:6px"><i></i>Live</div>
          </div>
        </div>
        <div class="display" style="font-size:28px;line-height:1.1;letter-spacing:-.6px;margin-top:16px">${esc(titleOf(e))}</div>
        <div style="font-size:15px;font-weight:500;opacity:.85;margin-top:6px">${esc(label)}</div>
        <div style="display:flex;align-items:baseline;gap:10px;margin-top:14px">
          <span class="display num" style="font-size:64px;letter-spacing:-1.6px;line-height:1">${pct(p)}</span>
          <span style="font-size:15px;font-weight:500;opacity:.85">chance</span>
          ${changeChip(m.oneDayPriceChange, t, true)}
        </div>
        <div style="margin-top:16px">${tug(p, t, 14, true)}</div>
        <div style="display:flex;justify-content:space-between;margin-top:8px;font-size:13px;font-weight:600">
          <span>Yes ${cents(p)}</span><span>No ${cents(1 - p)}</span></div>
      </div>
      <div style="padding:34px 20px 0">
        <div style="display:flex;gap:8px;margin-bottom:12px">${['1D', '1W', '1M', 'All'].map((x, i) =>
          `<span class="fchip" style="${i === 2 ? `background:${t.ink};color:${t.canvas};border-color:${t.ink}` : `color:${t.ink};border-color:${t.hairline}`}">${x}</span>`).join('')}</div>
        <div class="card" style="padding:18px 16px 14px;background:${t.card};border-color:${t.hairline}">
          ${chart(history.slice(-120), t, 321, 150)}
          <div style="display:flex;justify-content:space-between;margin-top:10px;font-size:12px;font-weight:500;color:${t.inkTertiary}">
            <span>Past month · ${esc(label)}</span><span class="num">${money(e.volume24hr || 0)} today</span></div>
        </div>
        <div class="sechead" style="padding:22px 0 10px;color:${t.ink}">About</div>
        <div style="font-size:15px;line-height:1.45;color:${t.inkSecondary}" class="clamp3">${esc((m.description || e.description || '').slice(0, 220))}</div>
      </div>
    </div>
    <div class="edge-bottom" style="height:150px;background:linear-gradient(${t.canvas}00, ${t.canvas} 70%)"></div>
    <div class="glassbar">
      <div class="glass btn tinted" style="--tint:${t.yes};flex:1;color:#fff">Buy Yes <span class="num" style="opacity:.85;font-weight:500">${cents(p)}</span></div>
      <div class="glass btn tinted" style="--tint:${t.no};flex:1;color:#fff">Buy No <span class="num" style="opacity:.85;font-weight:500">${cents(1 - p)}</span></div>
    </div>
    <div class="homebar" style="background:${t.ink}"></div>
  </div>`;
}

function trade() {
  const t = T.light, e = hero, m = heroMarket, c = categoryOf(e), p = yesOf(m);
  const spend = 50, shares = spend / p, payout = shares;
  const seg = (items, sel, filled) => `<div class="seg" style="background:${t.cardSunken}">${items.map((x, i) =>
    `<span style="${i === sel ? (filled ? `background:${t.ink};color:${t.canvas}` : `background:${t.card};color:${t.ink};box-shadow:0 0 0 1px ${t.hairline} inset`) : `color:${t.inkSecondary}`}">${x}</span>`).join('')}</div>`;
  const row = (l, v, col = t.ink, big = false) => `<div style="display:flex;justify-content:space-between;font-size:14px;color:${t.inkSecondary};padding:4px 0">
    <span>${l}</span><span class="num" style="color:${col};font-weight:${big ? 600 : 500};font-size:${big ? 17 : 13}px">${v}</span></div>`;
  return `<div class="phone" style="background:#000">
    <div style="position:absolute;inset:0;background:${PANEL[c]};opacity:.55;filter:blur(2px)"></div>
    ${status('#fff')}
    <div class="sheet" style="background:${t.canvas}">
      <div style="display:flex;align-items:center;padding:14px 16px 6px;position:relative">
        <div class="glass circ" style="color:${t.ink}">${icon('close', 18)}</div>
        <div style="position:absolute;left:0;right:0;text-align:center;font-weight:600;font-size:16px;color:${t.ink};pointer-events:none">Buy ${esc(m.groupItemTitle || 'Yes')}</div>
      </div>
      <div style="padding:10px 20px 0">
        <div style="display:flex;align-items:center;gap:12px">
          ${art(e, 52, 15)}
          <div style="flex:1;min-width:0"><div class="clamp2" style="font-weight:600;font-size:16px;color:${t.ink}">${esc(titleOf(e))}</div>
            <div style="font-size:12px;font-weight:500;color:${t.inkSecondary};margin-top:2px">${esc(m.groupItemTitle || '')}</div></div>
          <span class="chip" style="background:${t.yes};color:#fff;height:30px;padding:0 12px;font-size:15px">Yes</span>
        </div>
        <div style="margin-top:14px">${tug(p, t, 10)}</div>
        <div style="display:flex;gap:8px;margin-top:18px">${seg(['Buy', 'Sell'], 0, true)}${seg(['Market', 'Limit'], 0, false)}</div>
        <div class="card" style="margin-top:16px;padding:16px;background:${t.card};border-color:${t.hairline};border-radius:30px">
          <div style="display:flex;justify-content:space-between;font-size:14px;font-weight:500;color:${t.inkSecondary}">
            <span>You spend</span><span style="font-size:12px">$412.80 available</span></div>
          <div class="display num" style="font-size:48px;letter-spacing:-1px;color:${t.ink};margin:6px 0 12px"><span style="color:${t.inkTertiary}">$</span>${spend}<span class="caret" style="background:${t.accent}"></span></div>
          <div style="display:flex;gap:8px">${['$10', '$25', '$50', '$100'].map(x =>
            `<span class="preset" style="background:${t.cardSunken};color:${t.ink}">${x}</span>`).join('')}</div>
        </div>
        <div style="margin-top:12px;padding:16px;border-radius:30px;background:${t.cardSunken}">
          <div style="display:flex;gap:12px">
            <div style="flex:1"><div class="over" style="color:${t.inkTertiary}">YOU GET</div>
              <div class="num" style="font-size:20px;font-weight:600;color:${t.ink}">${shares.toFixed(1)} sh</div>
              <div style="font-size:12px;font-weight:500;color:${t.inkTertiary}">est. at ${cents(p)}</div></div>
            <div style="flex:1"><div class="over" style="color:${t.inkTertiary}">IF YES, YOU GET</div>
              <div class="num" style="font-size:20px;font-weight:600;color:${t.ink}">$${payout.toFixed(2)}</div>
              <div style="font-size:12px;font-weight:500;color:${t.inkTertiary}">+$${(payout - spend).toFixed(2)} profit</div></div>
          </div>
          <div style="height:1px;background:${t.hairline};margin:12px 0 6px"></div>
          ${row('Total cost', '$' + spend.toFixed(2), t.ink, true)}
          ${row('If No, you lose', '$' + spend.toFixed(2), t.no)}
        </div>
      </div>
      <div class="glassbar" style="bottom:34px">
        <div class="glass btn tinted" style="--tint:${t.yes};flex:1;color:#fff">Review · $${spend.toFixed(2)}</div>
      </div>
      <div class="homebar" style="background:${t.ink}"></div>
    </div>
  </div>`;
}

function portfolio() {
  const t = T.dark;
  const rows = contested.slice(1, 4).map((e, i) => {
    const m = lead(e), p = yesOf(m), entry = Math.max(0.03, p - [0.08, -0.05, 0.12][i]);
    const value = [184.2, 96.5, 61.3][i], pnl = value - value * entry / p, yes = i !== 1;
    const tint = yes ? t.yesInk : t.noInk;
    return `<div class="card" style="padding:16px;background:${t.card};border-color:${t.hairline};margin-bottom:12px">
      <div style="display:flex;gap:12px;align-items:flex-start">
        ${art(e, 48, 14)}
        <div style="flex:1;min-width:0"><div class="clamp2" style="font-weight:600;font-size:16px;color:${t.ink}">${esc(titleOf(e))}</div>
          <div style="display:flex;gap:6px;margin-top:5px;align-items:center">
            <span class="chip" style="background:${yes ? t.yesTint : t.noTint};color:${tint};font-size:12px">${yes ? 'Yes' : 'No'}</span>
            <span style="font-size:12px;font-weight:500;color:${t.inkSecondary}">${esc(m.groupItemTitle || '')}</span></div></div>
        <div style="text-align:right"><div class="num" style="font-weight:600;font-size:17px;color:${t.ink}">$${value.toFixed(2)}</div>
          <div class="num" style="font-size:12px;font-weight:600;color:${pnl >= 0 ? t.yesInk : t.noInk}">${pnl >= 0 ? '+' : '−'}$${Math.abs(pnl).toFixed(2)}</div></div>
      </div>
      <div style="position:relative;height:18px;margin-top:14px">
        <div style="position:absolute;top:5px;left:0;right:0;height:8px;border-radius:4px;background:${t.cardSunken}"></div>
        <div style="position:absolute;top:5px;left:0;width:${(yes ? p : 1 - p) * 100}%;height:8px;border-radius:4px;background:${yes ? t.yes : t.no}"></div>
        <div style="position:absolute;top:0;left:calc(${(yes ? entry : 1 - entry) * 100}% - 2px);width:4px;height:18px;border-radius:2px;background:${t.ink};box-shadow:0 0 0 1px ${t.card}"></div>
      </div>
    </div>`;
  }).join('');
  const stat = (l, v, c) => `<div style="flex:1"><div class="over" style="color:${t.inkTertiary}">${l}</div>
    <div class="num" style="font-size:17px;font-weight:600;color:${c || t.ink};margin-top:2px">${v}</div></div>`;
  return `<div class="phone" style="background:${t.canvas}">
    ${status(t.ink)}
    <div class="scroll" style="top:0">
      <div style="padding:58px 20px 0">
        <div class="display" style="font-size:34px;letter-spacing:-.6px;color:${t.ink}">Portfolio</div>
        <div style="margin-top:18px;font-size:14px;font-weight:500;color:${t.inkSecondary}">Positions value</div>
        <div class="display num" style="font-size:64px;letter-spacing:-1.6px;color:${t.ink};line-height:1.05">$342.00</div>
        <div class="num" style="font-size:14px;font-weight:500;color:${t.yesInk};margin-top:4px">↗ +$38.40 <span style="color:${t.inkTertiary}">+12.6% all time</span></div>
        <div class="card" style="display:flex;gap:14px;padding:16px;margin-top:18px;background:${t.card};border-color:${t.hairline};border-radius:30px">
          ${stat('UNREALISED', '+$31.20', t.yesInk)}<div style="width:1px;background:${t.hairline}"></div>
          ${stat('REALISED', '+$7.20', t.yesInk)}<div style="width:1px;background:${t.hairline}"></div>
          ${stat('IF ALL CORRECT', '$611.80')}
        </div>
        <div style="display:flex;gap:8px;margin:18px 0 14px">${['Open', 'Redeemable', 'Closed'].map((x, i) =>
          `<span class="fchip" style="${i === 0 ? `background:${t.ink};color:${t.canvas};border-color:${t.ink}` : `color:${t.ink};border-color:${t.hairline}`}">${x}</span>`).join('')}</div>
        ${rows}
      </div>
    </div>
    <div class="edge-top" style="background:linear-gradient(${t.canvas}, ${t.canvas}00)"></div>
    <div class="edge-bottom" style="background:linear-gradient(${t.canvas}00, ${t.canvas})"></div>
    ${tabBar(t, 1).replace(/class="glass /g, 'class="glass dark ')}
    <div class="homebar" style="background:${t.ink}"></div>
  </div>`;
}

// ---------- Page ----------

const css = `
@font-face { font-family: AlloText; src: url(fonts/AlloText-Regular.woff2); font-weight: 400; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloText; src: url(fonts/AlloText-Bold.woff2); font-weight: 700; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Medium.woff2); font-weight: 500; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-SemiBold.woff2); font-weight: 600; }
@font-face { font-family: AlloDisplay; src: url(fonts/AlloDisplay-Bold.woff2); font-weight: 700; }
* { margin: 0; padding: 0; box-sizing: border-box; -webkit-font-smoothing: antialiased; }
body { font-family: AlloText, system-ui; background: #e9e7e1; display: flex; flex-wrap: wrap; gap: 32px; padding: 40px; width: 2245px; }
.caption { width: 100%; font: 600 15px AlloText; color: #54545C; letter-spacing: .2px; }
.caption b { font: 700 28px AlloDisplay; color: #111113; letter-spacing: -.8px; display: block; margin-bottom: 4px; }
.phone { width: 393px; height: 852px; border-radius: 56px; overflow: hidden; position: relative; flex: none;
  box-shadow: 0 30px 70px rgba(20,16,40,.28), 0 0 0 10px #111, 0 0 0 11px #333; }
.display { font-family: AlloDisplay; font-weight: 700; }
.num { font-variant-numeric: tabular-nums; }
.over { font-size: 11px; font-weight: 600; letter-spacing: 1.1px; }
.clamp2, .clamp3 { display: -webkit-box; -webkit-box-orient: vertical; overflow: hidden; }
.clamp2 { -webkit-line-clamp: 2; } .clamp3 { -webkit-line-clamp: 3; }
.status { position: absolute; top: 0; left: 0; right: 0; height: 50px; padding: 17px 34px 0 46px; display: flex;
  justify-content: space-between; font-size: 17px; z-index: 5; }
.status .dots { display: flex; gap: 3px; align-items: center; }
.status .dots i { width: 4px; height: 4px; border-radius: 2px; background: currentColor; }
.status .batt { width: 25px; height: 12px; border-radius: 4px; border: 1.5px solid currentColor; margin-left: 6px; opacity: .9; }
.homebar { position: absolute; bottom: 8px; left: 50%; transform: translateX(-50%); width: 136px; height: 5px; border-radius: 3px; z-index: 9; }
.scroll { position: absolute; left: 0; right: 0; bottom: 0; overflow: hidden; }
.edge-top { position: absolute; top: 0; left: 0; right: 0; height: 56px; z-index: 4; pointer-events: none; }
.edge-bottom { position: absolute; bottom: 0; left: 0; right: 0; height: 120px; z-index: 4; pointer-events: none; }
.card { border: 1px solid; border-radius: 26px; overflow: hidden; }
.art { object-fit: cover; flex: none; background: #ccc; box-shadow: 0 0 0 1px rgba(0,0,0,.06) inset; }
.dot { width: 6px; height: 6px; border-radius: 3px; display: inline-block; }
.crow { display: flex; align-items: center; gap: 12px; padding: 12px 16px; }
.sechead { padding: 26px 20px 12px; font: 700 22px AlloDisplay; letter-spacing: -.6px; display: flex; flex-direction: column; }
.sechead span { font: 500 13px AlloText; letter-spacing: 0; margin-top: 2px; }
.tug { position: relative; display: flex; gap: 3px; border-radius: 99px; }
.tug > div:not(.knot) { border-radius: 99px; }
.knot { position: absolute; top: 50%; width: 14px; height: 14px; margin-top: -7px; border-radius: 7px; background: #fff;
  box-shadow: 0 1px 4px rgba(0,0,0,.3); }
.chip { display: inline-flex; align-items: center; height: 24px; padding: 0 9px; border-radius: 99px; font-size: 12px; font-weight: 600; font-variant-numeric: tabular-nums; }
.feat { flex: none; display: flex; flex-direction: column; }
.feat-art { position: relative; height: 236px; color: #fff; overflow: hidden; }
.feat-art img, .stage img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; opacity: .75; }
.stage img { filter: blur(40px); opacity: .55; transform: scale(1.3); }
.fade { position: absolute; inset: 0; }
.feat-copy { position: absolute; inset: 0; padding: 16px; display: flex; flex-direction: column; }
.stage { position: absolute; top: 0; left: 0; right: 0; height: 470px; overflow: hidden; }
.mesh { position: absolute; inset: -10%; filter: blur(30px) saturate(1.2); }
.shade { position: absolute; inset: 0; background: linear-gradient(180deg, transparent 35%, rgba(11,11,13,.55) 75%, rgba(11,11,13,.85)); }
.rail { flex: 1; display: flex; gap: 6px; } .rail i { flex: 1; height: 4px; border-radius: 2px; }
/* Liquid Glass, approximated: blur and saturate what is behind, a faint
   wash, a bright rim on top and a darker one beneath, a soft drop. */
.glass { position: relative; backdrop-filter: blur(14px) saturate(1.8); -webkit-backdrop-filter: blur(14px) saturate(1.8);
  background: rgba(255,255,255,.42);
  box-shadow: inset 0 1px 0 rgba(255,255,255,.85), inset 0 -1px 0 rgba(255,255,255,.25), inset 0 0 0 .5px rgba(255,255,255,.5),
    0 8px 24px rgba(0,0,0,.12); }
.glass.dark { background: rgba(40,40,48,.5);
  box-shadow: inset 0 1px 0 rgba(255,255,255,.22), inset 0 0 0 .5px rgba(255,255,255,.14), 0 8px 24px rgba(0,0,0,.4); }
.glass.tinted { background: color-mix(in srgb, var(--tint) 86%, transparent);
  box-shadow: inset 0 1px 0 rgba(255,255,255,.45), inset 0 -1px 0 rgba(0,0,0,.12), 0 8px 22px color-mix(in srgb, var(--tint) 35%, transparent); }
.btn { height: 54px; border-radius: 27px; display: flex; align-items: center; justify-content: center; gap: 8px; font-weight: 600; font-size: 17px; }
.circ { width: 44px; height: 44px; border-radius: 22px; display: grid; place-items: center; }
.pillgroup { height: 44px; border-radius: 22px; display: flex; align-items: center; gap: 16px; padding: 0 14px; }
.live { display: inline-flex; align-items: center; gap: 6px; height: 24px; padding: 0 10px; border-radius: 12px; font-size: 12px; font-weight: 600; background: rgba(255,255,255,.2); }
.live i { width: 7px; height: 7px; border-radius: 4px; background: #fff; box-shadow: 0 0 0 3px rgba(255,255,255,.3); }
.tabbar { position: absolute; left: 20px; right: 20px; bottom: 26px; display: flex; gap: 10px; z-index: 6; }
.tabs { flex: 1; height: 62px; border-radius: 31px; display: flex; align-items: center; padding: 0 4px; }
.tab { flex: 1; position: relative; display: flex; flex-direction: column; align-items: center; gap: 2px; font-size: 10px; font-weight: 600; height: 54px; justify-content: center; }
.tab span { position: relative; } .tab svg { position: relative; }
.tab-lens { position: absolute; inset: 0; border-radius: 27px; background: rgba(120,120,128,.14); }
.searchtab { width: 62px; height: 62px; border-radius: 31px; display: grid; place-items: center; }
.glassbar { position: absolute; left: 20px; right: 20px; bottom: 34px; display: flex; gap: 10px; z-index: 6; }
.fchip { height: 34px; padding: 0 14px; border-radius: 17px; border: 1px solid; display: inline-flex; align-items: center; font-size: 14px; font-weight: 500; }
.sheet { position: absolute; left: 0; right: 0; top: 58px; bottom: 0; border-radius: 38px 38px 0 0; overflow: hidden;
  box-shadow: 0 -1px 0 rgba(255,255,255,.6) inset; }
.seg { flex: 1; display: flex; padding: 3px; border-radius: 22px; }
.seg span { flex: 1; height: 40px; border-radius: 20px; display: grid; place-items: center; font-size: 14px; font-weight: 500; }
.preset { flex: 1; height: 44px; border-radius: 22px; display: grid; place-items: center; font-size: 14px; font-weight: 500; }
.caret { display: inline-block; width: 3px; height: 42px; border-radius: 2px; margin-left: 3px; vertical-align: -6px; }
`;

const screens = [
  ['Onboarding', onboarding()], ['Home', home()], ['Market', detail()], ['Trade', trade()], ['Portfolio · dark', portfolio()],
];
const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
  <div class="caption"><b>Pulse — Allo, Ultraviolet, Liquid Glass</b>Live Polymarket markets and prices · sample portfolio · colours parsed from Brand.swift · glass approximated in CSS</div>
  ${screens.map(([, s]) => s).join('')}
</body></html>`;
const htmlPath = path.join(require('os').tmpdir(), 'pulse-redesign-' + process.pid);
fs.mkdirSync(htmlPath, { recursive: true });
fs.cpSync(path.join(__dirname, 'fonts'), path.join(htmlPath, 'fonts'), { recursive: true });
fs.writeFileSync(path.join(htmlPath, 'index.html'), html);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 2245, height: 1000 }, deviceScaleFactor: Number(process.env.SCALE || 1) });
  await page.goto('file://' + path.join(htmlPath, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  await page.waitForLoadState('networkidle').catch(() => {});
  await page.waitForTimeout(1200);
  const out = process.env.OUT || path.join(ROOT, 'docs');
  fs.mkdirSync(path.join(out, 'redesign'), { recursive: true });
  await page.screenshot({ path: path.join(out, 'redesign.png'), fullPage: true });
  const names = ['onboarding', 'home', 'market', 'trade', 'portfolio-dark'];
  const phones = await page.locator('.phone').all();
  for (let i = 0; i < phones.length; i++) {
    await phones[i].screenshot({ path: path.join(out, 'redesign', names[i] + '.png') });
  }
  console.log(`rendered ${phones.length} screens; featured: ${hero.title}; history points: ${history.length}`);
  await browser.close();
  fs.rmSync(htmlPath, { recursive: true, force: true });
})();
