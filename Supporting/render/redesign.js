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

// Onboarding: the five steps of OnboardingView, on the brand stage.
const ob = {
  stage() {
    const s = spectrum;
    return `<div class="mesh" style="background:
      radial-gradient(60% 45% at 18% 22%, ${s[3]}cc, transparent 70%),
      radial-gradient(55% 40% at 85% 30%, ${s[5]}aa, transparent 70%),
      radial-gradient(70% 50% at 55% 55%, ${s[4]}bb, transparent 70%),
      radial-gradient(80% 60% at 30% 70%, ${s[1]}cc, transparent 75%),
      linear-gradient(180deg, ${s[0]}, ${s[2]} 60%, ${s[6]})"></div>
    <div class="shade"></div>${status('#fff')}`;
  },
  top(step) {
    const p = step / 4;
    if (step === 0) return '';
    return `<div style="position:absolute;top:58px;left:20px;right:20px;display:flex;align-items:center;gap:12px;z-index:3">
      <div class="glass dark circ" style="color:#fff">${icon('back', 18)}</div>
      <div style="flex:1;height:8px;border-radius:4px;background:rgba(255,255,255,.16);position:relative">
        <div style="position:absolute;left:0;top:0;bottom:0;width:${Math.max(4, p * 100)}%;border-radius:4px;
          background:linear-gradient(90deg,#fff,#C9BEFF);box-shadow:0 0 12px #8A76FFcc"></div></div>
      <div style="color:rgba(255,255,255,.8);font-weight:500;font-size:14px;width:40px;text-align:right;${step === 4 ? 'opacity:0' : ''}">Skip</div>
    </div>`;
  },
  bottom(title, note, disabled = false) {
    return `<div style="position:absolute;left:20px;right:20px;bottom:40px;z-index:3">
      <div class="glass btn" style="background:rgba(255,255,255,${disabled ? '.35' : '.94'});color:#120A2E">${title}</div>
      <div style="text-align:center;margin-top:12px;min-height:16px;font-size:12px;font-weight:500;color:rgba(255,255,255,.7)">${note}</div>
    </div><div class="homebar" style="background:#fff"></div>`;
  },
  heading(eyebrow, title, message) {
    return `${eyebrow ? `<div class="over" style="color:#C9BEFF">${eyebrow.toUpperCase()}</div>` : ''}
      <div class="display" style="font-size:44px;line-height:1.02;letter-spacing:-1.6px;color:#fff;margin-top:${eyebrow ? 12 : 0}px">${title}</div>
      <div style="margin-top:12px;font-size:17px;line-height:1.42;color:rgba(255,255,255,.78)">${message}</div>`;
  },
  page(step, inner, bottom) {
    return `<div class="phone" style="background:${spectrum[6]}">${ob.stage()}${ob.top(step)}
      <div style="position:absolute;left:20px;right:20px;top:${step ? 126 : 0}px;bottom:130px;${step ? '' : 'display:flex;flex-direction:column'}">${inner}</div>
      ${bottom}</div>`;
  },
  lesson: (inner, extra = '') => `<div class="glass dark" style="border-radius:30px;padding:16px;color:#fff;${extra}">${inner}</div>`,

  welcome() {
    const live = events.filter(e => { const m = lead(e); return m && yesOf(m) >= 0.03 && yesOf(m) <= 0.97; }).slice(0, 12);
    const chip = (e) => {
      const m = lead(e), multi = open(e).length > 1, c = categoryOf(e);
      return `<div style="flex:none;height:38px;padding:0 14px;border-radius:19px;display:flex;align-items:center;gap:8px;
        background:rgba(255,255,255,.09);box-shadow:inset 0 0 0 1px rgba(255,255,255,.14);color:#fff;font-size:14px;white-space:nowrap">
        <i class="dot" style="background:${FILL[c]}"></i>
        ${multi ? `<b style="font-weight:500">${esc(m.groupItemTitle)}</b><span style="opacity:.6;max-width:150px;overflow:hidden;text-overflow:ellipsis">${esc(titleOf(e))}</span>`
                : `<b style="font-weight:500;max-width:210px;overflow:hidden;text-overflow:ellipsis">${esc(titleOf(e))}</b>`}
        <span class="num" style="font-weight:600;font-size:15px">${pct(yesOf(m))}</span></div>`;
    };
    const row = (list, shift) => `<div style="display:flex;gap:8px;margin-left:${shift}px">${list.map(chip).join('')}</div>`;
    return ob.page(0, `
      <div style="flex:1"></div>
      <div style="display:flex;align-items:center;gap:14px">
        <div class="glass tinted" style="--tint:${T.light.accent};width:56px;height:56px;border-radius:17px;display:grid;place-items:center;color:#fff">${icon('pulse', 28)}</div>
        <div class="display" style="font-size:40px;color:#fff;letter-spacing:-1.6px">Pulse</div></div>
      <div style="flex:1;min-height:24px"></div>
      <div style="display:flex;align-items:center;gap:7px" class="over"><i class="dot" style="width:7px;height:7px;border-radius:4px;background:#4ADE80;box-shadow:0 0 0 4px #4ADE8040"></i>
        <span style="color:rgba(255,255,255,.75)">LIVE ON POLYMARKET</span></div>
      <div style="margin:12px -20px 0;overflow:hidden;display:flex;flex-direction:column;gap:8px;
        -webkit-mask-image:linear-gradient(90deg,transparent,#000 8%,#000 92%,transparent)">
        ${row(live.filter((_, i) => i % 2 === 0), -40)}${row(live.filter((_, i) => i % 2), -130)}</div>
      <div style="flex:1;min-height:24px"></div>
      <div>${ob.heading(null, 'Trade what you think will happen.',
        'Elections, sport, crypto, the news. Every price is set by people putting money behind what they believe.')}</div>
      <div style="height:16px"></div>`,
      ob.bottom('Get started', 'About a minute. No account needed to look around.'));
  },

  interests() {
    const cats = [['politics', 'Politics', 'politics', 'M3 21h18M5 10h14M12 3l8 5H4zM6 10v8M10 10v8M14 10v8M18 10v8'],
      ['sports', 'Sports', 'sport', 'M3 5h18v14H3zM12 5v14M3 12h18'], ['crypto', 'Crypto', 'crypto', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM10 8h3.5a2 2 0 0 1 0 4H10zm0 4h4a2 2 0 0 1 0 4h-4zM11 6v2M11 16v2'],
      ['economy', 'Economy', 'economy', 'M3 19l6-6 4 4 8-9M15 8h6v6'], ['tech', 'Tech', 'tech', 'M7 7h10v10H7zM10 3v4M14 3v4M10 17v4M14 17v4M3 10h4M3 14h4M17 10h4M17 14h4'],
      ['culture', 'Culture', 'culture', 'M4 5h10v7a5 5 0 0 1-10 0zM10 9h10v7a5 5 0 0 1-10 0z'], ['science', 'Science', 'tech', 'M12 12m-2 0a2 2 0 1 0 4 0a2 2 0 1 0-4 0M3 12c0-2 4-4 9-4s9 2 9 4-4 4-9 4-9-2-9-4z'],
      ['world', 'World', 'world', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18']];
    const on = new Set(['politics', 'crypto', 'economy']);
    const tile = ([id, title, c, d]) => {
      const sel = on.has(id);
      return `<div class="glass ${sel ? 'tinted' : 'dark'}" style="--tint:${FILL[c]};height:64px;border-radius:20px;display:flex;align-items:center;gap:12px;padding:0 16px;color:#fff">
        <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="${d}"/></svg>
        <span style="flex:1;font-weight:600;font-size:16px">${title}</span>
        ${sel ? `<span style="width:20px;height:20px;border-radius:10px;background:#fff;color:${FILL[c]};display:grid;place-items:center">${icon('check', 14)}</span>`
              : `<span style="width:18px;height:18px;border-radius:9px;box-shadow:inset 0 0 0 2px rgba(255,255,255,.35)"></span>`}</div>`;
    };
    return ob.page(1, `${ob.heading('Step 1 of 4', 'What are you into?', 'Pick as many as you like. Home will lead with them.')}
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:24px">${cats.map(tile).join('')}</div>`,
      ob.bottom('Continue', '3 picked. Home will lead with these.'));
  },

  priceDial(p) {
    const ticks = [1, 2, 3, 4, 5, 6, 7, 8, 9].map(m => `<i style="position:absolute;left:calc(${m * 10}% - 1px);top:33px;width:2px;height:${m === 5 ? 10 : 6}px;border-radius:1px;background:rgba(255,255,255,${m === 5 ? .55 : .28})"></i>`).join('');
    return `<div style="position:relative;height:48px">
      <div style="position:absolute;left:0;right:0;top:18px;height:12px;display:flex;gap:3px">
        <div style="flex:${p};border-radius:6px;background:${T.dark.yes}"></div><div style="flex:${1 - p};border-radius:6px;background:${T.dark.no}"></div></div>
      ${ticks}
      <div style="position:absolute;top:10px;left:calc(${p * 100}% - 14px);width:28px;height:28px;border-radius:14px;background:#fff;box-shadow:0 2px 8px rgba(0,0,0,.35)"></div></div>
      <div class="num" style="display:flex;justify-content:space-between;font-size:14px;font-weight:500;margin-top:6px">
        <span style="color:${T.dark.yesInk}">Yes ${cents(p)}</span><span style="color:${T.dark.noInk}">No ${cents(1 - p)}</span></div>`;
  },

  price() {
    const p = 0.35;
    const fig = (l, v, c = '#fff') => `<div style="flex:1"><div class="over" style="color:rgba(255,255,255,.6);font-size:10px">${l.toUpperCase()}</div>
      <div class="num" style="font-weight:600;font-size:17px;margin-top:3px;color:${c}">${v}</div></div>`;
    return ob.page(2, `${ob.heading('Step 2 of 4', 'Price is probability.', `A Yes share at 35¢ means traders put the chance at about 35%. Drag the bar to try another price.`)}
      <div style="height:24px"></div>
      ${ob.lesson(`<div style="display:flex;justify-content:space-between;align-items:baseline"><b style="font-size:16px;font-weight:600">Will it rain tomorrow?</b>
          <span class="over" style="color:rgba(255,255,255,.55)">EXAMPLE</span></div>
        <div style="display:flex;align-items:baseline;gap:8px;margin:10px 0 6px"><span class="display num" style="font-size:64px;letter-spacing:-1.6px;line-height:1">35%</span>
          <span style="font-size:14px;font-weight:500;color:rgba(255,255,255,.7)">chance of rain</span></div>
        ${ob.priceDial(p)}
        <div style="height:1px;background:rgba(255,255,255,.12);margin:16px 0"></div>
        <div style="display:flex;gap:12px">${fig('A Yes share', '35¢')}${fig('Pays if it rains', '$1.00')}${fig('Profit a share', '65¢', T.dark.yesInk)}</div>`)}
      <div style="display:flex;gap:8px;margin-top:20px;font-size:13px;line-height:1.4;color:rgba(255,255,255,.65)"><span>ⓘ</span>
        <span>Yes and No add up to about $1, since one of them pays out. Fees aren't shown here.</span></div>`,
      ob.bottom('Next', ''));
  },

  firstCall() {
    const p = 0.35, stake = 10, shares = stake / p;
    const line = (l, v, d, c) => `<div style="display:flex;align-items:baseline;gap:8px;font-size:14px;margin-top:8px">
      <span style="opacity:.8">${l}</span><span style="flex:1"></span><span class="num" style="font-weight:500">${v}</span>
      ${d ? `<span class="num" style="font-weight:500;color:${c};background:rgba(0,0,0,.22);padding:2px 7px;border-radius:99px">${d}</span>` : ''}</div>`;
    const confetti = Array.from({ length: 22 }, (_, i) => {
      const x = 8 + (i * 37) % 84, y = 6 + (i * 53) % 40, r = (i * 47) % 180, cs = [T.dark.yes, '#fff', '#C9BEFF', T.dark.accent];
      return `<i style="position:absolute;left:${x}%;top:${y}px;width:${i % 3 ? 4 : 6}px;height:${i % 3 ? 10 : 6}px;border-radius:1.5px;background:${cs[i % 4]};transform:rotate(${r}deg);opacity:${0.5 + (i % 5) / 10}"></i>`;
    }).join('');
    return ob.page(3, `${ob.heading('Step 3 of 4', 'Make your first call.', 'Same question, at 35¢. Back the side you believe.')}
      <div style="height:20px"></div>
      ${ob.lesson(`<b style="font-size:17px;font-weight:600">Will it rain tomorrow?</b>
        <div style="margin:14px 0">${tug(p, T.dark, 8)}</div>
        <div style="display:flex;gap:8px">
          <div class="glass tinted btn" style="--tint:${T.dark.yes};flex:1;height:52px;color:#fff">${icon('check', 16)} Yes <span class="num" style="opacity:.85">35¢</span></div>
          <div class="glass dark btn" style="flex:1;height:52px;color:#fff;background:rgba(255,255,255,.08)">No <span class="num" style="opacity:.85">65¢</span></div></div>`)}
      <div style="position:relative;margin-top:20px">
        <div style="position:absolute;left:0;right:0;top:-40px;height:60px;pointer-events:none">${confetti}</div>
        ${ob.lesson(`<div style="display:flex;align-items:center;gap:8px"><span style="width:22px;height:22px;border-radius:11px;background:#fff;color:${T.dark.yes};display:grid;place-items:center">${icon('check', 14)}</span>
            <span class="display" style="font-size:22px;letter-spacing:-.6px">You'd back Yes.</span></div>
          <div style="display:flex;gap:8px;margin:14px 0 6px">${[5, 10, 25, 50].map(a => `<div class="num" style="flex:1;height:36px;border-radius:18px;display:grid;place-items:center;font-size:14px;font-weight:500;
            ${a === stake ? 'background:#fff;color:#120A2E' : 'background:rgba(255,255,255,.14)'}">$${a}</div>`).join('')}</div>
          ${line('$10.00 buys', `${shares.toFixed(1)} shares at 35¢`)}
          ${line('If it rains', `you'd get $${shares.toFixed(2)}`, `+$${(shares - stake).toFixed(2)}`, T.dark.yesInk)}
          ${line('If it stays dry', "you'd get nothing", '−$10.00', T.dark.noInk)}
          <div style="font-size:12px;font-weight:500;opacity:.7;margin-top:12px">Before fees. Real prices move as people trade.</div>`,
          `background:color-mix(in srgb, ${T.dark.yes} 38%, rgba(40,40,48,.5))`)}</div>`,
      ob.bottom('Continue', 'Practice only. Nothing is bought.'));
  },

  honest() {
    const pts = [['You can lose what you put in.', "A share pays $1 if it's right and nothing if it's wrong.", 'M12 4v12M6 11l6 6 6-6M5 20h14'],
      ['Prices are opinions.', "They're what traders are paying, not a forecast or a promise.", 'M9 8a3 3 0 1 0 0-.1M3 20c0-3 3-5 6-5s6 2 6 5M16 5a3 3 0 0 1 0 6M18 15c2 .6 3 2.4 3 5'],
      ['Not everyone can trade.', "Polymarket decides who's eligible, based on where you live.", 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18'],
      ['Pulse is independent.', "It isn't Polymarket, and nothing in it is financial advice.", 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 11v6M12 7.5v.5']];
    return ob.page(4, `${ob.heading('Step 4 of 4', 'Before you trade.', 'This is real money. Four things worth knowing.')}
      <div style="height:24px"></div>
      ${ob.lesson(pts.map(([t, d, path], i) => `${i ? '<div style="height:1px;background:rgba(255,255,255,.12);margin-left:40px"></div>' : ''}
        <div style="display:flex;gap:12px;padding:15px 0">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="#C9BEFF" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex:none;margin-top:1px"><path d="${path}"/></svg>
          <div><div style="font-weight:600;font-size:16px">${t}</div><div style="font-size:14px;line-height:1.4;color:rgba(255,255,255,.72);margin-top:3px">${d}</div></div></div>`).join(''),
        'padding:2px 16px')}`,
      ob.bottom('I understand', 'Browsing every market needs no account.'));
  },
};
const onboarding = () => ob.welcome();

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
  // The onboarding storyboard: every step, in order.
  const steps = [ob.welcome(), ob.interests(), ob.price(), ob.firstCall(), ob.honest()];
  await page.setContent('');
  fs.writeFileSync(path.join(htmlPath, 'index.html'), `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
    <div class="caption"><b>Pulse — onboarding</b>Welcome · Interests · Price is probability · First call · Before you trade · live markets on the welcome</div>
    ${steps.join('')}</body></html>`);
  await page.goto('file://' + path.join(htmlPath, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(800);
  await page.screenshot({ path: path.join(out, 'onboarding.png'), fullPage: true });
  console.log(`rendered ${phones.length} screens; featured: ${hero.title}; history points: ${history.length}`);
  await browser.close();
  fs.rmSync(htmlPath, { recursive: true, force: true });
})();
