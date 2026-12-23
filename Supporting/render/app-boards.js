// Every main screen of Pulse in each of the four finishes, drawn from live
// Polymarket data (Supporting/render/fetch: data.json). Discussion only.
// DATA=path/data.json OUT=dir SCALE=2 node app-boards.js → OUT/pulse-app-<finish>.png
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const { themes, forInk } = require('./finish-themes');
const OUT = process.env.OUT || __dirname;
const SCALE = Number(process.env.SCALE || 2);
const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const ONLY = process.env.ONLY_FINISH;
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
let n = 0; const uid = () => 'k' + (n++);

// ---------- format
const pct = (p) => p < 0.01 ? '<1%' : p > 0.99 ? '>99%' : Math.round(p * 100) + '%';
const cents = (p) => { const c = p * 100; return (c < 10 && c % 1 ? c.toFixed(1) : Math.round(c)) + '¢'; };
const usd = (v, dp = 2) => '$' + v.toLocaleString('en-US', { minimumFractionDigits: dp, maximumFractionDigits: dp });
const vol = (v) => v >= 1e6 ? '$' + (v / 1e6).toFixed(1) + 'M' : v >= 1e3 ? '$' + Math.round(v / 1e3) + 'K' : '$' + Math.round(v);
const chg = (d) => { const pts = Math.round(d * 100); return pts === 0 ? '0' : (pts > 0 ? '+' : '−') + Math.abs(pts); };
const short = (s, k) => s.length > k ? s.slice(0, k - 1).trimEnd() + '…' : s;
const team = (s) => s.replace(/^(AS|GS|FC|AC)\s+/, '').split(' ')[0];

// ---------- primitives
function smooth(p) { let d = `M${p[0][0].toFixed(1)},${p[0][1].toFixed(1)}`; for (let i = 0; i < p.length - 1; i++) { const a = p[i - 1] || p[i], b = p[i], c = p[i + 1], e = p[i + 2] || c;
  d += ` C${(b[0] + (c[0] - a[0]) / 6).toFixed(1)},${(b[1] + (c[1] - a[1]) / 6).toFixed(1)} ${(c[0] - (e[0] - b[0]) / 6).toFixed(1)},${(c[1] - (e[1] - b[1]) / 6).toFixed(1)} ${c[0].toFixed(1)},${c[1].toFixed(1)}`; } return d; }
function thin(v, k) { if (v.length <= k) return v; const o = []; for (let i = 0; i < k; i++) o.push(v[Math.round(i * (v.length - 1) / (k - 1))]); return o; }
function img(src, size, r, fallback = '#555') { return src ? `<img src="${src}" style="width:${size}px;height:${size}px;border-radius:${r}px;object-fit:cover;flex:none;display:block">`
  : `<div style="width:${size}px;height:${size}px;border-radius:${r}px;background:${fallback};flex:none"></div>`; }
function mark(size, p, l, r) { const k = uid(), cut = size * p, g = size * .021;
  return `<svg width="${size}" height="${size}" style="flex:none;display:block"><defs><clipPath id="${k}"><circle cx="${size / 2}" cy="${size / 2}" r="${size / 2}"/></clipPath></defs><g clip-path="url(#${k})"><rect width="${cut - g}" height="${size}" fill="${l}"/><rect x="${cut + g}" width="${size}" height="${size}" fill="${r}"/></g></svg>`; }
// A line chart over real points; extra lines are drawn grey, the first in the accent.
function lines(w, h, sets, t, { fill = true, labels = false } = {}) {
  const all = sets.flat(); let lo = Math.min(...all), hi = Math.max(...all); const pad = Math.max((hi - lo) * .15, .02); lo = Math.max(0, lo - pad); hi = Math.min(1, hi + pad);
  const id = uid(); const grid = [.25, .5, .75].map((g) => `<line x1="0" x2="${w}" y1="${h * g}" y2="${h * g}" stroke="${t.grid}" stroke-dasharray="${t.gridDash}"/>`).join('');
  const out = sets.map((v, si) => { const vv = thin(v, 48); const pts = vv.map((y, i) => [i * w / (vv.length - 1), h - (y - lo) / (hi - lo) * h]);
    const col = si === 0 ? t.chart : t.ink3; const last = pts[pts.length - 1];
    return `${si === 0 && fill ? `<path d="${smooth(pts)} L${w},${h} L0,${h}Z" fill="url(#${id})"/>` : ''}<path d="${smooth(pts)}" fill="none" stroke="${col}" stroke-width="${si === 0 ? 2.4 : 1.6}" stroke-opacity="${si === 0 ? 1 : .7}" stroke-linecap="round"/>
      ${si === 0 ? `<circle cx="${last[0]}" cy="${last[1]}" r="11" fill="${col}" fill-opacity=".18"/><circle cx="${last[0]}" cy="${last[1]}" r="5" fill="${col}" stroke="${t.dotRing}" stroke-width="2"/>` : `<circle cx="${last[0]}" cy="${last[1]}" r="3.5" fill="${col}"/>`}`; }).join('');
  const axis = labels ? [hi, (hi + lo) / 2, lo].map((v, i) => `<text x="${w + 6}" y="${[10, h / 2 + 4, h - 2][i]}" fill="${t.ink3}" font-size="10.5" font-family="AT">${Math.round(v * 100)}%</text>`).join('') : '';
  return `<svg width="${w + (labels ? 34 : 0)}" height="${h + 6}" style="overflow:visible;display:block"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${t.chart}" stop-opacity="${t.chartFill}"/><stop offset="1" stop-color="${t.chart}" stop-opacity="0"/></linearGradient></defs>${grid}${out}${axis}</svg>`;
}
const sb = (t) => `<div class="sb" style="color:${t.ink}"><span>9:41</span><span class="isl"></span><span class="sig">${[0, 1, 2].map((i) => `<i style="height:${5 + i * 2.5}px;background:${t.ink}"></i>`).join('')}<b style="border-color:${t.ink}"><em style="background:${t.ink}"></em></b></span></div>`;
const ico = {
  home: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linejoin="round"><path d="M4 10.5 12 4l8 6.5V20h-5v-6H9v6H4z"/></svg>`,
  live: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round"><path d="M3 12h4l2.5-6 5 12 2.5-6h4"/></svg>`,
  port: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8"><circle cx="12" cy="12" r="8"/><path d="M12 4v8h8"/></svg>`,
  act: (c) => `<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round"><path d="M5 7h14M5 12h14M5 17h9"/></svg>`,
  search: (c) => `<svg width="21" height="21" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/></svg>`,
  chev: (c) => `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2.4" stroke-linecap="round"><path d="m9 6 6 6-6 6"/></svg>`,
};
function nav(t, on = 'home') { return `<div class="nav"><div class="navbar" style="${t.navStyle}">${[['home', 'Home'], ['live', 'Live'], ['port', 'Portfolio'], ['act', 'Activity']].map(([k, l]) => { const a = k === on; const c = a ? t.navOnInk : (t.navInk3 || t.ink3);
  return `<div class="ni" style="${a ? t.navOn : ''}">${ico[k](c)}<span style="color:${c}">${l}</span></div>`; }).join('')}</div><div class="navsearch" style="${t.navStyle}"><div class="nsi" style="${on === 'search' ? t.navOn : ''}">${ico.search(on === 'search' ? t.navOnInk : (t.navInk || t.ink))}</div></div></div>`; }
const grain = (t) => t.grain ? `<div class="grain" style="opacity:${t.grain}"></div>` : '';
const num = (t) => t.numStyle || '';
const phone = (t, body, extra = '') => `<div class="ph" style="${t.bg}">${t.glow || ''}${grain(t)}<div class="rel">${sb(t)}${body}</div>${extra}</div>`;
const cardText = (t) => t.cardInk ? forInk(t) : t;
const sheetText = (t) => t.sheetInk ? forInk(t) : t;
// The neutral primary button: ink on the surface it sits on, with the surface colour as its text.
const isLight = (hex) => { const h = hex.replace('#', ''); if (h.length < 6) return false; const [r, g, b] = [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16)); return (0.299 * r + 0.587 * g + 0.114 * b) > 150; };
const primary = (t, s) => t.primaryBtn || (isLight(s.ink) ? `background:${s.ink};color:#0B0B0D` : `background:${s.ink};color:#FFFFFF`);
const pg = (t, k) => t['page' + k[0].toUpperCase() + k.slice(1)] || t[k];
const upd = (t, d) => d > 0.004 ? t.up : d < -0.004 ? t.down : t.ink3;

// ---------- screens
function signIn(t) {
  const c = cardText(t);
  return phone(t, `<div class="c" style="margin-top:110px"><div style="width:96px;margin:0 auto">${mark(96, .62, t.markL, t.markR)}</div>
    <div class="title c" style="color:${t.ink};margin-top:28px;font-size:34px">Trade what<br>happens next.</div>
    <div class="lab" style="color:${t.ink2};font-size:15px;margin-top:12px">Real markets on Polymarket. No seed phrase.</div></div>
    <div class="pad" style="position:absolute;left:0;right:0;top:470px"><div class="card" style="${t.card}">
      <div class="lab" style="color:${c.ink3}">Live now</div>
      ${D.home.slice(0, 3).map((m, i) => `<div class="row" style="gap:10px;padding:9px 0;${i ? `border-top:1px solid ${c.rule}` : ''}">${img(m.image, 30, 9)}<div class="q3" style="color:${c.ink};flex:1">${short(m.title, 30)}</div><div class="pct2" style="color:${c.ink}">${pct(m.p)}</div></div>`).join('')}</div></div>
    <div class="pad" style="position:absolute;left:0;right:0;bottom:44px">
      <div class="btn" style="${t.buyBtn.includes('#22C55E') || t.buyBtn.includes('#4ADE80') ? `background:${t.ink};color:${t.key === 'D' ? '#fff' : '#0B0B0D'}` : t.buyBtn}"> Continue with Apple</div>
      <div class="row" style="gap:8px;margin-top:8px"><div class="btn2" style="${pg(t, 'chipOff')}">Google</div><div class="btn2" style="${pg(t, 'chipOff')}">Email</div></div>
      <div class="lab c" style="color:${t.ink3};margin-top:12px">Already on Polymarket? <span style="color:${t.accentText}">Link your account</span></div></div>`);
}

// A live score, read the way people say it.
function liveScore(x) {
  const parts = String(x.score || '').split('|');
  if (parts.length >= 3) return { a: parts[1].split('-')[0], b: parts[1].split('-')[1], note: 'Maps · ' + parts[2] };
  const [a, b] = String(x.score || '0-0').split('-'); return { a, b, note: x.elapsed ? x.elapsed + '′' : 'Live' };
}
function liveCard(t, x) {
  const c = cardText(t); const s = liveScore(x);
  const names = x.title.split(':').pop().split(' (')[0].split(/ vs\.? /).map((v) => short(v.trim().replace(/^(AS|GS|FC|AC)\s+/, ''), 16));
  let ps = x.p; if (D.game && x.title === D.game.title) ps = [D.game.lines[0].p, D.game.lines[2].p];
  return `<div class="lcard" style="${t.card}"><div class="row sp"><span class="lab" style="color:${c.ink3}">${x.sport}</span><span class="lab" style="color:${c.down}">● ${s.note}</span></div>
    ${names.slice(0, 2).map((nm, i) => `<div class="row sp" style="margin-top:${i ? 6 : 10}px"><span style="color:${c.ink};font:500 15px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:120px">${nm}</span><span class="row" style="gap:10px"><b style="color:${c.ink};font:600 18px AD">${i ? s.b : s.a}</b><span class="oddp" style="${i === (ps[0] >= ps[1] ? 0 : 1) ? t.yes : t.chipOff}">${pct(ps[i] ?? 0)}</span></span></div>`).join('')}</div>`;
}
function home(t) {
  const c = cardText(t); const f = D.multi; const top = f.outcomes[0];
  return phone(t, `
  <div class="pad row sp" style="margin-top:10px"><div class="row" style="gap:8px">${mark(28, .62, t.markL, t.markR)}<b style="color:${t.ink};font:600 22px AD;letter-spacing:-.02em">Pulse</b></div><div class="row" style="gap:8px"><div class="chip" style="${t.chip}">${usd(PORT.total)}</div><div class="avatar" style="background:${t.avatar}"></div></div></div>
  <div class="pad row sp" style="margin-top:18px"><div class="row" style="gap:8px"><i class="ldot"></i><div class="h3" style="color:${t.ink}">Live now</div></div><div class="lab" style="color:${t.accentText}">${D.live.length} games</div></div>
  <div class="hscroll">${D.live.slice(0, 3).map((x) => liveCard(t, x)).join('')}</div>
  <div class="pad row sp" style="margin-top:18px"><div class="h3" style="color:${t.ink}">Trending</div><div class="lab" style="color:${t.accentText}">See all</div></div>
  <div class="pad" style="margin-top:10px"><div class="card" style="${t.card}">
    <div class="row" style="gap:12px">${img(f.image, 42, 12)}<div style="flex:1;min-width:0"><div class="kick" style="color:${c.accentText}">#1 today · ${vol(D.home[0].vol24)} traded</div><div class="q" style="color:${c.ink}">${f.title}</div></div></div>
    <div class="row" style="align-items:flex-end;justify-content:space-between;margin-top:10px"><div><div class="big" style="color:${c.ink};${num(c)}">${pct(top.p)}</div><div class="lab" style="color:${c.ink2}">${top.label}</div></div>${lines(170, 50, [top.hist], c)}</div>
    <div class="row" style="gap:8px;margin-top:12px"><div class="yn" style="${t.yes}">Yes ${cents(top.p)}</div><div class="yn" style="${t.no}">No ${cents(1 - top.p)}</div></div></div></div>
  <div class="pad">${D.home.slice(1, 4).map((m, i) => `<div class="li" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span class="rank" style="color:${t.ink3}">${i + 2}</span>${img(m.image, 38, 11)}<div style="flex:1;min-width:0"><div class="q2" style="color:${t.ink}">${m.title}</div><div class="lab" style="color:${t.ink3}">${m.n > 1 ? short(m.lead, 22) + ' · ' : ''}${vol(m.vol24)} today</div></div><div style="text-align:right;min-width:48px"><div class="pct" style="color:${t.ink}">${pct(m.p)}</div><div class="lab" style="color:${upd(t, m.d)}">${chg(m.d)}</div></div></div>`).join('')}</div>`, nav(t, 'home'));
}

function search(t) {
  const cats = ['Trending', 'Politics', 'Sports', 'Crypto', 'Economy', 'Tech', 'Culture'];
  return phone(t, `
  <div class="pad" style="margin-top:10px"><div class="t28" style="color:${t.ink}">Search</div>
    <div class="field" style="${pg(t, 'inset')};margin-top:12px">${ico.search(t.ink3)}<span style="color:${t.ink3}">Markets, people, teams</span></div></div>
  <div class="tabs">${cats.map((k, i) => `<div class="tab" style="${i === 0 ? pg(t, 'chipOn') : `color:${t.ink2}`}">${k}</div>`).join('')}</div>
  <div class="pad">${D.home.map((m, i) => `<div class="li" style="${i ? `border-top:1px solid ${t.rule}` : ''}">${img(m.image, 40, 12)}<div style="flex:1;min-width:0"><div class="q2" style="color:${t.ink}">${m.title}</div><div class="lab" style="color:${t.ink3}">${m.n > 1 ? short(m.lead, 24) : (m.tags[0] && !/Ends/.test(m.tags[0]) ? m.tags[0] : m.tags[1] || '')} · ${vol(m.volume)} vol</div></div><div class="pchip" style="${t.inset};color:${t.ink}">${pct(m.p)}</div></div>`).join('')}</div>`, nav(t, 'search'));
}

function marketPage(t) {
  const b = D.binary; const c = cardText(t); const days = Math.max(1, Math.round((new Date(b.end) - new Date('2026-12-23')) / 864e5));
  return phone(t, `
  <div class="pad row sp" style="margin-top:8px"><div class="cb" style="${t.glass}">‹</div><div class="row" style="gap:8px"><div class="cb" style="${t.glass}">☆</div><div class="cb" style="${t.glass}">⋯</div></div></div>
  <div class="pad row" style="gap:12px;margin-top:14px">${img(b.image, 46, 14)}<div><div class="lab" style="color:${t.ink2}">Geopolitics · Ends in ${days} days</div><div class="lab" style="color:${t.ink3}">${vol(b.volume)} traded</div></div></div>
  <div class="pad"><div class="title" style="color:${t.ink}">${b.title.replace('effective ', '')}</div></div>
  <div class="pad row" style="align-items:flex-end;gap:12px;margin-top:10px"><div class="hero" style="color:${t.heroInk};${num(t)}">${Math.round(b.p * 100)}<span style="color:${t.ink3}">%</span></div><div style="padding-bottom:12px"><div class="lab" style="color:${t.ink2}">chance of Yes</div><div class="pos" style="color:${upd(t, b.hist[b.hist.length - 1] - b.hist[0])}">${(b.hist[b.hist.length - 1] - b.hist[0]) >= 0 ? '▲' : '▼'} ${Math.abs(Math.round((b.hist[b.hist.length - 1] - b.hist[0]) * 100))} this week</div></div></div>
  <div class="pad" style="margin-top:10px">${lines(320, 150, [b.hist], t, { labels: true })}</div>
  <div class="pad row" style="gap:6px;margin-top:12px">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div class="rp" style="${r === '1W' ? t.rangeOn : `color:${t.ink3}`}">${r}</div>`).join('')}</div>
  <div class="pad" style="margin-top:14px"><div class="card" style="${t.card};padding:4px 16px">${[['Buy Yes at', cents(+b.ask)], ['Buy No at', cents(1 - +b.bid)], ['Volume', vol(b.volume)]].map(([a, v], i) => `<div class="row sp" style="padding:11px 0;${i ? `border-top:1px solid ${c.rule}` : ''}"><span style="color:${c.ink2};font-size:14px">${a}</span><span style="color:${c.ink};font-size:14px">${v}</span></div>`).join('')}</div></div>`,
  `<div class="dock" style="${t.dock}"><div class="db" style="${t.yesBig}"><span>Buy Yes</span><b>${cents(+b.ask)}</b></div><div class="db" style="${t.noBig}"><span>Buy No</span><b>${cents(1 - +b.bid)}</b></div></div>`);
}

function multiPage(t) {
  const m = D.multi; const sets = m.outcomes.slice(0, 3).map((o) => o.hist).filter((h) => h.length);
  return phone(t, `
  <div class="pad row sp" style="margin-top:8px"><div class="cb" style="${t.glass}">‹</div><div class="row" style="gap:8px"><div class="cb" style="${t.glass}">☆</div><div class="cb" style="${t.glass}">⋯</div></div></div>
  <div class="pad row" style="gap:12px;margin-top:14px">${img(m.image, 46, 14)}<div><div class="lab" style="color:${t.ink2}">Economy · ${m.outcomes.length} outcomes</div><div class="lab" style="color:${t.ink3}">${vol(m.volume)} traded</div></div></div>
  <div class="pad"><div class="title" style="color:${t.ink}">${m.title}</div></div>
  <div class="pad row" style="gap:14px;margin-top:10px">${m.outcomes.slice(0, 2).map((o, i) => `<div class="row" style="gap:6px"><i class="dot" style="background:${i ? t.ink3 : t.chart}"></i><span style="color:${t.ink2};font-size:13px">${o.label}</span><b style="color:${t.ink};font:600 14px AD">${pct(o.p)}</b></div>`).join('')}</div>
  <div class="pad" style="margin-top:12px">${lines(320, 130, sets, t, { labels: true })}</div>
  <div class="pad" style="margin-top:14px">${m.outcomes.map((o, i) => `<div class="orow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1;min-width:0"><div style="color:${t.ink};font:500 15px AT">${o.label}</div><div class="bar" style="background:${t.rule}"><i style="width:${Math.max(2, o.p * 100)}%;background:${i === 0 ? t.chart : t.ink3}"></i></div></div><div class="pct" style="color:${t.ink};width:48px;text-align:right">${pct(o.p)}</div><div class="mini" style="${pg(t, 'yes')}">Yes ${cents(o.p)}</div></div>`).join('')}</div>`);
}

function gamePage(t) {
  const g = D.game; const [home, away] = g.title.split(' vs. '); const [hs, as] = (g.score || '0-0').split('-'); const c = cardText(t);
  const ml = g.lines; const hp = ml[0]?.p ?? .5, dp = ml[1]?.p ?? 0, ap = ml[2]?.p ?? .5;
  return phone(t, `
  <div class="pad row sp" style="margin-top:8px"><div class="cb" style="${t.glass}">‹</div><div class="livep" style="${t.livePill || ''}"><i></i>Live · ${g.elapsed}′</div><div class="cb" style="${t.glass}">☆</div></div>
  <div class="pad" style="margin-top:12px"><div class="card" style="${t.card}">
    <div class="lab c" style="color:${c.ink3}">Greek Super League 2 · Football</div>
    <div class="row sp" style="margin-top:12px"><div class="team"><div class="crest" style="background:#E2B600">${team(home)[0]}</div><div style="color:${c.ink}">${team(home)}</div></div>
      <div class="score" style="color:${c.ink};${num(c)}">${hs}<span style="color:${c.ink3}"> – </span>${as}</div>
      <div class="team"><div class="crest" style="background:#2563EB">${team(away)[0]}</div><div style="color:${c.ink}">${team(away)}</div></div></div>
    <div class="lab c" style="color:${t.down === c.down ? c.down : c.down};margin-top:8px">● Second half · ${g.elapsed}′</div>
    <div class="split" style="margin-top:14px"><i style="flex:${hp};background:${c.chart}"></i><i style="flex:${Math.max(dp, .02)};background:${c.ink3}"></i><i style="flex:${Math.max(ap, .02)};background:${c.ink2};opacity:.5"></i></div>
    <div class="row sp lab" style="margin-top:6px;color:${c.ink2}"><span>${team(home)} ${pct(hp)}</span><span>Draw ${pct(dp)}</span><span>${team(away)} ${pct(ap)}</span></div></div></div>
  <div class="pad row" style="gap:8px;margin-top:12px">${[[team(home), hp], ['Draw', dp], [team(away), ap]].map(([l, p], i) => `<div class="tri" style="${i === 0 ? pg(t, 'yes') : pg(t, 'chipOff')}"><span>${l}</span><b>${cents(p)}</b></div>`).join('')}</div>
  <div class="pad row sp" style="margin-top:20px"><div class="h3" style="color:${t.ink}">Tonight · NBA</div><div class="lab" style="color:${t.accentText}">All games</div></div>
  <div class="pad">${D.nba.slice(0, 4).map((x, i) => { const [a, b] = x.title.split(' vs. '); return `<div class="li" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1"><div class="row sp" style="color:${t.ink};font:500 15px AT"><span>${a}</span><span class="pct2">${pct(x.p[0])}</span></div><div class="row sp" style="color:${t.ink2};font:500 15px AT;margin-top:4px"><span>${b}</span><span class="pct2">${pct(x.p[1])}</span></div></div><div class="lab" style="color:${t.ink3};width:62px;text-align:right">${new Date(x.start).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: 'America/New_York' })}</div></div>`; }).join('')}</div>`, nav(t, 'live'));
}

function sheet(t, body) { const s = sheetText(t);
  return `<div class="ph" style="${t.bg}">${t.glow || ''}${grain(t)}<div class="scrim"></div><div class="sheet" style="${t.sheet}"><div class="grab" style="background:${s.ink3}"></div>${body(s)}</div></div>`; }
function keypad(s) { return `<div class="keys">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'].map((k) => `<div class="key" style="color:${s.ink}">${k}</div>`).join('')}</div>`; }

function buySheet(t) {
  const b = D.binary; const price = +b.ask; const spend = 25; const shares = spend / price; const win = shares;
  return sheet(t, (s) => `
    <div class="pad row sp" style="margin-top:6px"><div class="cb sm" style="${t.glass}">✕</div><div class="h3" style="color:${s.ink}">Buy Yes</div><div style="width:36px"></div></div>
    <div class="pad row" style="gap:10px;margin-top:12px">${img(b.image, 34, 10)}<div class="q2" style="color:${s.ink};flex:1">${b.title.replace('effective ', '')}</div></div>
    <div class="pad"><div class="row sp" style="margin-top:12px;padding:10px 14px;border-radius:16px;${t.inset}"><span style="color:${s.ink2};font-size:14px">Buy at <b style="color:${s.ink};font-weight:500">${cents(price)}</b></span><span style="color:${s.up};font-size:14px">${pct(price)} chance</span></div></div>
    <div class="c" style="margin-top:16px"><div class="lab" style="color:${s.ink3}">You spend</div><div class="amt" style="color:${s.ink};${num(s)}">$${spend}</div>
      <div class="win"><span style="color:${s.ink2}">To win</span> <b style="color:${s.ink}">${usd(win)}</b> <b style="color:${s.up}">+${usd(win - spend)}</b></div></div>
    <div class="pad row" style="gap:8px;margin-top:14px">${['$5', '$10', '$25', 'Max'].map((x) => `<div class="pc" style="${x === '$25' ? t.chipOn : t.chipOff}">${x}</div>`).join('')}</div>
    <div class="pad row sp" style="margin-top:10px"><span class="lab" style="color:${s.ink3}">${usd(PORT.cash)} available</span><span class="lab" style="color:${s.ink3}">${shares.toFixed(1)} shares</span></div>
    ${keypad(s)}
    <div class="pad"><div class="buy" style="${t.buyBtn}">Buy Yes · $${spend}</div><div class="risk" style="color:${s.ink3}">Prediction markets carry risk. You could lose what you spend.</div></div>`);
}

function sellSheet(t) {
  const pos = PORT.positions[1]; const get = pos.shares * pos.now;
  return sheet(t, (s) => `
    <div class="pad row sp" style="margin-top:6px"><div class="cb sm" style="${t.glass}">✕</div><div class="h3" style="color:${s.ink}">Sell ${pos.side}</div><div style="width:36px"></div></div>
    <div class="pad row" style="gap:10px;margin-top:12px">${img(pos.image, 34, 10)}<div style="flex:1;min-width:0"><div class="q2" style="color:${s.ink}">${pos.title}</div><div class="lab" style="color:${s.ink3}">${pos.side}</div></div></div>
    <div class="pad"><div class="row sp" style="margin-top:12px;padding:10px 14px;border-radius:16px;${t.inset}"><span style="color:${s.ink2};font-size:14px">Sell at <b style="color:${s.ink};font-weight:500">${cents(pos.now)}</b></span><span style="color:${s.ink2};font-size:14px">You paid ${cents(pos.avg)}</span></div></div>
    <div class="c" style="margin-top:16px"><div class="lab" style="color:${s.ink3}">You sell</div><div class="amt" style="color:${s.ink};${num(s)}">${pos.shares}<span style="font-size:24px;color:${s.ink3};letter-spacing:0"> shares</span></div>
      <div class="win"><span style="color:${s.ink2}">You get about</span> <b style="color:${s.ink}">${usd(get)}</b> <b style="color:${get - pos.shares * pos.avg >= 0 ? s.up : s.down}">${get - pos.shares * pos.avg >= 0 ? '+' : '−'}${usd(Math.abs(get - pos.shares * pos.avg))}</b></div></div>
    <div class="pad row" style="gap:8px;margin-top:14px">${['25%', '50%', '75%', 'All'].map((x) => `<div class="pc" style="${x === 'All' ? t.chipOn : t.chipOff}">${x}</div>`).join('')}</div>
    <div class="pad row sp" style="margin-top:10px"><span class="lab" style="color:${s.ink3}">${pos.shares} held</span><span class="lab" style="color:${s.ink3}">Fee $0.04</span></div>
    ${keypad(s)}
    <div class="pad"><div class="buy" style="${primary(t, s)}">Sell ${pos.shares} shares · ${usd(get)}</div><div class="risk" style="color:${s.ink3}">Sells now at the best prices on the book.</div></div>`);
}

function receipt(t) {
  const b = D.binary; const price = +b.ask; const shares = 25 / price;
  const row = (a, v, strong) => `<div class="row sp" style="padding:7px 0"><span style="color:#6B6B74;font-size:13.5px">${a}</span><span style="color:#111113;font-size:${strong ? 16 : 13.5}px;${strong ? 'font-family:AD;font-weight:600' : ''}">${v}</span></div>`;
  return phone(t, `
  <div class="c" style="margin-top:18px"><div class="row" style="justify-content:center;gap:8px;color:${t.ink};font:500 16px AT"><span style="color:${t.up}">✓</span> Order filled</div></div>
  <div style="margin:16px auto 0;width:340px;height:18px;border-radius:9px;${t.key === 'B' ? 'background:#E7E3DA' : t.key === 'D' ? 'background:rgba(18,15,36,.5)' : 'background:rgba(255,255,255,.12)'}"></div>
  <div class="paper"><div class="row sp">${`<div class="row" style="gap:6px">${mark(18, .62, '#111113', '#A797FF')}<b style="font:600 15px AD;color:#111113">Pulse</b></div>`}<span style="color:#8A8A93;font-size:12px">Dec 23 · 9:41 AM</span></div>
    <div class="row" style="gap:10px;margin-top:14px">${img(b.image, 40, 12)}<div><div style="font:500 14.5px/1.25 AT;color:#111113">${short(b.title.replace('effective ', ''), 52)}</div><div style="margin-top:4px"><span class="tag">Buy · <b style="color:#15803D">Yes</b></span></div></div></div>
    <div class="dash"></div>
    <div class="c"><div style="color:#6B6B74;font-size:12.5px">You paid</div><div style="font:600 44px/1.05 AD;letter-spacing:-.04em;color:#111113">$25.00</div><div style="color:#15803D;font-size:13.5px;margin-top:2px">Pays ${usd(shares)} if Yes</div></div>
    <div class="dash"></div>
    ${row('Shares', shares.toFixed(2))}${row('Average price', cents(price))}${row('Fee', '$0.10')}${row('If No', '−$25.00')}
    <div class="dash"></div>${row('Profit if right', '+' + usd(shares - 25), true)}
    <div class="teeth"></div></div>`,
  `<div class="pad" style="position:absolute;left:0;right:0;bottom:30px"><div class="row" style="gap:10px"><div class="cb" style="${t.glass};width:56px;height:56px">↗</div><div class="buy" style="flex:1;margin:0;${primary(t, t)}">Done</div></div></div>`);
}

function portfolio(t) {
  const c = cardText(t);
  return phone(t, `
  <div class="pad row sp" style="margin-top:10px"><div class="t28" style="color:${t.ink}">Portfolio</div><div class="avatar" style="background:${t.avatar}"></div></div>
  <div class="pad" style="margin-top:12px"><div class="card" style="${t.card}">
    <div class="lab" style="color:${c.ink2}">Total value</div><div class="bal" style="color:${c.ink};margin-top:4px;${num(c)}">${usd(PORT.total)}</div>
    <div class="row" style="gap:8px;margin-top:6px"><span class="pos" style="color:${PORT.pnl >= 0 ? c.up : c.down}">${PORT.pnl >= 0 ? '+' : '−'}${usd(Math.abs(PORT.pnl))} all time</span><span class="lab" style="color:${c.ink3}">· ${usd(PORT.cash)} cash</span></div>
    <div class="split" style="margin-top:12px;height:8px"><i style="flex:${PORT.cash};background:${c.ink3}"></i><i style="flex:${PORT.total - PORT.cash};background:${c.chart}"></i></div>
    <div class="row" style="gap:8px;margin-top:14px"><div class="yn" style="${t.chipOn}">Deposit</div><div class="yn" style="${t.chipOff}">Withdraw</div></div></div></div>
  <div class="pad row sp" style="margin-top:18px"><div class="h3" style="color:${t.ink}">Positions</div><div class="lab" style="color:${t.ink3}">${PORT.positions.length} open</div></div>
  <div class="pad">${PORT.positions.map((p, i) => { const val = p.shares * p.now, pl = val - p.shares * p.avg; return `<div class="li" style="${i ? `border-top:1px solid ${t.rule}` : ''}">${img(p.image, 40, 12)}<div style="flex:1;min-width:0"><div class="q2" style="color:${t.ink}">${p.title}</div><div class="lab" style="color:${t.ink3}">${p.side} · ${p.shares} sh · ${cents(p.avg)} → ${cents(p.now)}</div></div><div style="text-align:right;min-width:64px"><div class="pct" style="color:${t.ink}">${usd(val)}</div><div class="lab" style="color:${pl >= 0 ? t.up : t.down}">${pl >= 0 ? '+' : '−'}${usd(Math.abs(pl))}</div></div></div>`; }).join('')}</div>`, nav(t, 'port'));
}

function activity(t) {
  const c = cardText(t);
  const orders = [[D.binary.image, D.binary.title.replace('effective ', ''), 'Buy Yes', .42, 40, 12, +D.binary.ask], [D.nba[1].image, D.nba[1].title, 'Buy ' + D.nba[1].outcomes[1], .55, 30, 0, D.nba[1].p[1]], [D.multi.image, 'Fed: ' + D.multi.outcomes[1].label, 'Sell Yes', .16, 60, 25, D.multi.outcomes[1].p]];
  return phone(t, `
  <div class="pad" style="margin-top:10px"><div class="t28" style="color:${t.ink}">Activity</div></div>
  <div class="pad" style="margin-top:12px"><div class="seg" style="${pg(t, 'inset')}"><div style="${pg(t, 'chipOn')}">Open orders · 3</div><div style="color:${t.ink2}">History</div></div></div>
  <div class="pad" style="margin-top:12px">${orders.map(([im, q, side, price, size, filled, mkt]) => `<div class="card" style="${t.card};margin-bottom:10px;padding:14px 16px">
    <div class="row" style="gap:10px">${img(im, 34, 10)}<div style="flex:1;min-width:0"><div class="q2" style="color:${c.ink}">${q}</div><div class="lab" style="color:${side.startsWith('Sell') ? c.down : c.up}">${side} at ${cents(price)}</div></div>
      <svg width="36" height="36"><circle cx="18" cy="18" r="15" fill="none" stroke="${c.rule}" stroke-width="4"/><circle cx="18" cy="18" r="15" fill="none" stroke="${c.chart}" stroke-width="4" stroke-dasharray="${94.2 * filled / size} 94.2" transform="rotate(-90 18 18)" stroke-linecap="round"/></svg></div>
    <div class="row sp" style="margin-top:10px"><span class="lab" style="color:${c.ink2}">${filled}/${size} filled · market ${cents(mkt)}</span><span class="lab" style="color:${c.accentText}">Cancel</span></div></div>`).join('')}</div>
  <div class="pad lab c" style="color:${t.ink3};margin-top:4px">Swipe left on an order to cancel it.</div>`, nav(t, 'act'));
}

function profile(t) {
  const c = cardText(t);
  const group = (items) => `<div class="card" style="${t.card};padding:2px 16px;margin-top:12px">${items.map(([a, v], i) => `<div class="row sp" style="padding:13px 0;${i ? `border-top:1px solid ${c.rule}` : ''}"><span style="color:${c.ink};font-size:15px">${a}</span><span class="row" style="gap:6px;color:${c.ink3};font-size:14px">${v}${ico.chev(c.ink3)}</span></div>`).join('')}</div>`;
  return phone(t, `
  <div class="pad row sp" style="margin-top:8px"><div class="cb" style="${t.glass}">‹</div><div class="h3" style="color:${t.ink}">Account</div><div style="width:44px"></div></div>
  <div class="c" style="margin-top:14px"><div style="width:76px;height:76px;border-radius:38px;margin:0 auto;background:${t.avatar}"></div><div class="h3" style="color:${t.ink};margin-top:10px">priya.eth</div><div class="lab" style="color:${t.ink3}">0x7a3c…91f2 · Polygon</div></div>
  <div class="pad">${group([['Trading', 'Ready'], ['Wallet & keys', 'Face ID'], ['Linked Polymarket account', 'Connected']])}${group([['Notifications', 'On'], ['Haptics & sounds', 'On'], ['Appearance', 'System']])}${group([['Help & support', ''], ['Terms & risk', '']])}</div>
  <div class="pad c" style="margin-top:14px;color:${t.down};font:500 15px AT">Sign out</div>`);
}

// Positions on today's real prices; share counts and entry prices are made up.
const H = D.home;
const PORT = (() => {
  const positions = [
    { image: D.binary.image, title: D.binary.title.replace('effective ', ''), side: 'Yes', shares: 80, avg: .41, now: D.binary.p },
    { image: D.multi.image, title: 'Fed: ' + D.multi.outcomes[1].label, side: 'Yes', shares: 120, avg: .09, now: D.multi.outcomes[1].p },
    { image: D.nba[1].image, title: D.nba[1].title, side: D.nba[1].outcomes[1], shares: 50, avg: .55, now: D.nba[1].p[1] },
    { image: H[2].image, title: H[2].title, side: H[2].lead, shares: 40, avg: Math.max(.02, +(H[2].p - .03).toFixed(2)), now: H[2].p },
  ];
  const cash = 412.35; const value = positions.reduce((a, p) => a + p.shares * p.now, 0); const cost = positions.reduce((a, p) => a + p.shares * p.avg, 0);
  return { positions, cash, total: cash + value, pnl: value - cost, today: 6.4 };
})();

const SCREENS = [['Sign in', signIn], ['Home', home], ['Search', search], ['Market', marketPage], ['Multi-outcome market', multiPage], ['Live', gamePage],
  ['Buy', buySheet], ['Sell', sellSheet], ['Receipt', receipt], ['Portfolio', portfolio], ['Activity', activity], ['Account', profile]];

const css = `@font-face{font-family:AT;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0}body{background:#0C0C0F;font-family:AT;color:#F4F4F6;padding:64px 60px 50px;width:2640px;-webkit-font-smoothing:antialiased}
.hd{display:flex;align-items:flex-end;justify-content:space-between}.hd .k{color:#A797FF;font:500 16px AT}.hd h1{font:600 64px/1 AD;letter-spacing:-.035em;margin-top:10px}.hd p{color:#9A9AA4;font-size:18px;line-height:1.5;margin-top:12px;max-width:1100px}.hd .ts{color:#7A7A84;font-size:15px;text-align:right;line-height:1.6}
.grid{display:grid;grid-template-columns:repeat(6,390px);justify-content:space-between;row-gap:56px;margin-top:48px}.cap{color:#C9C9D1;font:500 17px AT;margin-top:16px}.cap span{color:#6E6E78;margin-right:8px}
.ph{width:390px;height:844px;border-radius:56px;overflow:hidden;position:relative;box-shadow:0 0 0 1.5px #24242A,0 40px 80px rgba(0,0,0,.5)}.rel{position:relative;height:100%}
.sb{display:flex;justify-content:space-between;align-items:center;padding:16px 32px 0;height:52px;font:600 16px AT}.isl{width:122px;height:35px;background:#000;border-radius:20px}
.sig{display:flex;align-items:flex-end;gap:2px}.sig i{width:3px;border-radius:1px;display:block}.sig b{margin-left:6px;width:24px;height:12px;border:1.4px solid;border-radius:4px;padding:1.5px;display:block;opacity:.9}.sig em{display:block;height:100%;width:80%;border-radius:1.5px}
.pad{padding:0 20px}.row{display:flex;align-items:center}.sp{justify-content:space-between}.c{text-align:center}
.chip{height:36px;border-radius:18px;padding:0 14px;display:flex;align-items:center;font:500 14px AT}.avatar{width:36px;height:36px;border-radius:18px;flex:none}
.lab{font-size:13px}.bal{font:600 44px/1 AD;letter-spacing:-.045em}.pos{font:500 14px AT}.t28{font:600 30px AD;letter-spacing:-.025em}
.card{border-radius:26px;padding:16px 18px}.kick{font:500 12.5px AT}.q{font:500 16.5px/1.25 AT;margin-top:3px}.big{font:600 42px/1 AD;letter-spacing:-.04em}
.yn{flex:1;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.h3{font:600 20px AD;letter-spacing:-.02em}.li{display:flex;align-items:center;gap:12px;padding:12px 0}.q2{font:500 15px/1.25 AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.q3{font:500 14px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pct{font:600 18px AD;letter-spacing:-.01em}.pct2{font:600 15px AD}
.nav{position:absolute;left:14px;right:14px;bottom:26px;display:flex;gap:10px}.navbar{flex:1;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:space-around;padding:0 6px}
.nsi{width:48px;height:48px;border-radius:24px;display:flex;align-items:center;justify-content:center}.ni{display:flex;flex-direction:column;align-items:center;gap:2px;padding:6px 12px;border-radius:24px}.ni span{font:500 10.5px AT}.navsearch{width:64px;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:center}
.cb{width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;font-size:20px;flex:none}.cb.sm{width:36px;height:36px;font-size:15px}
.title{font:600 28px/1.1 AD;letter-spacing:-.025em;margin-top:12px}.hero{font:600 92px/.85 AD;letter-spacing:-.06em}.hero span{font-size:.36em;margin-left:2px}
.rp{flex:1;height:34px;border-radius:17px;display:flex;align-items:center;justify-content:center;font:500 13.5px AT}
.dock{position:absolute;left:12px;right:12px;bottom:26px;border-radius:34px;padding:8px;display:flex;gap:8px}.db{flex:1;height:58px;border-radius:29px;display:flex;align-items:center;justify-content:space-between;padding:0 22px;font:500 16px AT}.db b{font:600 19px AD}
.scrim{position:absolute;inset:0;background:rgba(0,0,0,.35)}.sheet{position:absolute;left:0;right:0;top:56px;bottom:0;border-radius:36px 36px 0 0}.grab{width:38px;height:5px;border-radius:3px;margin:8px auto 0;opacity:.5}
.amt{font:600 72px/1 AD;letter-spacing:-.05em;margin-top:4px}.win{font:500 16px AT;margin-top:8px}.win b{font-weight:500}
.pc{flex:1;height:42px;border-radius:21px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.keys{display:grid;grid-template-columns:repeat(3,1fr);padding:6px 20px 0}.key{height:52px;display:flex;align-items:center;justify-content:center;font:500 24px AT}
.buy{height:58px;border-radius:29px;display:flex;align-items:center;justify-content:center;font:600 18px AD;margin-top:8px}.risk{font-size:11.5px;text-align:center;margin-top:8px}
.btn{height:56px;border-radius:28px;display:flex;align-items:center;justify-content:center;font:600 17px AD}.btn2{flex:1;height:50px;border-radius:25px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.field{height:46px;border-radius:23px;display:flex;align-items:center;gap:10px;padding:0 16px;font-size:15px}
.hscroll{display:flex;gap:10px;padding:10px 20px 0;overflow:hidden}.lcard{flex:none;width:236px;border-radius:22px!important;padding:12px 14px!important}.oddp{min-width:46px;height:26px;border-radius:13px;display:flex;align-items:center;justify-content:center;font:600 13px AD}
.ldot{width:9px;height:9px;border-radius:5px;background:#FF4D55;box-shadow:0 0 0 4px rgba(255,77,85,.22);display:block}.rank{width:14px;font:600 15px AD;flex:none}
.tabs{display:flex;gap:8px;padding:14px 20px 6px;overflow:hidden;white-space:nowrap}.tab{height:34px;border-radius:17px;padding:0 14px;display:flex;align-items:center;font:500 14px AT;flex:none}
.pchip{height:32px;border-radius:16px;padding:0 12px;display:flex;align-items:center;font:600 14px AD;flex:none;white-space:nowrap}
.dot{width:8px;height:8px;border-radius:4px;display:block}.orow{display:flex;align-items:center;gap:12px;padding:11px 0}.bar{height:5px;border-radius:3px;margin-top:7px;overflow:hidden}.bar i{display:block;height:100%;border-radius:3px}
.mini{height:34px;border-radius:17px;padding:0 12px;display:flex;align-items:center;font:500 13.5px AT;flex:none}
.livep{height:34px;border-radius:17px;background:rgba(229,72,77,.16);color:#FF6B6F;display:flex;align-items:center;gap:8px;padding:0 14px;font:500 13.5px AT}.livep i{width:7px;height:7px;border-radius:4px;background:#FF6B6F;box-shadow:0 0 10px #FF6B6F}
.team{width:100px;display:flex;flex-direction:column;align-items:center;gap:8px;font:500 14px AT}.crest{width:46px;height:46px;border-radius:23px;display:flex;align-items:center;justify-content:center;font:600 20px AD;color:#fff}
.score{font:600 52px/1 AD;letter-spacing:-.04em}.split{display:flex;gap:3px;height:10px;border-radius:5px;overflow:hidden}.split i{display:block;height:100%}
.tri{flex:1;height:54px;border-radius:18px;display:flex;flex-direction:column;align-items:center;justify-content:center;font:500 13px AT;gap:2px}.tri b{font:600 17px AD}
.seg{display:flex;padding:4px;border-radius:22px}.seg div{flex:1;height:38px;border-radius:19px;display:flex;align-items:center;justify-content:center;font:500 14px AT}
.grain{position:absolute;inset:0;pointer-events:none;mix-blend-mode:overlay;background-image:url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='160' height='160'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.9' numOctaves='2' stitchTiles='stitch'/></filter><rect width='160' height='160' filter='url(%23n)'/></svg>")}
.paper{margin:-9px auto 0;width:316px;background:#FBFAF7;border-radius:4px 4px 0 0;padding:18px 18px 26px;position:relative;box-shadow:0 18px 40px rgba(0,0,0,.25)}
.dash{border-top:1.5px dashed #D9D6CE;margin:14px 0}.tag{display:inline-block;background:#EEF6F0;border-radius:10px;padding:3px 9px;font-size:12.5px;color:#5C5C64}
.teeth{position:absolute;left:0;right:0;bottom:-10px;height:12px;background:radial-gradient(circle at 6px -2px,transparent 7px,#FBFAF7 7.5px) 0 0/12px 12px repeat-x}`;

(async () => {
  const b = await chromium.launch();
  for (const t of themes) {
    if (ONLY && !ONLY.includes(t.key)) continue;
    const html = `<!doctype html><html><head><style>${css}</style></head><body>
      <div class="hd"><div><div class="k">Pulse · option ${t.key}</div><h1>${t.name}</h1><p>${t.line}</p></div><div class="ts">Live Polymarket data<br>${D.fetchedAt}<br><span style="color:#55555E">Portfolio holdings are sample amounts on real prices.</span></div></div>
      <div class="grid">${SCREENS.map(([name, fn], i) => `<div>${fn(t)}<div class="cap"><span>${String(i + 1).padStart(2, '0')}</span>${name}</div></div>`).join('')}</div></body></html>`;
    const p = await b.newPage({ viewport: { width: 2640, height: 400 }, deviceScaleFactor: SCALE });
    await p.setContent(html, { waitUntil: 'load' }); await p.evaluate(() => document.fonts.ready);
    const file = path.join(OUT, `pulse-app-${t.name.toLowerCase().replace(/\s+/g, '-')}.png`);
    await p.screenshot({ path: file, fullPage: true }); await p.close(); console.log(file);
  }
  await b.close();
})();
