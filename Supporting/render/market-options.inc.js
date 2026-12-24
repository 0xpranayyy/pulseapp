// ---------- market page: four options (inserted into quiet-app.js) ----------
// Every number is live Polymarket data from data.json; nothing is invented
// except the scrub point, which is a real hour from the same history.
const MO = (() => {
  const yesC = Math.round(B.ask * 100), noC = Math.round((1 - B.bid) * 100);
  const n = B.hist.length, si = Math.round(n * 0.62), sv2 = B.hist[si];
  const at = new Date(FETCHED.getTime() - (n - 1 - si) * 3600e3);
  const when = et(at, { weekday: 'short', month: 'short', day: 'numeric' }) + ' · ' + et(at, { hour: 'numeric', hour12: true });
  const days = Math.round((new Date(B.end) - FETCHED) / 864e5);
  const ends = et(B.end, { month: 'short', day: 'numeric' });
  const mEnds = et(M.end, { month: 'short', day: 'numeric' });
  const win = (c) => (10 / (c / 100)).toFixed(2);
  return { yesC, noC, si, sv2, when, days, ends, mEnds, win, week: Math.round((B.hist[n - 1] - B.hist[0]) * 100), day: Math.round(B.d * 100) };
})();
const ON_LILAC = '#16131F';
const signed = (v, unit = ' pts') => v === 0 ? 'No change' : `${v > 0 ? '+' : '−'}${Math.abs(v)}${unit}`;
const moveTone = (v) => v > 0 ? t.yes : v < 0 ? t.no : t.ink2;

// A chart with real controls: grid, labels, a scrub point, end labels.
function pchart(W, H, lead, o = {}) {
  const N = Math.min(120, lead.length, ...(o.others || []).map((h) => h.length)), ls = sample(lead, N), os = (o.others || []).map((h) => sample(h, N));
  const all = [ls, ...os].flat();
  let lo = o.lo ?? Math.min(...all), hi = o.hi ?? Math.max(...all);
  if (o.lo == null) { const sp = Math.max(hi - lo, .1); lo = Math.max(0, lo - sp * .18); hi = Math.min(1, hi + sp * .18); }
  const pl = o.pl ?? 0, pr = o.pr ?? 0, pt = o.pt ?? 10, pb = o.pb ?? 10;
  const x = (i) => pl + (i / (N - 1)) * (W - pl - pr), y = (v) => pt + (1 - (v - lo) / (hi - lo)) * (H - pt - pb);
  const P = ls.map((v, i) => [x(i), y(v)]), line = smooth(P), e = P[N - 1], id = 'pc' + (gid++), c = o.color || t.lilac;
  const th = o.th || { grid: 'rgba(255,255,255,.07)', label: t.ink3, ring: t.bg, field: 'rgba(255,255,255,.2)', cursor: 'rgba(255,255,255,.4)' };
  const step = [.05, .1, .2, .25].find((s) => (hi - lo) / s <= 4) || .25;
  const ticks = o.ticks || []; if (!o.ticks) for (let v = Math.ceil(lo / step) * step; v <= hi + 1e-9; v += step) ticks.push(+v.toFixed(2));
  const grid = o.grid === false ? '' : ticks.map((v) => `<line x1="${pl}" x2="${W - (o.labelPad ?? 0)}" y1="${y(v)}" y2="${y(v)}" stroke="${th.grid}" stroke-dasharray="2 4"/>${o.labels ? `<text x="${W}" y="${y(v) + 4}" text-anchor="end" font-family="AT" font-size="11" fill="${th.label}">${Math.round(v * 100)}%</text>` : ''}`).join('');
  const sIdx = o.scrub != null ? Math.round(o.scrub * (N - 1)) : null;
  const sx = sIdx != null ? P[sIdx][0] : 0;
  const clipL = `<clipPath id="${id}l"><rect x="0" y="0" width="${sx}" height="${H}"/></clipPath><clipPath id="${id}r"><rect x="${sx}" y="0" width="${W}" height="${H}"/></clipPath>`;
  const others = os.map((h) => `<path d="${smooth(h.map((v, i) => [x(i), y(v)]))}" fill="none" stroke="${th.field}" stroke-width="1.5" stroke-linecap="round"/>`).join('');
  const area = o.fill === false ? '' : `<path d="${line} L${e[0]},${H} L${P[0][0]},${H} Z" fill="url(#${id})"${sIdx != null ? ` clip-path="url(#${id}l)"` : ''}/>`;
  const leadPath = sIdx != null
    ? `<path d="${line}" fill="none" stroke="${c}" stroke-width="2.25" stroke-linecap="round" clip-path="url(#${id}l)"/><path d="${line}" fill="none" stroke="${c}" stroke-opacity=".28" stroke-width="2.25" stroke-linecap="round" clip-path="url(#${id}r)"/>`
    : `<path d="${line}" fill="none" stroke="${c}" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round"/>`;
  const dot = sIdx != null
    ? `<line x1="${sx}" x2="${sx}" y1="0" y2="${H}" stroke="${th.cursor}" stroke-width="1"/><circle cx="${sx}" cy="${P[sIdx][1]}" r="13" fill="${c}" opacity=".2"/><circle cx="${sx}" cy="${P[sIdx][1]}" r="5.5" fill="${c}" stroke="${th.ring}" stroke-width="2.5"/>`
    : `<circle cx="${e[0]}" cy="${e[1]}" r="11" fill="${c}" opacity=".18"/><circle cx="${e[0]}" cy="${e[1]}" r="4.5" fill="${c}" stroke="${th.ring}" stroke-width="2.5"/>`;
  const ghost = o.ghost != null ? `<line x1="${pl}" x2="${W}" y1="${y(o.ghost)}" y2="${y(o.ghost)}" stroke="rgba(255,255,255,.35)" stroke-dasharray="3 4"/>` : '';
  return `<svg width="${W}" height="${H}" style="display:block;overflow:visible"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${c}" stop-opacity="${o.fillTop ?? .28}"/><stop offset="1" stop-color="${c}" stop-opacity="0"/></linearGradient>${clipL}</defs>${grid}${ghost}${others}${area}${leadPath}${dot}${o.extra ? o.extra(x, y, N) : ''}</svg>`;
}

const moRange = (on = '1W', glass = false) => `<div class="mor" style="${glass ? t.glass : 'background:rgba(255,255,255,.055)'}">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div style="${r === on ? `background:${t.lilac};color:${ON_LILAC}` : `color:${t.ink2}`}">${r}</div>`).join('')}</div>`;
const moDock = (a, b) => `<div class="modock" style="background:rgba(30,30,34,.6);backdrop-filter:blur(30px) saturate(1.8);box-shadow:inset 0 .5px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.08),0 16px 36px rgba(0,0,0,.45)">
  <div class="mob" style="background:rgba(74,222,128,.14);box-shadow:inset 0 0 0 .5px rgba(74,222,128,.28)"><span style="color:${t.yes}">${a[0]}</span><b style="color:${t.ink}">${a[1]}</b></div>
  <div class="mob" style="background:rgba(255,107,111,.13);box-shadow:inset 0 0 0 .5px rgba(255,107,111,.26)"><span style="color:${t.no}">${b[0]}</span><b style="color:${t.ink}">${b[1]}</b></div></div>`;
const moHead = (img, kicker, sub) => `<div class="m20 mohd">${`<img src="${img}" class="moart"/>`}<div><div class="mok" style="color:${t.ink}">${kicker}</div><div class="mos" style="color:${t.ink3}">${sub}</div></div></div>`;
const BT = 'US x Iran ceasefire continues through January 15?';
const MT = 'Fed decision in January?';
const leadO = M.outcomes[0], fieldO = M.outcomes.slice(1).filter((o) => o.hist && o.hist.length > 10);
const rulesRow = (txt = 'No US military action against Iran by Jan 15.') => `<div class="m20 morule" style="border-top:1px solid ${t.rule}"><div style="flex:1;min-width:0"><div class="fl" style="color:${t.ink3}">Resolves Yes if</div><div class="rtx" style="color:${t.ink2}">${txt}</div></div>${I.chev(t.ink3)}</div>`;

// A · Glow: the polished version of today's page.
const glowLayer = (src, h) => glowTop(src, h);
S.oa_binary = () => phone(`${navRow()}${moHead(B.image, 'Geopolitics', `${vol(B.volume)} traded · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:16px">${BT}</div>
  <div class="m20 herorow" style="margin-top:18px"><div class="hero" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div><div class="cap" style="color:${t.ink2}">chance</div><div class="mochip" style="color:${moveTone(MO.week)};background:${MO.week > 0 ? 'rgba(74,222,128,.12)' : 'rgba(255,107,111,.12)'}">${signed(MO.week)} this week</div></div></div>
  <div style="margin:18px 20px 0">${pchart(350, 150, B.hist, { labels: true, labelPad: 34, pr: 38 })}</div>
  <div class="m20" style="margin-top:14px">${moRange()}</div>
  ${rulesRow()}
  ${moDock(['Buy Yes', MO.yesC + '¢'], ['Buy No', MO.noC + '¢'])}`, { layer: glowLayer(B.image, 470) });
S.oa_multi = () => phone(`${navRow()}${moHead(M.image, 'Economy · 5 outcomes', `${vol(M.volume)} traded · ends ${MO.mEnds}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:16px">${MT}</div>
  <div class="m20 herorow" style="margin-top:16px"><div class="hero sm" style="color:${t.ink}">${Math.round(leadO.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">${leadO.label}</div></div>
  <div style="margin:14px 20px 0">${pchart(350, 118, leadO.hist, { others: fieldO.map((o) => o.hist), lo: 0, hi: 1, ticks: [0, .5, 1], labels: true, labelPad: 34, pr: 38, fillTop: .14 })}</div>
  <div class="m20" style="margin-top:12px">${moRange('1M')}</div>
  <div class="m20" style="margin-top:14px">${M.outcomes.slice(0, 4).map((o, i) => `<div class="moorow" style="${i === 0 ? `background:rgba(167,151,255,.12);box-shadow:inset 0 0 0 1px rgba(167,151,255,.38)` : ''}"><div style="flex:1;min-width:0"><div class="on" style="color:${t.ink}">${o.label}</div><div class="obar" style="background:rgba(255,255,255,.07)"><div style="width:${Math.max(o.p * 100, 1.5)}%;background:${i ? 'rgba(255,255,255,.3)' : t.lilac}"></div></div></div><div class="op" style="color:${i ? t.ink2 : t.ink}">${pct(o.p)}</div></div>`).join('')}</div>
  ${moDock(['Yes', cents(leadO.p)], ['No', cents(1 - leadO.p)])}`, { layer: glowLayer(M.image, 420) });
S.oa_scrub = () => phone(`${navRow()}${moHead(B.image, 'Geopolitics', `${vol(B.volume)} traded · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:16px">${BT}</div>
  <div class="m20 herorow" style="margin-top:18px"><div class="hero" style="color:${t.ink}">${Math.round(MO.sv2 * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div><div class="cap" style="color:${t.ink2}">chance</div><div class="mochip" style="color:${t.ink};background:rgba(255,255,255,.08)">${MO.when}</div></div></div>
  <div style="margin:18px 20px 0">${pchart(350, 150, B.hist, { labels: true, labelPad: 34, pr: 38, scrub: MO.si / (B.hist.length - 1) })}</div>
  <div class="m20" style="margin-top:14px">${moRange()}</div>
  <div class="m20 mohint" style="color:${t.ink3}">Haptic tick at each hour · lift to return to now</div>
  ${moDock(['Buy Yes', MO.yesC + '¢'], ['Buy No', MO.noC + '¢'])}`, { layer: glowLayer(B.image, 470) });

// B · Cut: the Pulse mark as the page. One slab, cut at the price.
const slab = (p, ghost, opts = {}) => {
  const w = 350, yw = Math.round(w * p) - 2, gx = Math.round(w * ghost);
  return `<div class="slab" style="height:${opts.h || 132}px">
    <div class="slabY" style="width:${yw}px"><div class="slabL" style="color:${ON_LILAC}">Yes</div><div class="slabP" style="color:${ON_LILAC}">${pct(p)}</div><div class="slabB" style="background:rgba(22,19,31,.14);color:${ON_LILAC}">Buy · ${MO.yesC}¢</div></div>
    <div class="slabN" style="width:${w - yw - 4}px"><div class="slabL" style="color:${t.ink2}">No</div><div class="slabP" style="color:${t.ink}">${pct(1 - p)}</div><div class="slabB" style="background:rgba(255,255,255,.08);color:${t.ink}">Buy · ${MO.noC}¢</div></div>
    <div class="slabG" style="left:${gx}px;top:-12px"></div><div class="slabG" style="left:${gx}px;bottom:-12px"></div><div class="slabGL" style="left:${gx}px;color:${t.ink3}">week ago · ${pct(ghost)}</div></div>`;
};
S.ob_binary = () => phone(`${navRow()}${metaLine(B.image, `Geopolitics · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${BT}</div>
  <div class="m20" style="margin-top:34px">${slab(B.p, B.hist[0])}</div>
  <div class="m20 mv" style="margin-top:14px"><span style="color:${moveTone(MO.week)}">${signed(MO.week)}</span><span style="color:${t.ink2}"> since a week ago · tap a side to buy</span></div>
  <div style="margin:26px 20px 0">${pchart(350, 96, B.hist, { grid: false, fillTop: .2, ghost: B.hist[0] })}</div>
  <div class="m20" style="margin-top:12px">${moRange()}</div>
  <div class="m20 facts" style="border-top:1px solid ${t.rule};margin-top:20px"><div><div class="fl" style="color:${t.ink3}">Volume</div><div class="fv" style="color:${t.ink}">${vol(B.volume)}</div></div><div><div class="fl" style="color:${t.ink3}">Ends</div><div class="fv" style="color:${t.ink}">${MO.ends}</div></div><div><div class="fl" style="color:${t.ink3}">Time left</div><div class="fv" style="color:${t.ink}">${MO.days} days</div></div></div>
  ${rulesRow()}`);
S.ob_multi = () => {
  const segs = M.outcomes.map((o, i) => `<div style="flex:${Math.max(o.p, .012)};background:${i === 0 ? t.lilac : i === 1 ? 'rgba(255,255,255,.42)' : 'rgba(255,255,255,.2)'}"></div>`).join('');
  return phone(`${navRow()}${metaLine(M.image, `Economy · ends ${MO.mEnds}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${MT}</div>
  <div class="m20 ribbon">${segs}</div>
  <div class="m20 mv" style="margin-top:10px;color:${t.ink2}">All five outcomes add up to 100%</div>
  <div class="m20" style="margin-top:22px;display:flex;flex-direction:column;gap:10px">${M.outcomes.map((o, i) => `<div class="mrow"><div class="mslab"><div class="mfill" style="width:${o.p * 100}%;background:${i === 0 ? t.lilac : 'rgba(255,255,255,.12)'}"></div><span class="mname" style="color:${i === 0 && o.p > .3 ? ON_LILAC : t.ink}">${o.label}</span></div><span class="mpct" style="color:${i === 0 ? t.ink : t.ink2}">${pct(o.p)}</span><span class="mbuy" style="${t.yesBtn}">${cents(o.p)}</span></div>`).join('')}</div>
  <div class="m20 fine2" style="color:${t.ink3};margin-top:16px">Tap an outcome to buy Yes. Hold for No.</div>`);
};
S.ob_press = () => phone(`${navRow()}${metaLine(B.image, `Geopolitics · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${BT}</div>
  <div class="m20" style="margin-top:34px;transform:scale(.985);transform-origin:left center">${slab(B.p, B.hist[0]).replace('class="slabY"', 'class="slabY press"')}</div>
  <div class="m20 mv" style="margin-top:14px;color:${t.ink2}">Buying Yes at ${MO.yesC}¢ · ${Math.round(B.p * 100)}% chance</div>
  <div class="mopanel" style="background:${t.raised}">
    <div class="mopt"><div><div class="fl" style="color:${t.ink3}">You pay</div><div class="moamt" style="color:${t.ink}">$10</div></div><div style="text-align:right"><div class="fl" style="color:${t.ink3}">To win</div><div class="moamt" style="color:${t.ink}">$${MO.win(MO.yesC)}</div></div></div>
    <div class="mochips">${['$5', '$10', '$25', '$50'].map((x) => `<div style="${x === '$10' ? `background:rgba(167,151,255,.16);box-shadow:inset 0 0 0 1px rgba(167,151,255,.5);color:${t.ink}` : `background:rgba(255,255,255,.06);color:${t.ink}`}">${x}</div>`).join('')}</div>
    <div class="mohold" style="background:rgba(74,222,128,.16);color:${t.yes}"><div class="mohf" style="background:rgba(74,222,128,.3)"></div><span>Hold to buy Yes · $10</span></div>
    <div class="mofine" style="color:${t.ink3}">Pulse pays the network fee</div></div>`);

// C · Two sides: the page is the ticket. Yes and No are the first thing you see.
const sideCard = (side, c, p, open = false) => {
  const yes = side === 'Yes', col = yes ? t.yes : t.no;
  return `<div class="side" style="background:${yes ? 'rgba(74,222,128,.09)' : 'rgba(255,107,111,.08)'};box-shadow:inset 0 0 0 1px ${yes ? 'rgba(74,222,128,.22)' : 'rgba(255,107,111,.2)'}">
    <div class="sdl" style="color:${col}">${side}</div><div class="sdp" style="color:${t.ink}">${c}¢</div><div class="sdw" style="color:${t.ink2}">$10 wins <b style="color:${t.ink}">$${MO.win(c)}</b></div></div>`;
};
S.oc_binary = () => phone(`${navRow()}${metaLine(B.image, `Geopolitics · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${BT}</div>
  <div class="m20 herorow" style="margin-top:14px"><div class="hero md" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">chance · <span style="color:${moveTone(MO.week)}">${signed(MO.week, '')}</span> this week</div></div>
  <div class="m20 sides">${sideCard('Yes', MO.yesC, B.p)}${sideCard('No', MO.noC, 1 - B.p)}</div>
  <div style="margin:24px 20px 0">${pchart(350, 116, B.hist, { labels: true, labelPad: 34, pr: 38, fillTop: .2 })}</div>
  <div class="m20" style="margin-top:12px">${moRange()}</div>
  ${rulesRow()}`);
S.oc_multi = () => phone(`${navRow()}${metaLine(M.image, `Economy · ends ${MO.mEnds}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${MT}</div>
  <div style="margin:18px 20px 0">${pchart(350, 104, leadO.hist, { others: fieldO.map((o) => o.hist), lo: 0, hi: 1, grid: false, fillTop: .18 })}</div>
  <div class="m20" style="margin-top:18px">${M.outcomes.map((o, i) => `<div class="corow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1;min-width:0"><div class="on" style="color:${t.ink}">${o.label}</div><div class="cos" style="color:${i === 0 ? t.lilac : t.ink3}">${pct(o.p)} chance</div></div><div class="cop" style="background:rgba(74,222,128,.12);color:${t.yes}">Yes <b style="color:${t.ink}">${cents(o.p)}</b></div><div class="cop" style="background:rgba(255,107,111,.11);color:${t.no}">No <b style="color:${t.ink}">${cents(1 - o.p)}</b></div></div>`).join('')}</div>`);
S.oc_open = () => phone(`${navRow()}${metaLine(B.image, `Geopolitics · ends ${MO.ends}`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${BT}</div>
  <div class="m20 herorow" style="margin-top:14px"><div class="hero md" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">chance of Yes</div></div>
  <div class="m20 ticket" style="background:rgba(74,222,128,.09);box-shadow:inset 0 0 0 1px rgba(74,222,128,.28)">
    <div class="tkh"><span style="color:${t.yes}">Buy Yes</span><span style="color:${t.ink2}">at ${MO.yesC}¢ · switch to No ${MO.noC}¢</span></div>
    <div class="tka" style="color:${t.ink}">$10<span class="caret" style="background:${t.yes}"></span></div>
    <div class="tkw"><span style="color:${t.ink2}">To win </span><span style="color:${t.ink}">$${MO.win(MO.yesC)}</span> <span style="color:${t.yes}">+$${(MO.win(MO.yesC) - 10).toFixed(2)}</span></div>
    <div class="mochips" style="margin-top:16px">${['$5', '$10', '$25', 'Max'].map((x) => `<div style="${x === '$10' ? `background:rgba(74,222,128,.2);color:${t.ink}` : `background:rgba(255,255,255,.07);color:${t.ink}`}">${x}</div>`).join('')}</div>
    <div class="tkb" style="background:${t.yes};color:#06200F">Buy Yes · $10</div></div>
  <div class="m20 fine2" style="color:${t.ink3};margin-top:14px;text-align:center">Right here on the page. No sheet, no extra step.</div>`);

// D · Canvas: the chart is the page, edge to edge.
const canvasTop = (lead, o = {}) => `<div class="canvas">${pchart(390, 300, lead, { pt: 70, pb: 56, pr: 14, labels: false, fillTop: .38, ...o })}</div>`;
S.od_binary = () => phone(`${navRow()}
  <div class="m20" style="margin-top:4px;display:flex;gap:10px;align-items:center">${art(B.image, 28, 8)}<div class="dtitle" style="color:${t.ink}">${BT}</div></div>
  <div class="dwrap">${canvasTop(B.hist)}
    <div class="dhero"><div class="hero" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="mv" style="margin-top:6px"><span style="color:${moveTone(MO.week)}">${signed(MO.week)}</span><span style="color:${t.ink2}"> this week</span></div></div>
    <div class="drange">${moRange('1W', true)}</div></div>
  <div class="m20 dlist">${[['Volume', vol(B.volume)], ['Ends', `${MO.ends} · ${MO.days} days`], ['Resolves Yes if', 'No US military action by Jan 15']].map(([k, v], i) => `<div class="drow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span style="color:${t.ink3}">${k}</span><span style="color:${t.ink}">${v}</span></div>`).join('')}</div>
  ${moDock(['Buy Yes', MO.yesC + '¢'], ['Buy No', MO.noC + '¢'])}`, { layer: glowLayer(B.image, 380) });
S.od_multi = () => {
  const ends = (x, y, N) => [[leadO, t.lilac, ON_LILAC], [fieldO[0], 'rgba(255,255,255,.16)', t.ink]].map(([o, bg, ink]) => {
    const v = sample(o.hist, N)[N - 1], yy = y(v); const label = `${o.label} ${pct(o.p)}`; const w = label.length * 6.6 + 20;
    return `<g transform="translate(${390 - w - 30},${yy - 13})"><rect width="${w}" height="26" rx="13" fill="${bg}"/><text x="${w / 2}" y="17" text-anchor="middle" font-family="AT" font-weight="500" font-size="12" fill="${ink}">${label}</text></g>`;
  }).join('');
  return phone(`${navRow()}
  <div class="m20" style="margin-top:4px;display:flex;gap:10px;align-items:center">${art(M.image, 28, 8)}<div class="dtitle" style="color:${t.ink}">${MT}</div></div>
  <div class="dwrap">${canvasTop(leadO.hist, { others: fieldO.map((o) => o.hist), lo: 0, hi: 1, pr: 14, extra: ends, fillTop: .16 })}
    <div class="dhero"><div class="hero sm" style="color:${t.ink}">${Math.round(leadO.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="mv" style="margin-top:6px;color:${t.ink2}">${leadO.label}</div></div>
    <div class="drange">${moRange('1M', true)}</div></div>
  <div class="m20" style="margin-top:6px">${M.outcomes.map((o, i) => `<div class="drow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span style="color:${t.ink};display:flex;align-items:center;gap:10px"><i class="ddot" style="background:${i === 0 ? t.lilac : 'rgba(255,255,255,.3)'}"></i>${o.label}</span><span style="display:flex;gap:14px;align-items:center"><span style="color:${i === 0 ? t.ink : t.ink2};font:600 17px AD">${pct(o.p)}</span><span class="mbuy" style="${t.yesBtn}">${cents(o.p)}</span></span></div>`).join('')}</div>`, { layer: glowLayer(M.image, 340) });
};
S.od_scrub = () => {
  const chip = (x, y, N) => { const xi = x(Math.round(MO.si / (B.hist.length - 1) * (N - 1))); const cx = Math.min(Math.max(xi - 74, 12), 390 - 160); return `<g transform="translate(${cx},${62})"><rect width="148" height="30" rx="15" fill="rgba(36,36,40,.92)" stroke="rgba(255,255,255,.12)"/><text x="74" y="19.5" text-anchor="middle" font-family="AT" font-weight="500" font-size="12.5" fill="${t.ink}">${MO.when}</text></g>`; };
  return phone(`${navRow()}
  <div class="m20" style="margin-top:4px;display:flex;gap:10px;align-items:center">${art(B.image, 28, 8)}<div class="dtitle" style="color:${t.ink}">${BT}</div></div>
  <div class="dwrap">${canvasTop(B.hist, { scrub: MO.si / (B.hist.length - 1), pt: 104, extra: chip })}
    <div class="dhero"><div class="hero" style="color:${t.ink}">${Math.round(MO.sv2 * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div></div>
    <div class="drange">${moRange('1W', true)}</div></div>
  <div class="m20 dlist">${[['Volume', vol(B.volume)], ['Ends', `${MO.ends} · ${MO.days} days`], ['Resolves Yes if', 'No US military action by Jan 15']].map(([k, v], i) => `<div class="drow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span style="color:${t.ink3}">${k}</span><span style="color:${t.ink}">${v}</span></div>`).join('')}</div>
  ${moDock(['Buy Yes', MO.yesC + '¢'], ['Buy No', MO.noC + '¢'])}`, { layer: glowLayer(B.image, 380) });
};
const moCss = `
.mohd{display:flex;align-items:center;gap:12px;margin-top:18px}.moart{width:44px;height:44px;border-radius:12px;object-fit:cover;box-shadow:0 6px 16px rgba(0,0,0,.35),0 0 0 .5px rgba(255,255,255,.12)}.mok{font:500 15px AT}.mos{font:400 13px AT;margin-top:2px}
.mochip{display:inline-flex;height:24px;align-items:center;padding:0 10px;border-radius:12px;font:500 13px AT;margin-top:6px}
.mor{display:flex;height:36px;border-radius:18px;padding:3px}.mor>div{flex:1;border-radius:15px;display:flex;align-items:center;justify-content:center;font:500 13px AT}
.modock{position:absolute;left:12px;right:12px;bottom:30px;height:68px;border-radius:34px;padding:7px;display:flex;gap:7px;z-index:7}.mob{flex:1;border-radius:27px;display:flex;align-items:center;justify-content:space-between;padding:0 20px;font:500 16px AT}.mob b{font:600 19px AD}
.moorow{display:flex;align-items:center;gap:14px;height:58px;border-radius:16px;padding:0 14px;margin:0 -14px}
.morule{display:flex;align-items:center;gap:12px;margin-top:18px;padding-top:16px}.mohint{font:400 13px AT;margin-top:14px;text-align:center}
.slab{position:relative;display:flex;gap:4px}.slabY,.slabN{position:relative;border-radius:28px;padding:16px 18px;display:flex;flex-direction:column}.slabY{background:#A797FF;box-shadow:inset 0 1px 0 rgba(255,255,255,.35),0 10px 30px rgba(167,151,255,.18)}.slabN{background:#1B1A20;box-shadow:inset 0 0 0 1px rgba(255,255,255,.07)}
.slabY.press{box-shadow:inset 0 1px 0 rgba(255,255,255,.35),0 0 0 4px rgba(167,151,255,.22),0 16px 40px rgba(167,151,255,.32)}
.slabL{font:500 14px AT}.slabP{font:600 44px/1 AD;letter-spacing:-.035em;margin-top:6px}.slabB{margin-top:auto;align-self:flex-start;height:26px;padding:0 11px;border-radius:13px;display:flex;align-items:center;font:500 13px AT}
.slabG{position:absolute;height:8px;width:0;border-left:1.5px solid rgba(255,255,255,.55)}.slabGL{position:absolute;top:-30px;transform:translateX(-50%);font:500 11px AT;white-space:nowrap}
.ribbon{display:flex;gap:3px;height:14px;margin-top:28px}.ribbon>div{border-radius:7px}
.mrow{display:flex;align-items:center;gap:10px}.mslab{flex:1;position:relative;height:56px;border-radius:18px;background:rgba(255,255,255,.045);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.07);display:flex;align-items:center;padding:0 8px 0 16px;overflow:hidden;gap:10px}.mfill{position:absolute;left:0;top:0;bottom:0;border-radius:18px}
.mname{position:relative;flex:1;font:500 15px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.mpct{position:relative;font:600 18px AD;width:46px;text-align:right}.mbuy{position:relative;height:32px;min-width:54px;padding:0 12px;border-radius:16px;display:flex;align-items:center;justify-content:center;font:600 14px AD}
.mopanel{position:absolute;left:0;right:0;bottom:0;border-radius:34px 34px 0 0;padding:22px 20px 34px;box-shadow:0 -20px 50px rgba(0,0,0,.5),inset 0 .5px 0 rgba(255,255,255,.1)}
.mopt{display:flex;justify-content:space-between}.moamt{font:600 34px AD;letter-spacing:-.03em;margin-top:4px}
.mochips{display:flex;gap:8px;margin-top:18px}.mochips>div{flex:1;height:40px;border-radius:20px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.mohold{position:relative;overflow:hidden;height:56px;border-radius:28px;margin-top:18px;display:flex;align-items:center;justify-content:center;font:500 17px AT}.mohf{position:absolute;left:0;top:0;bottom:0;width:38%}.mohold span{position:relative}.mofine{font:400 12px AT;text-align:center;margin-top:12px}
.sides{display:flex;gap:10px;margin-top:22px}.side{flex:1;border-radius:24px;padding:16px 16px 14px}.sdl{font:500 15px AT}.sdp{font:600 42px/1 AD;letter-spacing:-.035em;margin-top:10px}.sdw{font:400 13px AT;margin-top:12px}.sdw b{font-weight:500}
.corow{display:flex;align-items:center;gap:8px;height:64px}.cos{font:500 13px AT;margin-top:3px}.cop{height:34px;padding:0 11px;border-radius:17px;display:flex;align-items:center;gap:5px;font:500 13px AT}.cop b{font:600 14px AD}
.ticket{margin-top:22px;border-radius:28px;padding:18px 18px 18px}.tkh{display:flex;justify-content:space-between;font:500 14px AT}.tka{font:600 56px/1 AD;letter-spacing:-.04em;margin-top:18px;display:flex;align-items:center}.tka .caret{width:2.5px;height:46px;margin-left:4px;border-radius:2px}.tkw{font:500 15px AT;margin-top:10px}.tkb{height:54px;border-radius:27px;margin-top:16px;display:flex;align-items:center;justify-content:center;font:500 17px AT}
.dtitle{font:600 19px/1.2 AD;letter-spacing:-.015em}
.dwrap{position:relative;margin-top:10px;height:300px}.canvas{position:absolute;inset:0}.dhero{position:absolute;left:20px;top:2px}.drange{position:absolute;left:20px;right:20px;bottom:6px}
.dlist{margin-top:14px}.drow{display:flex;justify-content:space-between;align-items:center;height:54px;font:500 15px AT}.ddot{display:inline-block;width:8px;height:8px;border-radius:4px}
`;
S.__css = moCss;
