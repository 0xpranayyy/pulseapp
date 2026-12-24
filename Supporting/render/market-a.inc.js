// ---------- Option A, refined: the picture's own palette, dark and light ----------
// palette.json comes from the market pictures (OKLab k-means, toned per mode);
// more.json holds three more live markets. Both sit next to data.json.
const DDIR = path.dirname(process.env.DATA);
const MORE = JSON.parse(fs.readFileSync(path.join(DDIR, 'more.json'), 'utf8'));
const PAL = JSON.parse(fs.readFileSync(path.join(DDIR, 'palette.json'), 'utf8'));

const TH = {
  dark: {
    bg: '#0B0B0D', rgb: '11,11,13', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#8A8A94', rule: 'rgba(255,255,255,.08)',
    line: '#A797FF', onLine: '#16131F', yes: '#4ADE80', no: '#FF6B6F', yesTint: 'rgba(74,222,128,.14)', noTint: 'rgba(255,107,111,.13)',
    yesEdge: 'rgba(74,222,128,.28)', noEdge: 'rgba(255,107,111,.26)', track: 'rgba(255,255,255,.07)',
    glass: 'background:rgba(255,255,255,.09);box-shadow:inset 0 .5px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.08)',
    dock: 'background:rgba(28,28,32,.62);backdrop-filter:blur(30px) saturate(1.8);box-shadow:inset 0 .5px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.08),0 16px 36px rgba(0,0,0,.45)',
    chart: { grid: 'rgba(255,255,255,.08)', label: '#8A8A94', ring: '#0B0B0D', field: 'rgba(255,255,255,.2)', cursor: 'rgba(255,255,255,.4)' },
    art: '0 8px 20px rgba(0,0,0,.4),0 0 0 .5px rgba(255,255,255,.14)', fill: .26,
  },
  light: {
    bg: '#FFFFFF', rgb: '255,255,255', ink: '#111113', ink2: '#5C5C64', ink3: '#6B6B74', rule: 'rgba(17,17,19,.08)',
    line: '#6D4AFF', onLine: '#FFFFFF', yes: '#15803D', no: '#BE2A30', yesTint: '#E3F3E8', noTint: '#FBE7E6',
    yesEdge: 'rgba(21,128,61,.18)', noEdge: 'rgba(190,42,48,.16)', track: 'rgba(17,17,19,.06)',
    glass: 'background:rgba(255,255,255,.62);backdrop-filter:blur(20px);box-shadow:inset 0 .5px 0 rgba(255,255,255,.9),0 0 0 .5px rgba(17,17,19,.08),0 2px 8px rgba(17,17,19,.06)',
    dock: 'background:rgba(255,255,255,.72);backdrop-filter:blur(30px) saturate(1.8);box-shadow:inset 0 .5px 0 rgba(255,255,255,.95),0 0 0 .5px rgba(17,17,19,.08),0 16px 36px rgba(17,17,19,.12)',
    chart: { grid: 'rgba(17,17,19,.08)', label: '#6B6B74', ring: '#FFFFFF', field: 'rgba(17,17,19,.18)', cursor: 'rgba(17,17,19,.3)' },
    art: '0 8px 20px rgba(17,17,19,.14),0 0 0 .5px rgba(17,17,19,.08)', fill: .16,
  },
};

// The glow: each colour sits where it sits in the picture, sized by how much
// of the picture it fills, then the page fades in underneath.
function meshGlow(pal, mode, h = 440) {
  const th = TH[mode], sw = pal.swatches;
  const blobs = sw.map((s, i) => {
    const c = mode === 'dark' ? s.dark : s.light;
    const rx = 44 + s.w * 64, ry = 30 + s.w * 44;
    return `radial-gradient(${rx}% ${ry}% at ${8 + s.x * 84}% ${10 + s.y * 46}%, ${c} 0%, ${c}${i ? 'D9' : 'F2'} 28%, ${c}00 100%)`;
  }).reverse().join(',');
  const base = mode === 'dark' ? (sw[0].dark + '66') : (sw[0].light + '80');
  return `<div class="mesh" style="height:${h}px">
    <div style="position:absolute;inset:-40px;background:${blobs},linear-gradient(180deg,${base},${base});filter:blur(26px) saturate(${mode === 'dark' ? 1.08 : 1.02})"></div>
    <div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(${th.rgb},${mode === 'dark' ? .16 : 0}) 0%,rgba(${th.rgb},0) 22%,rgba(${th.rgb},${mode === 'dark' ? .18 : .1}) 48%,rgba(${th.rgb},.78) 78%,${th.bg} 100%)"></div>
    <div class="grain"></div></div>`;
}

const AM = (() => {
  const short = (d) => et(d, { month: 'short', day: 'numeric' });
  const days = (d) => Math.max(1, Math.round((new Date(d) - FETCHED) / 864e5));
  const wk = (h) => Math.round((h[h.length - 1] - h[0]) * 100);
  return {
    cease: { pal: PAL.cease, img: B.image, kicker: 'Geopolitics', title: BT, p: B.p, cap: 'chance', hist: B.hist, yes: Math.round(B.ask * 100) + '¢', no: Math.round((1 - B.bid) * 100) + '¢', vol: B.volume, end: B.end, rule: 'No US military action against Iran by Jan 15.' },
    fed: { pal: PAL.fed, img: M.image, kicker: 'Economy · 5 outcomes', title: 'Fed decision in January?', p: leadO.p, cap: leadO.label, hist: leadO.hist, yes: cents(leadO.p), no: cents(1 - leadO.p), vol: M.volume, end: M.end, rule: 'The Fed raises rates by 25 bps at its January meeting.' },
    btc: { pal: PAL.btc, img: MORE.btc.image, kicker: 'Crypto', title: 'Will Bitcoin dip to $40,000 by December 31?', p: MORE.btc.p, cap: 'chance', hist: MORE.btc.hist, yes: cents(MORE.btc.ask), no: cents(1 - MORE.btc.bid), vol: MORE.btc.volume, end: MORE.btc.end, rule: 'Bitcoin trades at $40,000 or lower on Binance before Jan 1.' },
    ai: { pal: PAL.ai, img: MORE.ai.image, kicker: 'Tech', title: 'Will OpenAI have the best AI model at the end of 2026?', p: MORE.ai.p, cap: 'chance', hist: MORE.ai.hist, yes: cents(MORE.ai.ask), no: cents(1 - MORE.ai.bid), vol: MORE.ai.volume, end: MORE.ai.end, rule: 'OpenAI tops the LMArena text leaderboard on Dec 31.' },
    short, days, wk,
  };
})();

const nav2 = (th) => `<div class="nav"><div class="cb" style="${th.glass}">${I.back(th.ink)}</div><div style="display:flex;gap:10px"><div class="cb" style="${th.glass}">${I.star(th.ink)}</div><div class="cb" style="${th.glass}">${I.share(th.ink)}</div></div></div>`;
const range2 = (th, on = '1W') => `<div class="mor" style="background:${th.track}">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div style="${r === on ? `background:${th.line};color:${th.onLine};box-shadow:0 2px 8px ${th.line}40` : `color:${th.ink2}`}">${r}</div>`).join('')}</div>`;
const dock2 = (th, yes, no) => `<div class="modock" style="${th.dock}">
  <div class="mob" style="background:${th.yesTint};box-shadow:inset 0 0 0 .5px ${th.yesEdge}"><span style="color:${th.yes}">Buy Yes</span><b style="color:${th.ink}">${yes}</b></div>
  <div class="mob" style="background:${th.noTint};box-shadow:inset 0 0 0 .5px ${th.noEdge}"><span style="color:${th.no}">Buy No</span><b style="color:${th.ink}">${no}</b></div></div>`;

function pageA(key, mode) {
  const m = AM[key], th = TH[mode], w = AM.wk(m.hist), up = w > 0;
  const wTone = w === 0 ? th.ink2 : up ? th.yes : th.no, wTint = w === 0 ? th.track : up ? th.yesTint : th.noTint;
  const sb = statusBar(th.ink);
  return `<div class="ph" style="background:${th.bg}">${meshGlow(m.pal, mode)}${sb}${nav2(th)}
    <div class="m20 mohd"><img src="${m.img}" class="moart" style="box-shadow:${th.art}"/><div><div class="mok" style="color:${th.ink}">${m.kicker}</div><div class="mos" style="color:${th.ink2}">${vol(m.vol)} traded · ends ${AM.short(m.end)}</div></div></div>
    <div class="m20 title" style="color:${th.ink};margin-top:16px">${m.title}</div>
    <div class="m20 herorow" style="margin-top:18px"><div class="hero" style="color:${th.ink}">${pct(m.p).replace('%', '')}<span class="hpc" style="color:${th.ink2}">%</span></div><div style="min-width:0"><div class="cap" style="color:${th.ink2};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${m.cap}</div><div class="mochip" style="color:${wTone};background:${wTint}">${signed(w)} this week</div></div></div>
    <div style="margin:18px 20px 0">${pchart(350, 150, m.hist, { labels: true, labelPad: 34, pr: 38, color: th.line, th: th.chart, fillTop: th.fill })}</div>
    <div class="m20" style="margin-top:14px">${range2(th)}</div>
    <div class="m20 morule" style="border-top:1px solid ${th.rule}"><div style="flex:1;min-width:0"><div class="fl" style="color:${th.ink3}">Resolves Yes if</div><div class="rtx" style="color:${th.ink2}">${m.rule}</div></div>${I.chev(th.ink3)}</div>
    ${dock2(th, m.yes, m.no)}<div class="hb" style="background:${th.ink}"></div></div>`;
}
// The palette card above each column: the picture, the colours found in it,
// and the two tones the page uses.
function palCard(key) {
  const m = AM[key], sw = m.pal.swatches;
  const row = (label, k) => `<div class="pcrow"><span>${label}</span><div class="pcsw">${sw.map((s) => `<div><i style="background:${s[k]}"></i><em>${s[k]}</em></div>`).join('')}</div></div>`;
  return `<div class="pcard"><img src="${m.img}" class="pcimg"/>${row('Picture', 'hex')}${row('Dark', 'dark')}${row('Light', 'light')}</div>`;
}
for (const k of ['cease', 'fed', 'btc', 'ai']) {
  S['pal_' + k] = () => palCard(k);
  S['ad_' + k] = () => pageA(k, 'dark');
  S['al_' + k] = () => pageA(k, 'light');
}
S.__css += `
.mesh{position:absolute;left:0;right:0;top:0;overflow:hidden;z-index:-1}
.grain{position:absolute;inset:0;opacity:.05;mix-blend-mode:overlay;background-image:url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='120' height='120'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.9' numOctaves='2'/></filter><rect width='120' height='120' filter='url(%23n)'/></svg>")}
.pcard{width:390px;border-radius:28px;background:#1C1C20;padding:12px 12px 16px;box-shadow:inset 0 0 0 .5px rgba(255,255,255,.08)}
.pcimg{width:100%;height:170px;object-fit:cover;border-radius:18px;display:block}
.pcrow{display:flex;align-items:center;gap:12px;margin-top:12px;padding:0 4px}.pcrow>span{width:52px;font:500 13px AT;color:#8A8A94}
.pcsw{display:flex;gap:8px;flex:1}.pcsw>div{flex:1;display:flex;align-items:center;gap:8px}.pcsw i{width:26px;height:26px;border-radius:13px;flex:none;box-shadow:inset 0 0 0 .5px rgba(255,255,255,.18)}.pcsw em{font:500 11px AT;font-style:normal;color:#A3A3AD;letter-spacing:.02em}
`;
