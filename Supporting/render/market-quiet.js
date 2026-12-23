// Market page, quiet: one screen redesigned with restraint, from live Polymarket data.
// Mockup for discussion only. DATA=<data.json> OUT=<dir> SCALE=2 node market-quiet.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || '.';
const SCALE = Number(process.env.SCALE || 2);
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

const dark = {
  name: 'dark', bg: '#0B0B0D', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#6E6E78', rule: 'rgba(255,255,255,.07)',
  lilac: '#A797FF', yes: '#4ADE80', no: '#FF6B6F', ghost: 'rgba(255,255,255,.16)',
  glass: 'background:rgba(255,255,255,.07);box-shadow:inset 0 .5px 0 rgba(255,255,255,.18),inset 0 0 0 .5px rgba(255,255,255,.06)',
  dock: 'background:rgba(24,24,28,.72);box-shadow:inset 0 .5px 0 rgba(255,255,255,.14),inset 0 0 0 .5px rgba(255,255,255,.06),0 20px 40px rgba(0,0,0,.45)',
  yesBtn: 'background:rgba(74,222,128,.13);color:#4ADE80', noBtn: 'background:rgba(255,107,111,.12);color:#FF6B6F',
  seg: 'rgba(255,255,255,.08)', island: '#000',
};
const light = {
  name: 'light', bg: '#FFFFFF', ink: '#111113', ink2: '#5C5C64', ink3: '#9A9AA3', rule: 'rgba(0,0,0,.07)',
  lilac: '#7C68F0', yes: '#15803D', no: '#BE2A30', ghost: 'rgba(0,0,0,.14)',
  glass: 'background:rgba(0,0,0,.04);box-shadow:inset 0 0 0 .5px rgba(0,0,0,.05)',
  dock: 'background:rgba(255,255,255,.78);box-shadow:inset 0 0 0 .5px rgba(0,0,0,.06),0 14px 34px rgba(20,20,40,.14)',
  yesBtn: 'background:rgba(21,128,61,.09);color:#15803D', noBtn: 'background:rgba(190,42,48,.08);color:#BE2A30',
  seg: 'rgba(0,0,0,.05)', island: '#000',
};

// ---------- chart ----------
function smooth(pts) {
  // Catmull-Rom to cubic Bézier, gentle tension.
  let d = `M${pts[0][0].toFixed(1)},${pts[0][1].toFixed(1)}`;
  for (let i = 0; i < pts.length - 1; i++) {
    const p0 = pts[i - 1] || pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] || p2;
    const k = 0.16;
    const c1 = [p1[0] + (p2[0] - p0[0]) * k, p1[1] + (p2[1] - p0[1]) * k];
    const c2 = [p2[0] - (p3[0] - p1[0]) * k, p2[1] - (p3[1] - p1[1]) * k];
    d += ` C${c1[0].toFixed(1)},${c1[1].toFixed(1)} ${c2[0].toFixed(1)},${c2[1].toFixed(1)} ${p2[0].toFixed(1)},${p2[1].toFixed(1)}`;
  }
  return d;
}
function sample(h, n) {
  if (h.length <= n) return h.slice();
  const out = [];
  for (let i = 0; i < n; i++) out.push(h[Math.round((i * (h.length - 1)) / (n - 1))]);
  return out;
}
function scaleFor(series, H, padTop = 18, padBot = 18) {
  const all = series.flat();
  let lo = Math.min(...all), hi = Math.max(...all);
  const span = Math.max(hi - lo, 0.08);
  lo -= span * 0.12; hi += span * 0.12;
  return (v) => padTop + (1 - (v - lo) / (hi - lo)) * (H - padTop - padBot);
}
// One chart: the lead line in colour, others as quiet grey, an optional scrub point.
function chart(t, W, H, lead, others = [], scrubAt = null, fill = true) {
  const n = 64;
  const ls = sample(lead, n), os = others.map((o) => sample(o, n));
  const y = scaleFor([ls, ...os], H);
  const x = (i) => (i / (n - 1)) * (W - 28) + 2; // leave room for the end dot
  const pts = ls.map((v, i) => [x(i), y(v)]);
  const line = smooth(pts);
  const area = `${line} L${pts[n - 1][0]},${H} L${pts[0][0]},${H} Z`;
  const end = pts[n - 1];
  const id = 'g' + t.name + (scrubAt ?? 'r');
  let scrub = '';
  if (scrubAt != null) {
    const p = pts[scrubAt];
    scrub = `<line x1="${p[0]}" x2="${p[0]}" y1="0" y2="${H}" stroke="${t.ink3}" stroke-width="1" />
      <circle cx="${p[0]}" cy="${p[1]}" r="5.5" fill="${t.lilac}" stroke="${t.bg}" stroke-width="3"/>`;
  }
  const dim = scrubAt != null ? `<rect x="${pts[scrubAt][0]}" y="0" width="${W}" height="${H}" fill="${t.bg}" opacity=".55"/>` : '';
  return `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" style="display:block;overflow:visible">
    <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${t.lilac}" stop-opacity="${t.name === 'dark' ? .22 : .16}"/><stop offset="1" stop-color="${t.lilac}" stop-opacity="0"/></linearGradient></defs>
    ${os.map((o) => `<path d="${smooth(o.map((v, i) => [x(i), y(v)]))}" fill="none" stroke="${t.ghost}" stroke-width="1.5" stroke-linecap="round"/>`).join('')}
    ${fill ? `<path d="${area}" fill="url(#${id})"/>` : ''}
    <path d="${line}" fill="none" stroke="${t.lilac}" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round"/>
    ${dim}${scrub}
    ${scrubAt == null ? `<circle cx="${end[0]}" cy="${end[1]}" r="10" fill="${t.lilac}" opacity=".18"/><circle cx="${end[0]}" cy="${end[1]}" r="4.5" fill="${t.lilac}" stroke="${t.bg}" stroke-width="2.5"/>` : ''}
  </svg>`;
}

// ---------- pieces ----------
const icon = {
  back: (c) => `<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5l-7 7 7 7"/></svg>`,
  star: (c) => `<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linejoin="round"><path d="M12 3.6l2.6 5.3 5.8.8-4.2 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.2-4.1 5.8-.8z"/></svg>`,
  share: (c) => `<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 15V3.5M7.5 8L12 3.5 16.5 8M5 12.5v6A1.5 1.5 0 006.5 20h11a1.5 1.5 0 001.5-1.5v-6"/></svg>`,
  chev: (c) => `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 5l7 7-7 7"/></svg>`,
};
const statusBar = (t) => `<div class="sb" style="color:${t.ink}"><span>9:41</span><div class="island" style="background:${t.island}"></div><span class="sbr"><svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="${t.ink}"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="${t.ink}"/><rect x="10" y="3" width="3" height="9" rx="1" fill="${t.ink}"/><rect x="15" y="0" width="3" height="12" rx="1" fill="${t.ink}"/></svg><svg width="26" height="12" viewBox="0 0 26 12"><rect x=".5" y=".5" width="22" height="11" rx="3.5" fill="none" stroke="${t.ink}" opacity=".4"/><rect x="2" y="2" width="17" height="8" rx="2" fill="${t.ink}"/><rect x="24" y="4" width="1.6" height="4" rx=".8" fill="${t.ink}" opacity=".4"/></svg></span></div>`;
const nav = (t) => `<div class="nav"><div class="cb" style="${t.glass}">${icon.back(t.ink)}</div><div style="display:flex;gap:10px"><div class="cb" style="${t.glass}">${icon.star(t.ink)}</div><div class="cb" style="${t.glass}">${icon.share(t.ink)}</div></div></div>`;
const homeBar = (t) => `<div class="hb" style="background:${t.ink}"></div>`;
const art = (src, s, r) => `<img src="${src}" style="width:${s}px;height:${s}px;border-radius:${r}px;object-fit:cover;display:block"/>`;
const dock = (t, yesC, noC, label = 'Yes', noLabel = 'No') => `<div class="dock" style="${t.dock}">
  <div class="tb" style="${t.yesBtn}"><span>${label}</span><span class="tp">${yesC}¢</span></div>
  <div class="tb" style="${t.noBtn}"><span>${noLabel}</span><span class="tp">${noC}¢</span></div></div>`;
const ranges = (t, on = '1W') => `<div class="ranges">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div class="rg" style="${r === on ? `background:${t.seg};color:${t.ink}` : `color:${t.ink3}`}">${r}</div>`).join('')}</div>`;
const phone = (t, body) => `<div class="ph" style="background:${t.bg}">${statusBar(t)}${body}${homeBar(t)}</div>`;

// ---------- screens ----------
const B = D.binary;
const weekMove = Math.round((B.hist[B.hist.length - 1] - B.hist[0]) * 100);
const endDate = new Date(B.end); endDate.setUTCHours(endDate.getUTCHours() - 5);
const endTxt = endDate.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
const daysLeft = Math.max(1, Math.round((new Date(B.end) - new Date('2026-12-23T14:25:00Z')) / 86400000));
const vol = (v) => v >= 1e6 ? '$' + (v / 1e6).toFixed(1) + 'M' : '$' + Math.round(v / 1e3) + 'K';
const title = 'US x Iran ceasefire continues through January 15?';

function binary(t, scrubAt = null) {
  const n = 64, hs = sample(B.hist, n);
  const shown = scrubAt == null ? B.p : hs[scrubAt];
  const pctN = Math.round(shown * 100);
  // A scrubbed point reads as a date: the week runs back from the fetch time.
  const when = scrubAt == null ? null : new Date(Date.parse('2026-12-23T14:00:00Z') - (n - 1 - scrubAt) * (7 * 86400000 / (n - 1)));
  const whenTxt = when ? when.toLocaleString('en-US', { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', timeZone: 'America/New_York' }) : '';
  const moveLine = scrubAt == null
    ? `<span style="color:${weekMove >= 0 ? t.yes : t.no}">${weekMove >= 0 ? '+' : '−'}${Math.abs(weekMove)}</span><span style="color:${t.ink2}"> pts this week</span>`
    : `<span style="color:${t.ink2}">${whenTxt}</span>`;
  return phone(t, `${nav(t)}
    <div class="m20" style="margin-top:22px;display:flex;align-items:center;gap:8px">${art(B.image, 22, 6)}<span class="meta" style="color:${t.ink2}">Geopolitics</span></div>
    <div class="m20 title" style="color:${t.ink};margin-top:12px">${title}</div>
    <div class="m20" style="margin-top:22px;display:flex;align-items:baseline;gap:10px">
      <div class="hero" style="color:${t.ink}">${pctN}<span class="hpc" style="color:${t.ink2}">%</span></div>
      <div class="cap" style="color:${t.ink2}">chance</div></div>
    <div class="m20 mv">${moveLine}</div>
    <div style="margin-top:20px;padding-left:18px">${chart(t, 372, 150, B.hist, [], scrubAt)}</div>
    <div class="m20" style="margin-top:14px">${ranges(t)}</div>
    <div class="m20 facts" style="border-top:1px solid ${t.rule};margin-top:22px">
      <div><div class="fl" style="color:${t.ink3}">Volume</div><div class="fv" style="color:${t.ink}">${vol(B.volume)}</div></div>
      <div><div class="fl" style="color:${t.ink3}">Ends</div><div class="fv" style="color:${t.ink}">${endTxt}</div></div>
      <div><div class="fl" style="color:${t.ink3}">Time left</div><div class="fv" style="color:${t.ink}">${daysLeft} days</div></div></div>
    <div class="m20 rules" style="border-top:1px solid ${t.rule}"><div style="flex:1;min-width:0"><div class="fl" style="color:${t.ink3}">Resolves Yes if</div><div class="rt" style="color:${t.ink2}">No US military action against Iran by Jan 15.</div></div>${icon.chev(t.ink3)}</div>
    ${dock(t, Math.round(B.ask * 100), Math.round((1 - B.bid) * 100))}`);
}

const M = D.multi;
function multi(t) {
  const lead = M.outcomes[0];
  const others = M.outcomes.slice(1).filter((o) => o.hist && o.hist.length > 10).map((o) => o.hist);
  const rows = M.outcomes.slice(0, 4).map((o, i) => {
    const p = Math.round(o.p * 100);
    return `<div class="orow" style="${i ? `border-top:1px solid ${t.rule}` : ''}">
      <div style="flex:1;min-width:0"><div class="on" style="color:${t.ink}">${o.label}</div>
        <div class="obar" style="background:${t.rule}"><div style="width:${Math.max(o.p * 100, 1.5)}%;background:${i === 0 ? t.lilac : t.ink3};opacity:${i === 0 ? 1 : .55}"></div></div></div>
      <div class="op" style="color:${i === 0 ? t.ink : t.ink2}">${p < 1 ? '<1' : p}%</div>
      <div class="ob" style="${t.yesBtn}">Yes</div></div>`;
  }).join('');
  return phone(t, `${nav(t)}
    <div class="m20" style="margin-top:22px;display:flex;align-items:center;gap:8px">${art(M.image, 22, 6)}<span class="meta" style="color:${t.ink2}">Economy · ${M.outcomes.length} outcomes</span></div>
    <div class="m20 title" style="color:${t.ink};margin-top:12px">${M.title}</div>
    <div class="m20" style="margin-top:22px;display:flex;align-items:baseline;gap:10px">
      <div class="hero sm" style="color:${t.ink}">${Math.round(lead.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div>
      <div class="cap" style="color:${t.ink2}">${lead.label}</div></div>
    <div style="margin-top:18px;padding-left:18px">${chart(t, 372, 128, lead.hist, others, null, false)}</div>
    <div class="m20" style="margin-top:12px">${ranges(t)}</div>
    <div class="m20" style="margin-top:18px;border-top:1px solid ${t.rule}">${rows}</div>
    <div class="m20 more" style="color:${t.ink3}">1 more outcome · ${vol(M.volume)} traded</div>`);
}

// ---------- board ----------
const css = `@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}body{background:#161618;font-family:AT;-webkit-font-smoothing:antialiased;width:1980px;padding:88px 96px 96px}
.head{display:flex;justify-content:space-between;align-items:flex-end;color:#F4F4F6}.head h1{font:600 52px/1 AD;letter-spacing:-.03em}.head p{font:400 18px/1.5 AT;color:#8A8A94;margin-top:14px;max-width:760px}.head .src{font:400 14px/1.6 AT;color:#6E6E78;text-align:right}
.row{display:flex;gap:56px;margin-top:64px;align-items:flex-start}.cell{width:390px}.lab{font:500 15px AT;color:#F4F4F6;margin-top:22px}.note{font:400 14px/1.5 AT;color:#8A8A94;margin-top:6px}
.ph{position:relative;width:390px;height:844px;border-radius:56px;overflow:hidden;box-shadow:0 0 0 1px rgba(255,255,255,.06),0 40px 80px rgba(0,0,0,.45)}
.sb{height:54px;display:flex;align-items:center;justify-content:space-between;padding:0 30px 0 44px;font:600 17px AD;position:relative}.sbr{display:flex;gap:7px;align-items:center}
.island{position:absolute;left:50%;top:11px;width:126px;height:37px;border-radius:20px;transform:translateX(-50%)}
.nav{display:flex;justify-content:space-between;padding:6px 16px 0}.cb{width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;backdrop-filter:blur(20px)}
.m20{margin-left:20px;margin-right:20px}.meta{font:500 14px AT}.title{font:600 27px/1.14 AD;letter-spacing:-.022em}
.hero{font:600 84px/.9 AD;letter-spacing:-.045em}.hero.sm{font-size:64px}.hpc{font-size:.5em;letter-spacing:0;margin-left:3px}.cap{font:400 17px AT}
.mv{font:500 15px AT;margin-top:10px}
.ranges{display:flex;justify-content:space-between}.rg{width:56px;height:30px;border-radius:15px;display:flex;align-items:center;justify-content:center;font:500 14px AT}
.facts{display:flex;justify-content:space-between;padding-top:16px}.facts>div{flex:1}.fl{font:400 13px AT}.fv{font:500 17px AT;margin-top:4px}
.rules{display:flex;align-items:center;gap:12px;margin-top:16px;padding-top:14px}.rt{font:400 15px/1.35 AT;margin-top:4px}
.dock{position:absolute;left:12px;right:12px;bottom:30px;height:68px;border-radius:34px;padding:8px;display:flex;gap:8px;backdrop-filter:blur(30px)}
.tb{flex:1;border-radius:26px;display:flex;align-items:center;justify-content:space-between;padding:0 22px;font:500 17px AT}.tp{font:600 19px AD;letter-spacing:-.01em}
.hb{position:absolute;left:50%;bottom:8px;width:134px;height:5px;border-radius:3px;transform:translateX(-50%);opacity:.9}
.orow{display:flex;align-items:center;gap:14px;height:66px}.on{font:500 16px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.obar{height:3px;border-radius:2px;margin-top:9px;overflow:hidden}.obar>div{height:100%;border-radius:2px}
.op{font:600 19px AD;width:52px;text-align:right;letter-spacing:-.01em}.ob{height:34px;padding:0 16px;border-radius:17px;display:flex;align-items:center;font:500 15px AT}
.more{font:400 14px AT;margin-top:14px}`;

const scrubIdx = 40;
const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body>
<div class="head"><div><h1>Market page, quiet</h1><p>One number, the chart, two buttons. Everything else stays out of the way.</p></div>
<div class="src">Live Polymarket data<br>${D.fetchedAt}</div></div>
<div class="row">
  <div class="cell">${binary(dark)}<div class="lab">Resting</div><div class="note">The chance leads. The week's move is the only colour above the chart.</div></div>
  <div class="cell">${binary(dark, scrubIdx)}<div class="lab">Scrubbing</div><div class="note">Drag the chart. The number follows your finger and the date replaces the move.</div></div>
  <div class="cell">${multi(dark)}<div class="lab">Many outcomes</div><div class="note">The leader is lilac, the rest grey. One row per outcome, one button.</div></div>
  <div class="cell">${binary(light)}<div class="lab">Light</div><div class="note">Same page in daylight.</div></div>
</div></body></html>`;

(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1980, height: 1200 }, deviceScaleFactor: SCALE });
  await p.setContent(html, { waitUntil: 'networkidle' });
  await p.evaluate(() => document.fonts.ready);
  const file = path.join(OUT, 'market-quiet.png');
  await p.screenshot({ path: file, fullPage: true });
  await b.close();
  console.log(file);
})();
