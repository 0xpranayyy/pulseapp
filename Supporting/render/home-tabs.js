// Home layout previews: matches first, then Popular / New / Live / Sports / Crypto.
// Discussion only. Every match, price, colour and picture is live Polymarket data.
// DATA=<home_fetch.py output> OUT=<dir> SCALE=2 [ONLY=tops] node home-tabs.js
const fs = require('fs'), path = require('path'), { chromium } = require('playwright');
const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || '.', SCALE = Number(process.env.SCALE || 2), ONLY = process.env.ONLY || '';
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
const NOW = new Date(D.at), TZ = 'Asia/Dubai';
const DARK = { bg: '#0B0B0D', card: '#151518', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#7A7A85', rule: 'rgba(255,255,255,.08)', lilac: '#A797FF', yes: '#4ADE80', no: '#FF6B6F', cut: '#0B0B0D', glass: 'background:rgba(44,44,50,.72);backdrop-filter:blur(22px) saturate(1.6);box-shadow:inset 0 .75px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.10),0 14px 34px rgba(0,0,0,.45)', on: 'rgba(0,0,0,.36)', soft: 'rgba(255,255,255,.07)' };
const LIGHT = { bg: '#FFFFFF', card: '#F4F4F7', ink: '#0B0B0D', ink2: '#5B5B66', ink3: '#74747F', rule: 'rgba(11,11,13,.09)', lilac: '#6D4AFF', yes: '#0E7A3B', no: '#C4262B', cut: '#0B0B0D', glass: 'background:rgba(255,255,255,.72);backdrop-filter:blur(22px) saturate(1.6);box-shadow:inset 0 0 0 .75px rgba(255,255,255,.9),0 0 0 .5px rgba(11,11,13,.08),0 12px 30px rgba(11,11,13,.14)', on: 'rgba(11,11,13,.08)', soft: 'rgba(11,11,13,.05)' };
let t = DARK;

// ---------- words ----------
const pct = (p) => { const v = p * 100; return v < 1 ? '<1%' : v > 99 ? '>99%' : Math.round(v) + '%'; };
const vol = (v) => v >= 1e9 ? '$' + (v / 1e9).toFixed(1) + 'B' : v >= 1e6 ? '$' + (v / 1e6).toFixed(1) + 'M' : '$' + Math.round(v / 1e3) + 'K';
const other = (p) => { const v = p * 100; return v < 1 ? '>99%' : v > 99 ? '<1%' : 100 - Math.round(v) + '%'; };
const sideB = (g) => g.draw ? pct(g.sides[1].p) : other(g.sides[0].p);
const clock = (d) => new Date(d).toLocaleTimeString('en-US', { timeZone: TZ, hour: 'numeric', minute: '2-digit' });
const dayKey = (d) => new Date(d).toLocaleDateString('en-CA', { timeZone: TZ });
const day = (d) => { const k = dayKey(d), n = dayKey(NOW), m = dayKey(NOW.getTime() + 864e5); return k === n ? 'Tonight' : k === m ? 'Tomorrow' : new Date(d).toLocaleDateString('en-US', { timeZone: TZ, weekday: 'long' }); };
const short = (n) => n.replace(/^Team /, '').replace(' SC El Iskandary', '').replace(/ (SC|FC|SSC|Club|Athletic Club)$/, '').replace(' (UAE)', '').replace(/^(\w)\w+ (?=\w+$)/, (m, a) => m).replace('chetouane', 'Chetouane').replace('Ceramica Cleopatra', 'Cleopatra');
const last = (n) => { const w = short(n).split(' '); return w.length > 1 && n.length > 13 ? w.slice(-1)[0] : short(n); };
const LEAGUE = [['NFL', 'NFL'], ['CFB', 'College football'], ['NBA', 'NBA'], ['Boxing', 'Boxing'], ['Tennis', 'Tennis'], ['counter strike 2', 'Counter-Strike'], ['Dota 2', 'Dota 2'], ['egypt premier league', 'Egypt Premier League'], ['Hockey', 'Hockey'], ['Soccer', 'Soccer'], ['Basketball', 'Basketball']];
const league = (g) => (LEAGUE.find(([k]) => g.tags.includes(k)) || [0, 'Sports'])[1];
const isSport = (g, s) => s === 'Esports' ? g.tags.includes('Esports') : g.tags.includes(s);
// What the score line says: [big, small]
function state(g) {
  if (!g.live) return [clock(g.start).replace(' ', ' '), day(g.start)];
  const s = g.score || '';
  if (s.includes('|')) { const [, maps, bo] = s.split('|'); const m = (g.period || '').match(/(\d)\/(\d)/); return [maps.replace('-', '–'), m ? `Map ${m[1]} of ${m[2]}` : bo]; }
  if (g.tags.includes('Tennis')) { const sets = s.split(',').map((x) => x.trim().replace(/\(.*\)/, '')); return [sets[sets.length - 1].replace('-', '–'), 'Set ' + sets.length]; }
  return [s.replace('-', '–'), g.period === 'HT' ? 'Half-time' : g.elapsed ? g.elapsed + '′' : g.period || 'Live'];
}

// ---------- colour: each side's own colour, brought to one depth ----------
const lin = (c) => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4, gam = (c) => { c = Math.min(1, Math.max(0, c)); return c <= .0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - .055; };
function lch(hex) { const [r, g, b] = [1, 3, 5].map((i) => lin(parseInt(hex.slice(i, i + 2), 16) / 255)); const l = Math.cbrt(.4122 * r + .5363 * g + .0515 * b), m = Math.cbrt(.2119 * r + .6807 * g + .1074 * b), s = Math.cbrt(.0883 * r + .2817 * g + .63 * b); const L = .2105 * l + .7936 * m - .0041 * s, A = 1.978 * l - 2.4286 * m + .4506 * s, B = .0259 * l + .7828 * m - .8087 * s; return [L, Math.hypot(A, B), Math.atan2(B, A)]; }
function hex([L, C, h]) { const A = C * Math.cos(h), B = C * Math.sin(h), l = (L + .3963 * A + .2158 * B) ** 3, m = (L - .1056 * A - .0639 * B) ** 3, s = (L - .0895 * A - 1.2915 * B) ** 3; return '#' + [4.0767 * l - 3.3077 * m + .231 * s, -1.2685 * l + 2.6098 * m - .3413 * s, -.0042 * l - .7034 * m + 1.7076 * s].map((c) => Math.round(gam(c) * 255).toString(16).padStart(2, '0')).join(''); }
const SLATE = '#33333C';
function tones(g) {
  const [a, b] = g.sides.map((s) => s.color ? lch(s.color) : null);
  const deep = (c) => !c ? null : c[1] < .03 ? SLATE : hex([Math.min(.5, Math.max(.4, c[0])), Math.min(.17, Math.max(.09, c[1])), c[2]]);
  if (!a || !b) return ['#5B3FE0', SLATE];
  const gap = Math.abs(Math.atan2(Math.sin(a[2] - b[2]), Math.cos(a[2] - b[2])));
  return [deep(a), a[1] > .03 && b[1] > .03 && gap < .6 ? SLATE : deep(b)];
}
// The cut: two sides at their odds. A draw is the width of the cut itself.
function cutLayers(g, line = 6, dir = 'v') {
  const [A, B] = tones(g), p = g.sides[0].p, q = g.sides[1].p, d = g.draw || 0, sum = p + q + d;
  const a = p / sum * 100, z = q / sum * 100;
  return `<div class="abs" style="background:${t.cut}"></div>
   <div class="abs" style="background:${A};right:auto;width:calc(${a}% - ${line / 2}px)"></div>
   <div class="abs" style="background:${B};left:auto;width:calc(${z}% - ${line / 2}px)"></div>`;
}

// ---------- pictures ----------
const logo = (s, z, dark = true) => {
  if (!s.logo) return `<div style="width:${z}px;height:${z}px;border-radius:50%;background:rgba(255,255,255,.16);display:grid;place-items:center;font:600 ${z * .36}px AT;color:#fff">${short(s.name)[0]}</div>`;
  return `<img class="lg" src="${s.logo}" style="width:${z}px;height:${z}px;border-radius:${Math.round(z * .16)}px;${s.black ? 'filter:invert(1) hue-rotate(180deg)' : ''}"/>`;
};
const art = (m, z = 44, r = 11) => m.image ? `<img src="${m.image}" style="width:${z}px;height:${z}px;border-radius:${r}px;object-fit:cover;flex:none"/>` : `<div style="width:${z}px;height:${z}px;border-radius:${r}px;background:${t.soft};flex:none;display:grid;place-items:center;font:600 18px AD;color:${t.ink2}">${m.title.includes('Bitcoin') ? '₿' : m.title.includes('Ethereum') ? 'Ξ' : m.title.replace(/^(Will|What|How) /, '')[0]}</div>`;
const sv = (d, c, s = 24, w = 1.8, f = 'none') => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="${f}" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const mark = (s, ink = t.ink, hi = '#A797FF') => `<svg width="${s}" height="${s}" viewBox="0 0 100 100"><path d="M58 .7A50 50 0 1 0 58 99.3Z" fill="${ink}"/><path d="M66 2.7A50 50 0 0 1 66 97.3Z" fill="${hi}"/></svg>`;

// ---------- chrome ----------
const status = (c = t.ink) => `<div class="sb" style="color:${c}"><span>${clock(NOW).replace(/ .*/, '')}</span><i></i><span class="sbr"><svg width="18" height="12" viewBox="0 0 18 12" fill="${c}"><rect y="8" width="3" height="4" rx="1"/><rect x="5" y="5.5" width="3" height="6.5" rx="1"/><rect x="10" y="3" width="3" height="9" rx="1"/><rect x="15" width="3" height="12" rx="1"/></svg><svg width="26" height="13" viewBox="0 0 26 13"><rect x=".5" y=".5" width="22" height="12" rx="3.6" fill="none" stroke="${c}" opacity=".45"/><rect x="2" y="2" width="17" height="9" rx="2.3" fill="${c}"/><path d="M24 4.5v4c.8-.3 1.4-1.1 1.4-2s-.6-1.700-1.4-2z" fill="${c}" opacity=".5"/></svg></span></div>`;
const header = (c = t.ink, hi) => `<div class="hd"><div style="display:flex;align-items:center;gap:9px">${mark(26, c, hi)}<span style="font:600 23px AD;letter-spacing:-.03em;color:${c}">Pulse</span></div><div class="av" style="${t.glass}">${sv('<circle cx="12" cy="9" r="3.6"/><path d="M5 19.500c1.200-3.300 3.800-5 7-5s5.800 1.700 7 5"/>', c, 21)}</div></div>`;
const TABS = ['Popular', 'New', 'Live', 'Sports', 'Crypto', 'Politics', 'Economy'];
const tabs = (on, c = t) => `<div class="tb" style="border-color:${c.rule}">${TABS.map((x) => `<div class="tx" style="color:${x === on ? c.ink : c.ink3}">${x}${x === 'Live' ? `<em style="background:#FF4B50"></em>` : ''}${x === on ? `<b style="background:${c.ink}"></b>` : ''}</div>`).join('')}</div>`;
const chips = (items, on = 0) => `<div class="ch">${items.map((x, i) => `<div style="color:${i === on ? t.bg : t.ink2};background:${i === on ? t.ink : t.soft}">${x[0]}${x[1] ? `<span style="opacity:.62;margin-left:6px">${x[1]}</span>` : ''}</div>`).join('')}</div>`;
const bar = (on = 'Home') => { const it = [['Home', (c) => `<svg width="24" height="24" viewBox="0 0 100 100"><path d="M58 6A46 46 0 1 0 58 94Z" fill="${c}"/><path d="M66 8.500A46 46 0 0 1 66 91.500Z" fill="${c}" opacity=".5"/></svg>`], ['Portfolio', (c) => sv('<rect x="3.500" y="7.500" width="17" height="12" rx="2.500"/><path d="M9 7.500V6a1.500 1.500 0 011.500-1.500h3A1.500 1.500 0 0115 6v1.500M3.500 12.500h17"/>', c)], ['Live', (c) => sv('<circle cx="12" cy="12" r="1.800" fill="' + c + '"/><path d="M8.400 8.400a5 5 0 000 7.200M15.600 8.400a5 5 0 010 7.200M5.600 5.600a9 9 0 000 12.800M18.400 5.600a9 9 0 010 12.800"/>', c)], ['Activity', (c) => sv('<circle cx="12" cy="12" r="8.500"/><path d="M12 7v5H8.500"/>', c)]];
  return `<div class="br"><div class="cap" style="${t.glass}">${it.map(([n, i]) => `<div style="${n === on ? `background:${t.on}` : ''};color:${t.ink}">${i(t.ink)}<span>${n}</span></div>`).join('')}</div><div class="orb" style="${t.glass}">${sv('<circle cx="11" cy="11" r="6.500"/><path d="M16 16l4.500 4.500"/>', t.ink, 26, 2)}</div></div><div class="fade" style="background:linear-gradient(transparent,${t.bg})"></div>`; };
const phone = (body, o = {}) => `<div class="ph" style="background:${t.bg};color:${t.ink}">${body}${o.nobar ? '' : bar(o.on)}<div class="hm" style="background:${t.ink}"></div></div>`;
const head = (a, b = '', mt = 26) => `<div class="sh" style="margin-top:${mt}px"><span>${a}</span><span style="color:${t.ink3};font:500 14px AT;letter-spacing:0">${b}</span></div>`;

// ---------- match cards ----------
// The favourite's number is large; the other shrinks to stay on its own side of the cut.
const fit = (p, W, top = 46, pad = 28) => Math.round(Math.max(26, Math.min(top, (W * p - pad) / 1.95)));
const liveTag = (g, s = 14) => g.live ? `<span style="display:inline-flex;align-items:center;gap:6px"><u class="dot"></u>Live</span>` : g === D.soon[0] ? 'Most traded' : 'Up next';
function big(g, W, H, r = 28) {
  const [s1, s2] = state(g), [a, b] = g.sides;
  return `<div class="card" style="width:${W}px;height:${H}px;border-radius:${r}px">${cutLayers(g)}
    <div class="in" style="padding:18px 20px 16px">
      <div class="top"><span>${liveTag(g)}</span><span style="opacity:.8">${league(g)}</span></div>
      <div class="mid">${logo(a, 60)}<div class="sc win"><div style="font:600 ${s1.length > 5 ? 24 : 36}px/1 AD">${s1}</div><div style="font:500 13.5px AT;color:#B9B9C2;margin-top:6px">${s2}</div></div>${logo(b, 60)}</div>
      <div class="bot"><div><p>${short(a.name)}</p><h3 style="font-size:${fit(a.p, W)}px">${pct(a.p)}</h3></div>${g.draw ? `<div style="text-align:center"><p style="opacity:.8">Draw</p><h3 style="font-size:28px">${pct(g.draw)}</h3></div>` : ''}<div style="text-align:right"><p>${short(b.name)}</p><h3 style="font-size:${fit(b.p, W)}px">${sideB(g)}</h3></div></div>
    </div></div>`;
}
function small(g, W, H) {
  const [s1, s2] = state(g), [a, b] = g.sides;
  return `<div class="card" style="width:${W}px;height:${H}px;border-radius:22px">${cutLayers(g, 4)}<div class="in" style="padding:14px 14px 12px">
    <div style="font:500 13px AT">${g.live ? '<u class="dot" style="margin-right:6px"></u>' : ''}${s1}<span style="opacity:.75"> · ${g.live ? s2 : day(g.start)}</span></div>
    <div style="display:flex;justify-content:space-between;align-items:center;flex:1">${logo(a, 38)}${logo(b, 38)}</div>
    <div class="bot"><div><p style="font-size:13px">${last(a.name)}</p><h3 style="font-size:${fit(a.p, W, 27, 20)}px">${pct(a.p)}</h3></div><div style="text-align:right"><p style="font-size:13px">${last(b.name)}</p><h3 style="font-size:${fit(b.p, W, 27, 20) > 26 ? 27 : 20}px">${sideB(g)}</h3></div></div></div></div>`;
}
function strip(g, o = {}) {
  const [s1, s2] = state(g), [a, b] = g.sides, H = o.h || 68;
  return `<div class="card" style="width:${o.w || 353}px;height:${H}px;border-radius:${o.r || 18}px;margin-top:${o.mt ?? 8}px">${cutLayers(g, 4)}<div class="st">
    <div class="sd"><p>${last(a.name)}</p><b>${pct(a.p)}</b></div>${logo(a, 27)}
    <div class="sm" style="${H < 60 ? 'padding:5px 8px' : ''}"><b>${s1}</b><span>${g.live ? s2 : (o.sub || league(g).replace('College football', 'College'))}</span></div>
    ${logo(b, 27)}<div class="sd" style="text-align:right"><p>${last(b.name)}</p><b>${sideB(g)}</b></div></div></div>`;
}

// ---------- market rows and cards ----------
const lead = (m) => m.rows[0];
const tidy = (s) => s.replace(' ___ ', ' ').replace(/ by\.\.\.\?/, '?').replace('continues through...?', 'continues?').replace(/, 20\d\d\?/, '?');
const row = (m, i, sub) => { const l = lead(m), d = Math.round(l.d * 100); return `<div class="rw" style="border-color:${i ? t.rule : 'transparent'}">${art(m)}<div style="flex:1;min-width:0"><div class="rt">${tidy(m.title)}</div><div class="rs" style="color:${t.ink3}">${sub || vol(m.v24) + ' today'}</div></div><div style="text-align:right;flex:none;max-width:122px"><div style="font:600 20px AD">${pct(l.p)}</div><div class="rs" style="color:${t.ink3};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${m.n === 1 ? (d ? `<span style="color:${d > 0 ? t.yes : t.no}">${d > 0 ? '+' : '−'}${Math.abs(d)} pts</span>` : 'Yes') : l.label.replace(/(\d\d),000$/, '$1K').replace(' bps increase', ' bps up').replace(/, 20\d\d$/, '')}</div></div></div>`; };
// A Yes/No market is the Pulse mark at card size: lilac to the chance of Yes.
function question(m, W, H, sub) {
  const p = lead(m).p, body = (c) => `<div class="in" style="padding:20px;color:${c}"><div style="display:flex;justify-content:space-between;font:500 14px AT"><span>${sub}</span><span>${vol(m.vol)} traded</span></div>
    <div style="margin-top:18px;display:flex;gap:14px;align-items:flex-start">${art(m, 56, 14)}<div style="font:600 24px/1.18 AD;letter-spacing:-.02em;text-wrap:balance">${tidy(m.title)}</div></div>
    <div class="bot"><div><p>Yes</p><h3>${pct(p)}</h3></div><div style="text-align:right"><p>No</p><h3 style="font-size:${fit(1 - p, W)}px">${other(p)}</h3></div></div></div>`;
  const x = (p * 100).toFixed(1);
  return `<div class="card" style="width:${W}px;height:${H}px;border-radius:28px;background:#26262D"><div class="abs" style="background:#A797FF;right:auto;width:${x}%"></div>
    <div class="abs">${body('#F4F4F6')}</div><div class="abs" style="clip-path:inset(0 ${(100 - x).toFixed(1)}% 0 0)">${body('#0B0B0D')}</div><div class="abs" style="left:calc(${x}% - 3px);right:auto;width:6px;background:${t.cut}"></div></div>`;
}
function ladder(m, W) {
  const n = (r) => Number(r.label.replace(/[^\d]/g, '')), up = m.rows.filter((r) => r.label.startsWith('↑')).sort((a, b) => n(a) - n(b)).filter((r) => r.p < .985 && r.p > .02).slice(0, 3).reverse(), dn = m.rows.filter((r) => r.label.startsWith('↓')).sort((a, b) => n(b) - n(a)).filter((r) => r.p < .985 && r.p > .02).slice(0, 2);
  const line = (r) => `<div style="position:relative;height:40px;display:flex;align-items:center;justify-content:space-between;padding:0 14px;border-radius:11px;overflow:hidden;background:${t.soft};margin-top:6px"><div class="abs" style="right:auto;width:${Math.max(2, r.p * 100)}%;background:${t === DARK ? 'rgba(167,151,255,.26)' : 'rgba(109,74,255,.16)'}"></div><span style="position:relative;font:500 16px AT">${r.label.startsWith('↑') ? 'Rises to' : 'Falls to'} $${r.label.slice(2)}</span><span style="position:relative;font:600 17px AD">${pct(r.p)}</span></div>`;
  return `<div style="width:${W}px;margin:0 20px">${[...up, ...dn].map(line).join('')}</div>`;
}

// ---------- picks ----------
const L = D.live, U = D.soon, by = (n) => [...L, ...U].find((g) => g.title.includes(n));
const open = (m) => { const l = lead(m); return !/___|above|# tweets|Jesus|Santa/.test(m.title) && l.p < .97 && l.p > .05; };
const once = (list, k) => { const s = new Set(); return list.filter((m) => { const x = k(m); if (x && s.has(x)) return false; s.add(x); return true; }); };
const POP = once(D.popular.filter(open), (m) => (m.title.match(/Bitcoin|Ethereum|2028/) || [])[0]);
const NEW = D.new.filter(open);
const fresh = (m) => { const h = Math.floor((NOW - new Date(m.start)) / 36e5); return h < 24 ? `Added ${h}h ago` : `Added ${Math.floor(h / 24) === 1 ? 'yesterday' : Math.floor(h / 24) + ' days ago'}`; };
const main = L.find((g) => g.sides.every((s) => s.p > .08) && g.tags.includes('Esports') && g.sides[0].logo && g.sides[1].logo) || L[0];
const fight = U[0], nfl = U.find((g) => g.tags.includes('NFL')), soc = L.find((g) => g.draw);
const UD = D.updown.filter((m) => /AM-|PM-/.test(m.title) && new Date(m.end) > NOW && lead(m).p > .12 && lead(m).p < .88);
const btc = UD.find((m) => m.title.startsWith('Bitcoin')) || D.updown.find((m) => m.title.startsWith('Bitcoin'));
const rail = (cards) => `<div style="display:flex;gap:10px;padding-left:20px">${cards.join('')}</div>`;
const span = (m) => { const x = m.title.match(/(\d+):(\d+)[AP]M-(\d+):(\d+)/); return x ? ((x[3] % 12) * 60 + +x[4] - (x[1] % 12) * 60 - x[2] + 720) % 720 : 15; };
const updown = (m, W, H) => { const p = lead(m).p, from = new Date(m.end) - span(m) * 6e4, on = from <= NOW, mins = Math.max(1, Math.round(((on ? new Date(m.end) : from) - NOW) / 6e4)), hm = (d) => clock(d).replace(/ .M/, ''); return `<div class="card" style="width:${W}px;height:${H}px;border-radius:28px;background:${t.cut}"><div class="abs" style="right:auto;width:calc(${p * 100}% - 3px);background:#137A40"></div><div class="abs" style="left:auto;width:calc(${100 - p * 100}% - 3px);background:#B02A30"></div><div class="in" style="padding:18px 20px 16px"><div class="top"><span>${m.title.split(' ')[0]}, up or down</span><span>${hm(from)}–${clock(m.end)}</span></div><div style="flex:1;display:grid;place-items:center"><div class="sc win"><div style="font:600 28px/1 AD">${mins} min</div><div style="font:500 13.5px AT;color:#B9B9C2;margin-top:6px">${on ? 'left to trade' : 'until it starts'}</div></div></div><div class="bot"><div><p>Up</p><h3>${pct(p)}</h3></div><div style="text-align:right"><p>Down</p><h3 style="font-size:${fit(1 - p, W)}px">${other(p)}</h3></div></div></div></div>`; };

// ---------- screens ----------
const S = {};
S.a = () => phone(`${status()}${header()}${tabs('Popular')}<div style="margin-top:16px">${rail([big(main, 334, 264), big(fight, 334, 264)])}</div>${head('Most traded today', 'See all')}<div class="ls">${POP.slice(0, 5).map((m, i) => row(m, i)).join('')}</div>`);
S.b = () => phone(`${status()}${header()}${tabs('Popular')}<div style="margin:16px 20px 0">${big(main, 353, 216)}<div style="display:flex;gap:9px;margin-top:9px">${small(fight, 172, 146)}${small(nfl, 172, 146)}</div></div>${head('Most traded today', 'See all', 22)}<div class="ls">${POP.slice(0, 4).map((m, i) => row(m, i)).join('')}</div>`);
S.c = () => { const g = fight, [a, b] = g.sides, H = 424, days = [g, ...U.filter((x) => x !== g).slice(0, 4)].sort((x, y) => new Date(x.start) - new Date(y.start)); return phone(`<div style="position:absolute;inset:0 0 auto;height:${H}px;overflow:hidden;border-radius:0 0 34px 34px">${cutLayers(g, 8)}<div class="abs" style="background:linear-gradient(rgba(0,0,0,.26),transparent 24%)"></div></div>
  <div style="position:relative;height:${H}px;color:#fff;display:flex;flex-direction:column">${status('#fff')}${header('#fff', '#fff')}
    <div class="mid" style="padding:10px 20px 0;align-items:flex-end">${logo(a, 132)}<div class="sc win" style="align-self:center;margin:0 -30px;z-index:1"><div style="font:600 24px/1 AD">${clock(g.start)}</div><div style="font:500 13.5px AT;color:#B9B9C2;margin-top:6px">${league(g)}</div></div>${logo(b, 132)}</div>
    <div class="bot" style="padding:14px 20px 20px;margin:0"><div><p style="font-size:18px">${short(a.name)}</p><h3 style="font-size:64px">${pct(a.p)}</h3></div><div style="text-align:right"><p style="font-size:18px">${short(b.name)}</p><h3 style="font-size:${fit(b.p, 393, 64)}px">${sideB(g)}</h3></div></div></div>
  ${chips([[`<u class="dot" style="background:#FF4B50;box-shadow:none;margin-right:7px"></u>${L.length} live`], ...days.map((x) => [clock(x.start)])], 1 + days.indexOf(g)).replace('class="ch"', 'class="ch" id="x"')}${tabs('Popular')}<div class="ls" style="margin-top:4px">${POP.slice(0, 5).map((m, i) => row(m, i)).join('')}</div>`); };
S.new = () => { const q = NEW.find((m) => m.n === 1 && lead(m).p > .2 && lead(m).p < .85) || NEW[0]; return phone(`${status()}${header()}${tabs('New')}<div style="margin-top:16px">${rail([question(q, 353, 264, fresh(q))])}</div>${head('New this week', 'Newest first')}<div class="ls">${NEW.filter((m) => m !== q).sort((a, b) => new Date(b.start) - new Date(a.start)).slice(0, 5).map((m, i) => row(m, i, fresh(m))).join('')}</div>`); };
S.live = () => { const c = (s) => L.filter((g) => isSport(g, s)).length, rest = L.filter((g) => g !== main); return phone(`${status()}${header()}${tabs('Live')}${chips([['All', L.length], ['Tennis', c('Tennis')], ['Esports', c('Esports')], ['Soccer', c('Soccer')]])}<div style="margin:14px 20px 0">${big(main, 353, 232)}${rest.slice(0, 6).map((g) => strip(g)).join('')}</div>`); };
S.sports = () => { const big3 = U.filter((g) => ['NFL', 'NBA'].some((x) => g.tags.includes(x))), key = (g) => dayKey(g.start), tn = U.filter((g) => key(g) === dayKey(NOW)).slice(0, 2), tm = big3.filter((g) => key(g) === dayKey(NOW.getTime() + 864e5)).sort((a, b) => new Date(a.start) - new Date(b.start)); return phone(`${status()}${header()}${tabs('Sports')}${chips([['All sports'], ['NFL'], ['NBA'], ['Soccer'], ['Boxing'], ['Tennis']])}${head('Tonight', '', 18)}<div style="margin:0 20px">${tn.map((g) => strip(g, { h: 76 })).join('')}</div>${head('Tomorrow', tm.length + ' big games', 22)}<div style="margin:0 20px">${tm.slice(0, 6).map((g) => strip(g)).join('')}</div>`); };
S.crypto = () => { const m = D.crypto.find((x) => x.title.includes('Bitcoin hit in December')) || D.crypto[0]; return phone(`${status()}${header()}${tabs('Crypto')}<div style="margin-top:16px">${rail([updown(btc, 334, 216), UD[1] ? updown(UD.find((x) => !x.title.startsWith('Bitcoin')) || UD[1], 334, 216) : ''])}</div>${head('Bitcoin in December', vol(m.v24) + ' today')}${ladder(m, 353)}${head('More crypto', 'See all', 22)}<div class="ls">${once(D.crypto.filter((x) => open(x) && x !== m && !x.title.includes('Bitcoin hit')), (x) => (x.title.match(/Ethereum|XRP/) || [])[0]).slice(0, 3).map((x, i) => row(x, i)).join('')}</div>`); };
S.scrolled = () => phone(`${status()}${tabs('Popular').replace('class="tb"', 'class="tb" style2')}<div style="margin:10px 20px 0">${strip(main, { h: 52, r: 16, mt: 0 })}</div><div class="ls" style="margin-top:8px">${POP.slice(2, 8).map((m, i) => row(m, i)).join('')}</div>${head('New this week', 'See all')}<div class="ls">${NEW.slice(0, 3).map((m, i) => row(m, i, fresh(m))).join('')}</div>`);
S.quietday = () => phone(`${status()}${header()}${tabs('Popular').replace(/<em.*?<\/em>/, '')}<div style="margin-top:16px">${rail([big(nfl, 334, 264), big(U.find((g) => g.tags.includes('NBA')), 334, 264)])}</div>${head('Most traded today', 'See all')}<div class="ls">${POP.slice(0, 5).map((m, i) => row(m, i)).join('')}</div>`);
S.draw = () => phone(`${status()}${header()}${tabs('Popular')}<div style="margin-top:16px">${rail([big(soc || main, 334, 264), big(fight, 334, 264)])}</div>${head('Most traded today', 'See all')}<div class="ls">${POP.slice(0, 5).map((m, i) => row(m, i)).join('')}</div>`);

const css = `${['Regular:400', 'Medium:500', 'SemiBold:600'].map((x) => { const [n, w] = x.split(':'); return `@font-face{font-family:AT;font-weight:${w};src:url(${font(`AlloText-${n}.woff2`)})}`; }).join('')}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}u,em,b,i{text-decoration:none;font-style:normal;font-weight:inherit}body{background:#1C1C20;font-family:AT;-webkit-font-smoothing:antialiased;padding:72px 80px 80px;width:max-content;color:#F4F4F6}
h1{font:600 46px/1.05 AD;letter-spacing:-.03em}.lede{font:400 19px/1.5 AT;color:#A3A3AD;margin-top:14px;max-width:900px}.gr{display:flex;gap:56px;margin-top:48px}.cp{width:393px;margin-top:22px}.cp h2{font:600 22px AD;letter-spacing:-.02em}.cp p{font:400 16px/1.5 AT;color:#A3A3AD;margin-top:8px}
.ph{position:relative;width:393px;height:852px;border-radius:54px;overflow:hidden;box-shadow:0 0 0 1px rgba(255,255,255,.12),0 40px 80px rgba(0,0,0,.4)}.sb{height:54px;padding:18px 30px 0 44px;display:flex;justify-content:space-between;font:600 17px AT;position:relative}.sb i{position:absolute;left:50%;top:12px;margin-left:-62px;width:124px;height:36px;border-radius:20px;background:#000}.sbr{display:flex;gap:7px;align-items:center;height:20px}
.hd{display:flex;justify-content:space-between;align-items:center;padding:8px 20px 0;height:52px}.av{width:42px;height:42px;border-radius:50%;display:grid;place-items:center}
.tb{display:flex;gap:24px;padding:10px 20px 0;height:46px;border-bottom:1px solid;overflow:hidden}.tx{font:500 17px AT;position:relative;white-space:nowrap;display:flex;align-items:flex-start;padding-top:3px}.tx b{position:absolute;left:0;right:0;bottom:0;height:2.5px;border-radius:2px}.tx em{width:6px;height:6px;border-radius:50%;margin:3px 0 0 3px}
.ch{display:flex;gap:8px;padding:14px 20px 0;overflow:hidden}.ch div{font:500 15px AT;height:36px;padding:0 15px;border-radius:18px;display:flex;align-items:center;white-space:nowrap;flex:none}
.card{position:relative;overflow:hidden;flex:none;color:#fff}.abs{position:absolute;inset:0}.in{position:relative;height:100%;display:flex;flex-direction:column}.top{display:flex;justify-content:space-between;font:500 14px AT}.mid{flex:1;display:flex;justify-content:space-between;align-items:center}.sc{text-align:center;letter-spacing:-.02em}.win{background:#0B0B0D;border-radius:22px;padding:15px 16px 13px;min-width:104px}.lg{object-fit:contain;flex:none}
.bot{display:flex;justify-content:space-between;align-items:flex-end;margin-top:auto}.bot p{font:500 16px AT;white-space:nowrap}.bot h3{font:600 44px/1 AD;letter-spacing:-.035em;margin-top:4px}.dot{display:inline-block;width:7px;height:7px;border-radius:50%;background:#fff;box-shadow:0 0 0 3px rgba(255,255,255,.28)}
.st{position:relative;height:100%;display:flex;align-items:center;gap:7px;padding:0 13px}.sd{flex:1;min-width:0}.sd p{font:500 14px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.sd b{font:600 19px/1.1 AD}.sm{flex:none;text-align:center;min-width:82px;background:#0B0B0D;border-radius:13px;padding:8px 6px}.sm b{font:600 17px/1.1 AD;display:block;white-space:nowrap}.sm span{font:500 12px AT;color:#B9B9C2;white-space:nowrap}
.sh{display:flex;justify-content:space-between;align-items:baseline;padding:0 20px;font:600 21px AD;letter-spacing:-.02em}.ls{padding:0 20px;margin-top:4px}.rw{display:flex;gap:13px;align-items:center;padding:12px 0;border-top:1px solid}.rt{font:500 16px/1.25 AT;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}.rs{font:500 13.5px AT;margin-top:3px}
.br{position:absolute;left:20px;right:20px;bottom:24px;height:62px;display:flex;justify-content:space-between;z-index:3}.cap{display:flex;padding:4px;border-radius:31px;width:282px}.cap div{flex:1;border-radius:27px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;font:500 10.500px AT}.orb{width:62px;height:62px;border-radius:50%;display:grid;place-items:center}.fade{position:absolute;left:0;right:0;bottom:0;height:120px;z-index:2;pointer-events:none}.hm{position:absolute;left:50%;margin-left:-70px;bottom:8px;width:140px;height:5px;border-radius:3px;z-index:4}
.tl{display:flex;gap:20px;padding:18px 20px 14px;font:500 14px AT;overflow:hidden}.tl div{white-space:nowrap;opacity:.72;position:relative;display:flex;align-items:center;gap:7px}.tl .on{opacity:1}.tl .on i{position:absolute;left:0;right:0;bottom:-7px;height:2.500px;border-radius:2px;background:#fff}`;

const at = `${clock(NOW)} UAE time, ${NOW.toLocaleDateString('en-US', { timeZone: TZ, month: 'long', day: 'numeric' })}`;
const BOARDS = {
  tops: ['Three ways to open Home with matches', `Real matches and prices at ${at}. Each side is painted in its own team colour, and the cut sits exactly at the odds, like the Pulse mark.`, [
    ['a', 'A · Card row', 'One big match at a time, and the next one peeks in. Swipe to move. Popular markets stay in view below.'],
    ['b', 'B · Match board', 'One live match and the next two big ones, seen together without swiping.'],
    ['c', 'C · Stage', 'The match fills the whole top of the screen. The times under it are the next big matches; tap one to jump.']]],
  tabs: ['The same Home, tab by tab', `Shown with card row A. The cards on top change with the tab. ${at}.`, [
    ['new', 'New', 'The most traded new question on top, then everything added this week, newest first.'],
    ['live', 'Live', 'Every match in play. Pick a sport to narrow it.'],
    ['sports', 'Sports', 'What’s on tonight and tomorrow, by sport, with your local time.'],
    ['crypto', 'Crypto', 'The short up-or-down call on top, then where Bitcoin could go, then the rest.']]],
  details: ['How it behaves', `Card row A in the moments that usually break a design. ${at}.`, [
    ['draw', 'A match that can end level', 'The dark band in the middle is the chance of a draw.'],
    ['scrolled', 'Scrolling down', 'The big card folds into one slim line, so a live score stays in sight.'],
    ['quietday', 'Nothing live', 'The next big matches take the top, with their start time.'],
    ['light', 'Light mode', 'The same cards on white.']]],
};
S.light = () => { t = LIGHT; const h = S.a(); t = DARK; return h; };

(async () => {
  const b = await chromium.launch();
  await Promise.all(Object.entries(BOARDS).filter(([k]) => !ONLY || ONLY.split(',').includes(k)).map(async ([k, [h, l, items]]) => {
    const html = `<!doctype html><meta charset="utf-8"><style>${css}</style><h1>${h}</h1><p class="lede">${l}</p><div class="gr">${items.map(([s, n, d]) => `<div>${S[s]()}<div class="cp"><h2>${n}</h2><p>${d}</p></div></div>`).join('')}</div>`;
    const p = await b.newPage({ viewport: { width: 1200, height: 900 }, deviceScaleFactor: SCALE });
    await p.setContent(html, { waitUntil: 'load' }); await p.evaluate(() => document.fonts.ready);
    const box = await p.evaluate(() => ({ w: document.body.offsetWidth, h: document.body.offsetHeight }));
    await p.setViewportSize({ width: box.w, height: box.h }); await p.screenshot({ path: path.join(OUT, `home-${k}.png`) }); console.log(k, box.w, box.h);
  }));
  await b.close();
})();
