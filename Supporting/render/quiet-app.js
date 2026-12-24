// The whole app in the quiet style: every screen, plus empty, loading and error states.
// Mockups for discussion only, drawn from live Polymarket data.
// DATA=<data.json> OUT=<dir> SCALE=2 [ONLY=browse] node quiet-app.js
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || '.';
const SCALE = Number(process.env.SCALE || 2);
const ONLY = process.env.ONLY || '';
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');

// ---------- tokens ----------
const t = {
  bg: '#0B0B0D', raised: '#151518', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#6E6E78', ink4: '#3A3A41',
  rule: 'rgba(255,255,255,.07)', lilac: '#A797FF', yes: '#4ADE80', no: '#FF6B6F', ghost: 'rgba(255,255,255,.16)',
  glass: 'background:rgba(255,255,255,.07);box-shadow:inset 0 .5px 0 rgba(255,255,255,.18),inset 0 0 0 .5px rgba(255,255,255,.06)',
  bar: 'background:rgba(28,28,32,.74);box-shadow:inset 0 .5px 0 rgba(255,255,255,.14),inset 0 0 0 .5px rgba(255,255,255,.06),0 20px 40px rgba(0,0,0,.5)',
  yesBtn: 'background:rgba(74,222,128,.13);color:#4ADE80', noBtn: 'background:rgba(255,107,111,.12);color:#FF6B6F',
  seg: 'rgba(255,255,255,.08)',
};
const pct = (p) => { const v = p * 100; return v < 1 ? '<1%' : v > 99 ? '>99%' : Math.round(v) + '%'; };
const cents = (p) => { const v = p * 100; return v < 1 ? '<1¢' : (v < 10 && v % 1 ? v.toFixed(1) : Math.round(v)) + '¢'; };
const usd = (v, dp = 2) => '$' + v.toLocaleString('en-US', { minimumFractionDigits: dp, maximumFractionDigits: dp });
const vol = (v) => v >= 1e9 ? '$' + (v / 1e9).toFixed(1) + 'B' : v >= 1e6 ? '$' + (v / 1e6).toFixed(1) + 'M' : '$' + Math.round(v / 1e3) + 'K';
const pts = (d) => { const v = Math.round(d * 100); return v === 0 ? '' : `<span style="color:${v > 0 ? t.yes : t.no}">${v > 0 ? '+' : '−'}${Math.abs(v)}</span>`; };
const team = (s) => s.replace(/^(AS|GS|FC|AC)\s+/, '').replace(' Thessaloníkis', '').replace(' Vólou', ' Vólou');

// ---------- icons (one stroke family, 1.8) ----------
const sv = (c, d, s = 20, w = 1.8) => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const I = {
  back: (c) => sv(c, '<path d="M15 5l-7 7 7 7"/>', 20, 2.1),
  close: (c) => sv(c, '<path d="M6 6l12 12M18 6L6 18"/>', 18, 2),
  star: (c) => sv(c, '<path d="M12 3.6l2.6 5.3 5.8.8-4.2 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.2-4.1 5.8-.8z"/>', 19),
  share: (c) => sv(c, '<path d="M12 15V3.5M7.5 8L12 3.5 16.5 8M5 12.5v6A1.5 1.5 0 006.5 20h11a1.5 1.5 0 001.5-1.5v-6"/>', 19),
  chev: (c) => sv(c, '<path d="M9 5l7 7-7 7"/>', 14, 2.2),
  home: (c) => sv(c, '<path d="M4 10.5L12 4l8 6.5V19a1 1 0 01-1 1h-4.5v-5.5h-5V20H5a1 1 0 01-1-1z"/>', 22),
  live: (c) => sv(c, '<path d="M3 12h4l2.5-6 5 12 2.5-6h4"/>', 22),
  pie: (c) => sv(c, '<circle cx="12" cy="12" r="8"/><path d="M12 4v8l5.7 5.7"/>', 22),
  list: (c) => sv(c, '<path d="M8 7h12M8 12h12M8 17h12M4 7h.01M4 12h.01M4 17h.01"/>', 22),
  search: (c, s = 22) => sv(c, '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>', s),
  wifiOff: (c) => sv(c, '<path d="M3 3l18 18M8.5 16.5a5 5 0 017 0M5 12.5a10 10 0 015.2-2.7M19 12.5a10 10 0 00-2.4-1.7M2 8.8a15 15 0 014.6-2.6M22 8.8A15 15 0 0011.5 5"/><path d="M12 20h.01"/>', 34, 1.6),
  alert: (c) => sv(c, '<circle cx="12" cy="12" r="9"/><path d="M12 7.5v5.5M12 16.5h.01"/>', 34, 1.6),
  globe: (c) => sv(c, '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.5 2.6 3.8 5.6 3.8 9s-1.3 6.4-3.8 9c-2.5-2.6-3.8-5.6-3.8-9S9.5 5.6 12 3z"/>', 34, 1.6),
  lock: (c) => sv(c, '<rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8.5 10.5V7.5a3.5 3.5 0 017 0v3"/>', 34, 1.6),
  inbox: (c) => sv(c, '<path d="M3.5 13.5l2.6-7.2A1.5 1.5 0 017.5 5.3h9a1.5 1.5 0 011.4 1l2.6 7.2V18a1.5 1.5 0 01-1.5 1.5H5A1.5 1.5 0 013.5 18z"/><path d="M3.5 13.5H8l1.5 2.5h5l1.5-2.5h4.5"/>', 34, 1.6),
  check: (c, s = 16) => sv(c, '<path d="M5 12.5l4.5 4.5L19 7.5"/>', s, 2.2),
  copy: (c) => sv(c, '<rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6a1.5 1.5 0 00-1.5-1.5H6A1.5 1.5 0 004.5 6v8A1.5 1.5 0 006 15.5h2.5"/>', 18),
  face: (c) => sv(c, '<path d="M8 3.5H6A2.5 2.5 0 003.5 6v2M16 3.5h2A2.5 2.5 0 0120.5 6v2M8 20.5H6A2.5 2.5 0 013.5 18v-2M16 20.5h2a2.5 2.5 0 002.5-2.5v-2M9 9v1.5M15 9v1.5M12 9v4h-1M9.5 16a3.5 3.5 0 005 0"/>', 18),
  del: (c) => sv(c, '<path d="M9 5.5h10.5A1.5 1.5 0 0121 7v10a1.5 1.5 0 01-1.5 1.5H9L3 12z"/><path d="M12.5 9.5l5 5M17.5 9.5l-5 5"/>', 24, 1.7),
  up: (c) => sv(c, '<path d="M12 19V5M6.5 10.5L12 5l5.5 5.5"/>', 18, 2),
  down: (c) => sv(c, '<path d="M12 5v14M6.5 13.5L12 19l5.5-5.5"/>', 18, 2),
  bell: (c) => sv(c, '<path d="M6 16.5V11a6 6 0 0112 0v5.5l1.5 2h-15zM10 20.5a2 2 0 004 0"/>', 19),
};

// ---------- the mark ----------
const mark = (s, l = t.ink, r = t.lilac, split = .62) => `<svg width="${s}" height="${s}" viewBox="0 0 100 100" style="display:block"><defs><clipPath id="mc${s}"><circle cx="50" cy="50" r="50"/></clipPath></defs><g clip-path="url(#mc${s})"><rect x="0" y="0" width="${split * 100 - 2}" height="100" fill="${l}"/><rect x="${split * 100 + 2}" y="0" width="100" height="100" fill="${r}"/></g></svg>`;

// ---------- chart ----------
function smooth(p) {
  let d = `M${p[0][0].toFixed(1)},${p[0][1].toFixed(1)}`;
  for (let i = 0; i < p.length - 1; i++) {
    const a = p[i - 1] || p[i], b = p[i], c = p[i + 1], e = p[i + 2] || c, k = .16;
    d += ` C${(b[0] + (c[0] - a[0]) * k).toFixed(1)},${(b[1] + (c[1] - a[1]) * k).toFixed(1)} ${(c[0] - (e[0] - b[0]) * k).toFixed(1)},${(c[1] - (e[1] - b[1]) * k).toFixed(1)} ${c[0].toFixed(1)},${c[1].toFixed(1)}`;
  }
  return d;
}
const sample = (h, n) => h.length <= n ? h.slice() : Array.from({ length: n }, (_, i) => h[Math.round((i * (h.length - 1)) / (n - 1))]);
let gid = 0;
function chart(W, H, lead, others = [], fill = true, color = t.lilac) {
  const n = 64, ls = sample(lead, n), os = others.map((o) => sample(o, n));
  const all = [ls, ...os].flat(); let lo = Math.min(...all), hi = Math.max(...all); const sp = Math.max(hi - lo, .08); lo -= sp * .12; hi += sp * .12;
  const y = (v) => 14 + (1 - (v - lo) / (hi - lo)) * (H - 28), x = (i) => (i / (n - 1)) * (W - 26) + 2;
  const P = ls.map((v, i) => [x(i), y(v)]), line = smooth(P), e = P[n - 1], id = 'cg' + (gid++);
  return `<svg width="${W}" height="${H}" style="display:block;overflow:visible"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${color}" stop-opacity=".22"/><stop offset="1" stop-color="${color}" stop-opacity="0"/></linearGradient></defs>
    ${os.map((o) => `<path d="${smooth(o.map((v, i) => [x(i), y(v)]))}" fill="none" stroke="${t.ghost}" stroke-width="1.5"/>`).join('')}
    ${fill ? `<path d="${line} L${e[0]},${H} L${P[0][0]},${H} Z" fill="url(#${id})"/>` : ''}
    <path d="${line}" fill="none" stroke="${color}" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round"/>
    <circle cx="${e[0]}" cy="${e[1]}" r="10" fill="${color}" opacity=".18"/><circle cx="${e[0]}" cy="${e[1]}" r="4.5" fill="${color}" stroke="${t.bg}" stroke-width="2.5"/></svg>`;
}

// ---------- frame and chrome ----------
const statusBar = (c = t.ink) => `<div class="sb" style="color:${c}"><span>${NOW_T}</span><div class="island"></div><span class="sbr"><svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="${c}"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="${c}"/><rect x="10" y="3" width="3" height="9" rx="1" fill="${c}"/><rect x="15" y="0" width="3" height="12" rx="1" fill="${c}"/></svg><svg width="26" height="12" viewBox="0 0 26 12"><rect x=".5" y=".5" width="22" height="11" rx="3.5" fill="none" stroke="${c}" opacity=".4"/><rect x="2" y="2" width="17" height="8" rx="2" fill="${c}"/><rect x="24" y="4" width="1.6" height="4" rx=".8" fill="${c}" opacity=".4"/></svg></span></div>`;
const tabBar = (on) => {
  const tabs = [['home', 'Home', I.home], ['live', 'Live', I.live], ['portfolio', 'Portfolio', I.pie], ['activity', 'Activity', I.list]];
  return `<div class="tabbar"><div class="tabs" style="${t.bar}">${tabs.map(([k, l, ic]) => `<div class="tab" style="${k === on ? `background:${t.seg}` : ''}">${ic(k === on ? t.ink : t.ink2)}<span style="color:${k === on ? t.ink : t.ink2}">${l}</span></div>`).join('')}</div><div class="tsearch" style="${t.bar}">${on === 'search' ? `<div class="tsOn" style="background:${t.seg}">${I.search(t.ink)}</div>` : I.search(t.ink2)}</div></div>`;
};
const navRow = (right = 'market') => `<div class="nav"><div class="cb" style="${t.glass}">${I.back(t.ink)}</div><div style="display:flex;gap:10px">${right === 'market' ? `<div class="cb" style="${t.glass}">${I.star(t.ink)}</div><div class="cb" style="${t.glass}">${I.share(t.ink)}</div>` : right}</div></div>`;
const phone = (body, opts = {}) => `<div class="ph" style="background:${opts.bg || t.bg}">${opts.layer || ''}${statusBar(opts.sbInk)}${body}${opts.tab ? tabBar(opts.tab) : ''}<div class="hb" style="background:${opts.hbInk || t.ink}"></div></div>`;
const art = (src, s = 40, r = 10) => `<img src="${src}" style="width:${s}px;height:${s}px;border-radius:${r}px;object-fit:cover;display:block;flex:none"/>`;
const largeTitle = (txt, right = '') => `<div class="m20 lt"><div class="ltt" style="color:${t.ink}">${txt}</div>${right}</div>`;
const sectionHead = (txt, right = '', mt = 26) => `<div class="m20 sh" style="margin-top:${mt}px"><div style="color:${t.ink}">${txt}</div><div class="shr" style="color:${t.ink3}">${right}</div></div>`;
const row = ({ img, title, sub, val, valSub, rank, first, lines = 1 }) => `<div class="row" style="${first ? '' : `border-top:1px solid ${t.rule}`}">
  ${rank ? `<div class="rank" style="color:${t.ink3}">${rank}</div>` : ''}${img ? art(img) : ''}
  <div style="flex:1;min-width:0"><div class="rt ${lines > 1 ? 'two' : ''}" style="color:${t.ink}">${title}</div>${sub ? `<div class="rs" style="color:${t.ink3}">${sub}</div>` : ''}</div>
  ${val != null ? `<div style="text-align:right;flex:none"><div class="rv" style="color:${t.ink}">${val}</div>${valSub ? `<div class="rs" style="color:${t.ink3}">${valSub}</div>` : ''}</div>` : ''}</div>`;
const btn = (label, kind = 'primary', extra = '') => {
  const st = kind === 'primary' ? `background:${t.ink};color:#0B0B0D` : kind === 'yes' ? 'background:#22C55E;color:#04160A' : kind === 'disabled' ? `background:rgba(255,255,255,.06);color:${t.ink3}` : `${t.glass};color:${t.ink}`;
  return `<div class="btn" style="${st};${extra}">${label}</div>`;
};
const field = (label, value, opts = {}) => `<div class="fld"><div class="fl" style="color:${t.ink3}">${label}</div><div class="fv2" style="color:${opts.dim ? t.ink3 : t.ink};border-bottom:1px solid ${opts.focus ? t.lilac : t.rule}">${value}${opts.caret ? `<span class="caret" style="background:${t.lilac}"></span>` : ''}${opts.right || ''}</div></div>`;
const stateBlock = (icon, title, body, actions = '', top = 236) => `<div class="state" style="top:${top}px"><div class="sic">${icon}</div><div class="stt" style="color:${t.ink}">${title}</div><div class="stb" style="color:${t.ink2}">${body}</div><div class="sta">${actions}</div></div>`;
const sheet = (body, top = 64) => `<div class="dim"></div><div class="sheet" style="top:${top}px;background:${t.raised}"><div class="grab"></div>${body}</div>`;
const keypad = () => `<div class="kp">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'del'].map((k) => `<div class="key" style="color:${t.ink}">${k === 'del' ? I.del(t.ink) : k}</div>`).join('')}</div>`;
const seg = (items, on) => `<div class="seg" style="background:rgba(255,255,255,.06)">${items.map((x, i) => `<div style="${i === on ? `background:rgba(255,255,255,.12);color:${t.ink}` : `color:${t.ink2}`}">${x}</div>`).join('')}</div>`;
const ring = (f, s = 22) => { const r = s / 2 - 2, c = 2 * Math.PI * r; return `<svg width="${s}" height="${s}" style="display:block;flex:none"><circle cx="${s / 2}" cy="${s / 2}" r="${r}" fill="none" stroke="${t.ink4}" stroke-width="2.5"/><circle cx="${s / 2}" cy="${s / 2}" r="${r}" fill="none" stroke="${t.lilac}" stroke-width="2.5" stroke-dasharray="${c * f} ${c}" stroke-linecap="round" transform="rotate(-90 ${s / 2} ${s / 2})"/></svg>`; };
function qr(s) {
  // A deterministic QR-like pattern: decoration for the mockup, not a real code.
  const n = 25, c = s / n; let seed = 7, out = '';
  const rnd = () => (seed = (seed * 9301 + 49297) % 233280) / 233280;
  const finder = (x, y) => (x < 7 && y < 7) || (x > n - 8 && y < 7) || (x < 7 && y > n - 8);
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
    let on;
    if (finder(x, y)) { const fx = x > n - 8 ? x - (n - 7) : x, fy = y > n - 8 ? y - (n - 7) : y; on = fx === 0 || fx === 6 || fy === 0 || fy === 6 || (fx >= 2 && fx <= 4 && fy >= 2 && fy <= 4); }
    else on = rnd() > .52;
    if (on) out += `<rect x="${x * c}" y="${y * c}" width="${c + .2}" height="${c + .2}" fill="#0B0B0D"/>`;
  }
  return `<svg width="${s}" height="${s}" style="display:block">${out}</svg>`;
}

// ---------- shared data ----------
const B = D.binary, M = D.multi, G = D.game, H = D.home, N = D.nba;
const L = D.live.filter((x, i, a) => a.findIndex((y) => y.title === x.title) === i);
const nba = (name) => N.find((g) => g.title === name) || N[0];
const MAGIC = nba('Hornets vs. Magic');
const FETCHED = new Date(D.fetchedAt.replace(' UTC', 'Z').replace(' ', 'T'));
const et = (d, o) => new Date(d).toLocaleString('en-US', { timeZone: 'America/New_York', ...o });
const NOW_T = et(FETCHED, { hour: 'numeric', minute: '2-digit', hour12: true }).replace(/ [AP]M/, '');
const TODAY = et(FETCHED, { weekday: 'long', month: 'short', day: 'numeric' });
const clock = (iso) => et(iso, { hour: 'numeric', minute: '2-digit' });
const weekMove = Math.round((B.hist[B.hist.length - 1] - B.hist[0]) * 100);
const PORT = [
  { img: B.image, title: 'US x Iran ceasefire through Jan 15', side: 'Yes', sh: 80, avg: .41, now: B.p },
  { img: M.image, title: 'Fed decision in January', side: 'No change', sh: 120, avg: .09, now: M.outcomes[1].p },
  { img: MAGIC.image, title: 'Hornets vs. Magic', side: 'Magic', sh: 50, avg: .55, now: MAGIC.p[1] },
  { img: H[2].image, title: 'Democratic nominee 2028', side: 'Jon Ossoff', sh: 40, avg: .20, now: H[2].p },
];
const cash = 412.35;
const posValue = PORT.reduce((a, p) => a + p.sh * p.now, 0);
const total = cash + posValue;
const pnl = PORT.reduce((a, p) => a + p.sh * (p.now - p.avg), 0);
const liveScore = (x) => { const parts = String(x.score || '').split('|'); if (parts.length >= 3) { const [a, b] = parts[1].split('-'); return { a, b, note: 'Map ' + x.period }; } const [a, b] = String(x.score).split('-'); return { a, b, note: (x.elapsed || '') + '′' }; };
const liveTeams = (x) => x.title.split(':').pop().split(' (')[0].split(/ vs\.? /).map((v) => team(v.trim()));
const liveRow = (x, first) => {
  const s = liveScore(x), nm = liveTeams(x); let ps = x.p; if (x.title === G.title) ps = [G.lines[0].p, G.lines[2].p];
  return `<div class="lrow" style="${first ? '' : `border-top:1px solid ${t.rule}`}"><div class="lmeta"><span style="color:${t.no}">●</span> <span style="color:${t.ink2}">${s.note}</span><span style="color:${t.ink3}"> · ${x.sport}</span></div>
    ${[0, 1].map((i) => `<div class="lteam"><span class="ln" style="color:${t.ink}">${nm[i]}</span><span class="ls" style="color:${t.ink}">${i ? s.b : s.a}</span><span class="lp" style="color:${ps[i] >= ps[1 - i] ? t.ink : t.ink3}">${pct(ps[i])}</span></div>`).join('')}</div>`;
};
const time = (iso) => new Date(iso).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: 'America/New_York' });

// ===================== screens =====================
const APPLE = `<svg width="17" height="20" viewBox="0 0 17 20"><path fill="#0B0B0D" d="M14.1 10.6c0-2.5 2-3.7 2.1-3.8-1.2-1.7-3-1.9-3.6-2-1.5-.2-3 .9-3.8.9s-2-.9-3.3-.9C3.8 4.9 2.2 5.9 1.3 7.4c-1.8 3.2-.5 7.8 1.3 10.4.9 1.3 1.9 2.7 3.2 2.6 1.3-.1 1.8-.8 3.3-.8s2 .8 3.3.8c1.4 0 2.3-1.3 3.1-2.6 1-1.5 1.4-2.9 1.4-3-.1 0-2.8-1.1-2.8-4.2zM11.6 3.2c.7-.9 1.2-2 1-3.2-1 0-2.3.7-3 1.5-.6.7-1.2 1.9-1.1 3 1.2.1 2.3-.6 3.1-1.3z"/></svg>`;
const S = {};

// ---------- first run ----------
S.opening = () => phone(`<div class="center" style="top:374px">${mark(96)}</div>`);
S.email = () => phone(`${navRow('')}
  <div class="m20 h1" style="color:${t.ink};margin-top:26px">Your email</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">We'll send a 6-digit code. No password.</div>
  <div class="m20" style="margin-top:36px">${field('Email', 'alex@mail.com', { focus: true, caret: true })}</div>
  <div class="bottom" style="bottom:330px">${btn('Send code')}</div>${kbd()}`);
S.code = () => phone(`${navRow('')}
  <div class="m20 h1" style="color:${t.ink};margin-top:26px">Enter the code</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">Sent to alex@mail.com</div>
  <div class="m20 code">${['4', '8', '1', '', '', ''].map((d, i) => `<div class="cbx" style="border-bottom:2px solid ${i === 3 ? t.lilac : d ? t.ink2 : t.ink4};color:${t.ink}">${d}${i === 3 ? `<span class="caret" style="background:${t.lilac}"></span>` : ''}</div>`).join('')}</div>
  <div class="m20 fine2" style="color:${t.ink3}">Resend in 0:24</div>${kbd(true)}`);
S.link = () => phone(`${navRow('')}
  <div class="m20 h1" style="color:${t.ink};margin-top:26px">Link Polymarket</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">Use the account you already trade with. Your balance and positions come with it.</div>
  <div class="m20" style="margin-top:24px">${seg(['Recovery phrase', 'Private key'], 0)}</div>
  <div class="m20 words">${Array.from({ length: 12 }, (_, i) => `<div class="wd" style="border-bottom:1px solid ${i === 7 ? t.lilac : t.rule}"><span style="color:${t.ink3}">${i + 1}</span><span style="color:${i < 7 ? t.ink : t.ink4}">${i < 7 ? '•••••' : ''}</span></div>`).join('')}</div>
  <div class="m20 note2" style="color:${t.ink2}">${I.lock(t.ink2).replace('width="34" height="34"', 'width="16" height="16"')}<span>Stays on this iPhone, sealed by Face ID. The phrase itself is never saved.</span></div>
  <div class="bottom">${btn('Link account', 'disabled')}<div class="fine" style="color:${t.ink3}">7 of 12 words</div></div>`);
function kbd(num = false) {
  const rows = num ? [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '⌫']] : [['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'], ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'], ['⇧', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '⌫'], ['123', '@', 'space', '.', 'go']];
  return `<div class="kbd ${num ? 'num' : ''}">${rows.map((r) => `<div class="krow">${r.map((k) => `<div class="kk ${k.length > 1 ? 'wide' : ''} ${k === 'space' ? 'sp' : ''}" style="${k === '' ? 'background:none' : ''}">${k === 'space' ? '' : k}</div>`).join('')}</div>`).join('')}</div>`;
}


// ---------- onboarding (time-aware) ----------
const E = D.ending, MV = D.movers, C = D.cats;
// Market titles read like a sentence: "Elon Musk tweets, Dec 21–23?".
const MON = { January: 'Jan', February: 'Feb', March: 'Mar', April: 'Apr', May: 'May', June: 'Jun', July: 'Jul', August: 'Aug', September: 'Sep', October: 'Oct', November: 'Nov', December: 'Dec' };
const tidy = (x, lead = '') => x.replace(' # tweets', ' tweets,').replace(/(\w+) (\d+) - \1 (\d+), \d{4}/, (m, mo, a, b) => `${MON[mo] || mo} ${a}\u2013${b}`)
  .replace(/ on (\w+) (\d+)\?/, (m, mo, d) => ` on ${MON[mo] || mo} ${d}?`).replace('___', lead);
const gameNames = () => G.title.split(' vs. ').map(team);
const card = (top, body, w = 260) => `<div class="mcard" style="width:${w}px">${top}${body}</div>`;
const ctop = (left, right = '') => `<div class="ctop"><span>${left}</span><span style="color:${t.ink3}">${right}</span></div>`;
const cbar = (p, col = t.lilac) => `<div class="cbar"><div style="width:${Math.max(p * 100, 2)}%;background:${col}"></div></div>`;
const liveCard = (w) => { const [a, b] = gameNames(), [sa, sb] = G.score.split('-');
  return card(ctop(`<i class="rd"></i>Live · ${G.elapsed}′`, 'Soccer'),
    `<div class="cteams"><div><span>${a}</span><b>${sa}</b></div><div><span>${b}</span><b>${sb}</b></div></div>
     <div class="crow"><span style="color:${t.ink2}">${a} to win</span><b>${pct(G.lines[0].p)}</b></div>${cbar(G.lines[0].p)}`, w); };
const endCard = (x, w) => card(ctop(`Ends ${clock(x.end)} today`, ''),
  `<div class="cq">${tidy(x.title, x.lead)}</div>
   <div class="crow"><span style="color:${t.ink2}">${x.lead}</span><b>${pct(x.p)}</b></div>${cbar(x.p)}`, w);
const tonightCard = (g, w) => card(ctop(`Tonight · ${clock(g.start)}`, 'NBA'),
  `${g.outcomes.map((o, j) => `<div class="crow" style="margin-top:${j ? 8 : 14}px"><span style="color:${t.ink}">${o}</span><b style="color:${g.p[j] >= g.p[1 - j] ? t.ink : t.ink3}">${pct(g.p[j])}</b></div>`).join('')}
   <div class="cbar two"><div style="width:${g.p[0] * 100}%;background:${t.ink3}"></div><div style="flex:1;background:${t.lilac}"></div></div>`, w);
const chip = (label, opts = {}) => `<span class="chip" style="${opts.on ? `background:rgba(167,151,255,.16);color:${t.ink};box-shadow:inset 0 0 0 1px rgba(167,151,255,.55)` : `background:rgba(255,255,255,.06);color:${t.ink}`}">${opts.dot ? '<i class="rd"></i>' : ''}${opts.on ? I.check(t.lilac, 13) : ''}${label}${opts.n != null ? `<em style="color:${t.ink3}">${opts.n}</em>` : ''}</span>`;

S.welcome = () => phone(`
  <div class="m20" style="margin-top:26px;display:flex;justify-content:space-between;align-items:center">${mark(34)}<span class="date" style="color:${t.ink2};margin:0">${TODAY}</span></div>
  <div class="m20 hero2" style="color:${t.ink};margin-top:22px;font-size:40px">Trade what<br>happens next.</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:10px">Happening right now on Polymarket:</div>
  <div class="deck">${liveCard(268)}${endCard(E[0], 268)}${tonightCard(MAGIC, 268)}</div>
  <div class="m20 chips2">${chip(`${L.length} live now`, { dot: true })}${chip(`${E.length} end today`)}${chip(`NBA from ${clock(MAGIC.start)}`)}</div>
  <div class="bottom">${btn(`${APPLE} Continue with Apple`)}<div style="display:flex;gap:10px;margin-top:10px">${btn('Google', 'glass', 'flex:1')}${btn('Email', 'glass', 'flex:1')}</div>
  <div class="fine" style="color:${t.ink3}">Already on Polymarket? <span style="color:${t.ink}">Link your account</span></div></div>`);

S.interests = () => {
  const picked = ['Sports', 'Crypto', 'Economy'];
  const order = ['Politics', 'Sports', 'Crypto', 'Geopolitics', 'Tech', 'Economy', 'Culture'];
  const feed = [
    [MAGIC.image, MAGIC.title, `Tonight ${clock(MAGIC.start)} · Magic`, pct(MAGIC.p[1])],
    [E[1].image, tidy(E[1].title, E[1].lead), `Ends ${clock(E[1].end)} today`, pct(E[1].p)],
    [M.image, M.title, `${M.outcomes[0].label} · Jan 28`, pct(M.outcomes[0].p)],
  ];
  return phone(`<div class="nav"><div class="cb" style="${t.glass}">${I.back(t.ink)}</div><span class="skip" style="color:${t.ink2}">Skip</span></div>
  <div class="m20 h1" style="color:${t.ink};margin-top:18px">What do you follow?</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">Pick a few and we\u2019ll put them first. Numbers are markets trending right now.</div>
  <div class="m20 chipgrid">${order.map((k) => chip(k === 'Tech' ? 'Tech and AI' : k, { on: picked.includes(k), n: C[k] })).join('')}</div>
  ${sectionHead('Your feed right now', '', 26)}
  <div class="m20">${feed.map(([img, ti, sub, v], i) => row({ img, title: ti, sub, val: v, first: i === 0 })).join('')}</div>
  <div class="bottom">${btn('Continue · 3 picked')}</div>`);
};

S.how = () => {
  const o = M.outcomes[0], price = o.p, spend = 10, sh = spend / price;
  return phone(`<div class="nav"><div class="cb" style="${t.glass}">${I.back(t.ink)}</div><span class="skip" style="color:${t.ink2}">Skip</span></div>
  <div class="m20 h1" style="color:${t.ink};margin-top:18px">The price is the chance</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">A real market, right now.</div>
  <div class="m20 howcard"><div style="display:flex;gap:12px;align-items:center">${art(M.image, 36, 9)}<div><div class="rt" style="color:${t.ink}">${M.title}</div><div class="rs" style="color:${t.ink3}">${vol(M.volume)} traded · ends Jan 28</div></div></div>
    <div class="howrow"><span style="color:${t.ink}">${o.label}</span><span class="howp" style="color:${t.ink}">${cents(price)}</span></div>
    <div class="howcap" style="color:${t.ink2}">${pct(price)} chance, priced by traders</div></div>
  <div class="m20 steps3">
    ${[['1', `Buy Yes at ${cents(price)}`, `$${spend} gets you ${sh.toFixed(1)} shares.`],
       ['2', 'If it happens, each share pays $1', `You\u2019d get ${usd(sh)}, a profit of ${usd(sh - spend)}.`],
       ['3', 'If it doesn\u2019t, you lose what you paid', `Sell any time before then at the market price.`]].map(([n, a, b], i) => `<div class="st3" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span class="stn" style="color:${t.lilac}">${n}</span><div><div style="color:${t.ink};font:500 16px AT">${a}</div><div style="color:${t.ink2};font:400 14px/1.4 AT;margin-top:3px">${b}</div></div></div>`).join('')}</div>
  <div class="bottom">${btn('Got it')}</div>`);
};

S.setup = () => {
  const steps = [['Creating your wallet', 'done'], ['Enabling trading', 'done'], ['Turning on instant trading', 'now'], ['Connecting to Polymarket', 'next']];
  return phone(`<div class="m20" style="margin-top:70px">${mark(48, t.ink, t.lilac, .55)}</div>
  <div class="m20 h1" style="color:${t.ink};margin-top:24px">Setting up</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">About 20 seconds. Pulse pays the network fees.</div>
  <div class="m20" style="margin-top:22px">${steps.map(([x, st], i) => `<div class="step" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div class="sdot" style="${st === 'done' ? `background:${t.lilac}` : st === 'now' ? `border:2px solid ${t.lilac};border-right-color:transparent` : `border:1.5px solid ${t.ink4}`}">${st === 'done' ? I.check('#0B0B0D', 13) : ''}</div><span style="color:${st === 'next' ? t.ink3 : t.ink}">${x}</span></div>`).join('')}</div>
  ${sectionHead('Moving today', '', 30)}
  <div class="m20">${MV.map((x, i) => row({ img: x.image, title: tidy(x.title, x.lead), sub: x.lead, val: pct(x.p), valSub: pts(x.d), first: i === 0 })).join('')}</div>`);
};

S.notify = () => {
  const [a, b] = gameNames();
  const notes = [
    [`${a} ${G.score.replace('-', '–')} ${b} · ${G.elapsed}′`, `${a} now ${pct(G.lines[0].p)} to win.`, 'now'],
    [`Ends at ${clock(E[0].end)}`, `${tidy(E[0].title).replace(/\?$/, '')}: ${E[0].lead} leads at ${pct(E[0].p)}.`, '2m ago'],
    [`Tonight ${clock(MAGIC.start)}`, `${MAGIC.title} tips off. Magic ${pct(MAGIC.p[1])}.`, '1h ago'],
  ];
  return phone(`<div class="nav"><div class="cb" style="${t.glass}">${I.back(t.ink)}</div><span class="skip" style="color:${t.ink2}">Skip</span></div>
  <div class="m20 h1" style="color:${t.ink};margin-top:18px">Stay in sync</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">A nudge when a game you follow scores, a market ends or your position moves. Never more than a few a day.</div>
  <div class="m20 notes">${notes.map(([ti, body, when], i) => `<div class="note" style="opacity:${1 - i * .18};transform:scale(${1 - i * .02})"><div class="nic">${mark(22)}</div><div style="flex:1;min-width:0"><div class="nh"><b>${ti}</b><span>${when}</span></div><div class="nb">${body}</div></div></div>`).join('')}</div>
  <div class="bottom">${btn('Turn on notifications')}<div style="height:10px"></div>${btn('Not now', 'glass')}</div>`);
};

S.ready = () => {
  const picks = [liveCard(330), tonightCard(MAGIC, 330)];
  return phone(`<div class="m20" style="margin-top:58px">${mark(40)}</div>
  <div class="m20 h1" style="color:${t.ink};margin-top:22px;font-size:34px">You\u2019re in, alex.</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">Picked from Sports, Crypto and Economy, happening today.</div>
  <div class="m20 picks">${picks.join('')}
    <div class="mini2">${art(E[1].image, 34, 9)}<div style="flex:1;min-width:0"><div class="rt" style="color:${t.ink}">${tidy(E[1].title, E[1].lead)}</div><div class="rs" style="color:${t.ink3}">Ends ${clock(E[1].end)} today</div></div><b class="rv" style="color:${t.ink}">${pct(E[1].p)}</b></div></div>
  <div class="bottom">${btn(`${I.down('#0B0B0D')} Add money`)}<div style="height:10px"></div>${btn('Look around first', 'glass')}</div>`);
};

// ---------- browse ----------
S.home = () => phone(`
  <div class="m20 hdr"><div style="display:flex;align-items:center;gap:10px">${mark(26)}<span class="brand" style="color:${t.ink}">Pulse</span></div><div style="display:flex;gap:10px;align-items:center"><div class="cb" style="${t.glass}">${I.bell(t.ink)}</div><div class="av">A</div></div></div>
  ${sectionHead(`<span style="color:${t.no};font-size:12px;vertical-align:2px">●</span> Live now`, `${L.length} games`, 20)}
  <div class="m20">${L.slice(0, 2).map((x, i) => liveRow(x, i === 0)).join('')}</div>
  ${sectionHead('Trending', 'See all', 22)}
  <div class="m20">${H.slice(0, 4).map((m, i) => row({ rank: i + 1, img: m.image, title: m.title.replace('...?', '?'), sub: `${m.n > 1 ? m.lead + ' · ' : ''}${vol(m.vol24)} today`, val: pct(m.p), valSub: pts(m.d) || '&nbsp;', first: i === 0 })).join('')}</div>`, { tab: 'home' });
S.search = () => {
  const cats = ['Trending', 'Politics', 'Sports', 'Crypto', 'Economy'];
  return phone(`${largeTitle('Search')}
  <div class="m20 sfield" style="${t.glass}">${I.search(t.ink3, 18)}<span style="color:${t.ink3}">Markets, people, teams</span></div>
  <div class="cats">${cats.map((c, i) => `<span style="color:${i ? t.ink3 : t.ink};${i ? '' : `border-bottom:2px solid ${t.ink}`}">${c}</span>`).join('')}</div>
  <div class="m20" style="margin-top:6px">${H.slice(0, 7).map((m, i) => row({ img: m.image, title: m.title.replace('...?', '?'), sub: `${m.n > 1 ? m.lead + ' · ' : ''}${vol(m.volume)} vol`, val: pct(m.p), first: i === 0 })).join('')}</div>`, { tab: 'search' });
};
S.results = () => {
  const r = D.search.map((m) => ({ ...m, image: H[7].image }));
  return phone(`<div class="m20" style="margin-top:12px;display:flex;gap:12px;align-items:center"><div class="sfield on" style="${t.glass};flex:1;margin:0">${I.search(t.ink2, 18)}<span style="color:${t.ink}">bitcoin</span><span class="caret" style="background:${t.lilac};margin-left:1px"></span></div><span style="color:${t.ink};font:500 16px AT">Cancel</span></div>
  ${sectionHead('Markets', `${r.length} results`, 22)}
  <div class="m20">${r.map((m, i) => row({ img: m.image, title: m.title, sub: `${m.lead} · ${vol(m.volume)} vol`, val: pct(m.p), first: i === 0 })).join('')}</div>
  ${sectionHead('Topics', '', 26)}<div class="m20 chips">${['Crypto', 'Bitcoin price', 'ETFs'].map((c) => `<span style="${t.glass};color:${t.ink}">${c}</span>`).join('')}</div>${kbd()}`);
};
S.live = () => phone(`${largeTitle('Live')}
  ${sectionHead('Now', `${L.length} games`, 10)}
  <div class="m20">${L.slice(0, 3).map((x, i) => liveRow(x, i === 0)).join('')}</div>
  ${sectionHead('Tonight · NBA', '', 22)}
  <div class="m20">${N.slice(0, 3).map((g, i) => `<div class="nrow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1">${g.outcomes.map((o, j) => `<div class="lteam"><span class="ln" style="color:${t.ink}">${o}</span><span class="lp" style="color:${g.p[j] >= g.p[1 - j] ? t.ink : t.ink3}">${pct(g.p[j])}</span></div>`).join('')}</div><div class="ntime" style="color:${t.ink3}">${time(g.start)}</div></div>`).join('')}</div>`, { tab: 'live' });
S.watchlist = () => phone(`${navRow('')}
  ${largeTitle('Watchlist')}
  <div class="m20" style="margin-top:12px">${[H[0], H[3], H[6], H[7], H[4]].map((m, i) => row({ img: m.image, title: m.title.replace('...?', '?'), sub: m.n > 1 ? m.lead : '', val: pct(m.p), valSub: pts(m.d) || `<span style="color:${t.ink3}">0</span>`, first: i === 0 })).join('')}</div>
  <div class="m20 fine2" style="color:${t.ink3};margin-top:18px">Star a market to follow it here.</div>`);

// ---------- market ----------
const ranges = (on = '1W') => `<div class="m20 ranges">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<div class="rg" style="${r === on ? `background:${t.seg};color:${t.ink}` : `color:${t.ink3}`}">${r}</div>`).join('')}</div>`;
const dock = (a, b) => `<div class="dock" style="${t.bar}"><div class="tb" style="${t.yesBtn}"><span>${a[0]}</span><span class="tp">${a[1]}</span></div><div class="tb" style="${t.noBtn}"><span>${b[0]}</span><span class="tp">${b[1]}</span></div></div>`;
const metaLine = (img, txt) => `<div class="m20" style="margin-top:22px;display:flex;align-items:center;gap:8px">${art(img, 22, 6)}<span class="meta" style="color:${t.ink2}">${txt}</span></div>`;
S.binary = () => phone(`${navRow()}${metaLine(B.image, 'Geopolitics')}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">US x Iran ceasefire continues through January 15?</div>
  <div class="m20 herorow"><div class="hero" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">chance</div></div>
  <div class="m20 mv"><span style="color:${t.yes}">+${weekMove}</span><span style="color:${t.ink2}"> pts this week</span></div>
  <div style="margin-top:20px;padding-left:18px">${chart(372, 150, B.hist)}</div>${ranges()}
  <div class="m20 facts" style="border-top:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">Volume</div><div class="fv" style="color:${t.ink}">${vol(B.volume)}</div></div><div><div class="fl" style="color:${t.ink3}">Ends</div><div class="fv" style="color:${t.ink}">Jan 15</div></div><div><div class="fl" style="color:${t.ink3}">Time left</div><div class="fv" style="color:${t.ink}">24 days</div></div></div>
  <div class="m20 rules" style="border-top:1px solid ${t.rule}"><div style="flex:1"><div class="fl" style="color:${t.ink3}">Resolves Yes if</div><div class="rtx" style="color:${t.ink2}">No US military action against Iran by Jan 15.</div></div>${I.chev(t.ink3)}</div>
  ${dock(['Yes', Math.round(B.ask * 100) + '¢'], ['No', Math.round((1 - B.bid) * 100) + '¢'])}`);
S.multi = () => {
  const lead = M.outcomes[0], others = M.outcomes.slice(1).filter((o) => o.hist && o.hist.length > 10).map((o) => o.hist);
  return phone(`${navRow()}${metaLine(M.image, `Economy · ${M.outcomes.length} outcomes`)}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">${M.title}</div>
  <div class="m20 herorow" style="margin-top:20px"><div class="hero sm" style="color:${t.ink}">${Math.round(lead.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">${lead.label}</div></div>
  <div style="margin-top:16px;padding-left:18px">${chart(372, 120, lead.hist, others, false)}</div>${ranges()}
  <div class="m20" style="margin-top:16px;border-top:1px solid ${t.rule}">${M.outcomes.slice(0, 4).map((o, i) => `<div class="orow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1;min-width:0"><div class="on" style="color:${t.ink}">${o.label}</div><div class="obar" style="background:${t.rule}"><div style="width:${Math.max(o.p * 100, 1.5)}%;background:${i ? t.ink3 : t.lilac};opacity:${i ? .55 : 1}"></div></div></div><div class="op" style="color:${i ? t.ink2 : t.ink}">${pct(o.p)}</div><div class="ob" style="${t.yesBtn}">Yes</div></div>`).join('')}</div>`);
};
S.game = () => {
  const [hn, an] = G.title.split(' vs. ').map(team); const [hs, as] = G.score.split('-');
  return phone(`${navRow()}
  <div class="m20 gmeta" style="color:${t.ink2}"><span style="color:${t.no}">●</span> Second half · ${G.elapsed}′<span style="color:${t.ink3}"> · Greek Super League 2</span></div>
  <div class="m20 score"><div class="tm"><div class="crest" style="background:#F2C230;color:#0B0B0D">Á</div><div style="color:${t.ink}">${hn}</div></div><div class="sc" style="color:${t.ink}">${hs}<span style="color:${t.ink3}">–</span>${as}</div><div class="tm"><div class="crest" style="background:#2F5BEA;color:#fff">N</div><div style="color:${t.ink}">${an}</div></div></div>
  <div class="m20 tbar"><div style="flex:${G.lines[0].p};background:${t.lilac}"></div><div style="flex:${Math.max(G.lines[1].p, .015)};background:${t.ink3}"></div><div style="flex:${Math.max(G.lines[2].p, .015)};background:${t.ink4}"></div></div>
  <div class="m20" style="margin-top:22px">${[[hn, G.lines[0].p], ['Draw', G.lines[1].p], [an, G.lines[2].p]].map(([n, p], i) => `<div class="orow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div class="on" style="flex:1;color:${t.ink}">${n}</div><div class="op" style="color:${i ? t.ink2 : t.ink}">${pct(p)}</div><div class="ob" style="${t.yesBtn}">${cents(p)}</div></div>`).join('')}</div>
  ${sectionHead('Plays', '', 24)}
  <div class="m20">${[12, 31, 52, 70].slice(0, Number(hs)).map((m, i) => [`${m}′`, `Goal · ${hn}`, `${i + 1}–0`]).reverse().map(([m, e, s], i) => `<div class="play" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><span style="color:${t.ink3};width:40px">${m}</span><span style="color:${t.ink};flex:1">${e}</span><span style="color:${t.ink2}">${s}</span></div>`).join('')}</div>`);
};
S.resolved = () => phone(`${navRow()}${metaLine(H[1].image, 'Geopolitics · Ended Dec 22')}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">US-Iran ceasefire continues through December 22?</div>
  <div class="m20" style="margin-top:28px"><div class="fl" style="color:${t.ink3}">Result</div><div class="hero sm" style="color:${t.ink};margin-top:6px">Yes</div></div>
  <div class="m20 won" style="border-top:1px solid ${t.rule};border-bottom:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">You held</div><div class="fv" style="color:${t.ink}">60 Yes · paid ${usd(42.6)}</div></div><div style="text-align:right"><div class="fl" style="color:${t.ink3}">You won</div><div class="fv" style="color:${t.yes}">${usd(60)}</div></div></div>
  <div class="m20 fine2" style="color:${t.ink2};margin-top:16px">Resolved by Polymarket on Dec 23, 4:12 AM. Each winning share pays $1.</div>
  <div class="bottom">${btn('Collect $60.00')}<div class="fine" style="color:${t.ink3}">Moves to your cash. Pulse pays the fee.</div></div>`);
S.awaiting = () => phone(`${navRow()}${metaLine(N[0].image, 'NBA · Final')}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">Thunder vs. Pistons</div>
  <div class="m20 score big3" style="margin-top:22px"><div class="tm"><div class="crest" style="background:#1D6FE0;color:#fff">T</div><div style="color:${t.ink}">Thunder</div></div><div class="sc" style="color:${t.ink}">118<span style="color:${t.ink3}">–</span>109</div><div class="tm"><div class="crest" style="background:#C8102E;color:#fff">P</div><div style="color:${t.ink}">Pistons</div></div></div>
  <div class="m20 banner" style="${t.glass}"><div class="bdot" style="border:2px solid ${t.ink2};border-right-color:transparent"></div><div><div style="color:${t.ink};font:500 16px AT">Trading has ended</div><div style="color:${t.ink2};font:400 14px/1.4 AT;margin-top:3px">Waiting for the official result. Usually under 2 hours.</div></div></div>
  <div class="m20" style="margin-top:22px">${[['Thunder', '>99%'], ['Pistons', '<1%']].map(([n, p], i) => `<div class="orow" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div class="on" style="flex:1;color:${t.ink}">${n}</div><div class="op" style="color:${i ? t.ink3 : t.ink}">${p}</div></div>`).join('')}</div>`);

// ---------- trade ----------
const sheetHead = (title, img, mk, sub) => `<div class="m20 shh"><div class="cb sm" style="${t.glass}">${I.close(t.ink)}</div><div class="h3" style="color:${t.ink}">${title}</div><div style="width:36px"></div></div>
  <div class="m20 smk">${art(img, 32, 8)}<div style="min-width:0"><div class="rt" style="color:${t.ink}">${mk}</div><div class="rs" style="color:${t.ink3}">${sub}</div></div></div>`;
const amtBlock = (big, unit, line) => `<div class="amtw"><div class="amt" style="color:${t.ink}">${big}${unit ? `<span class="au" style="color:${t.ink2}">${unit}</span>` : ''}</div><div class="aline">${line}</div></div>`;
const chips = (items, on) => `<div class="m20 qchips">${items.map((c, i) => `<div style="${i === on ? `background:${t.ink};color:#0B0B0D` : `background:rgba(255,255,255,.06);color:${t.ink}`}">${c}</div>`).join('')}</div>`;
S.buy = () => phone(sheet(`${sheetHead('Buy Yes', B.image, 'US x Iran ceasefire through Jan 15', 'Yes · 49¢ · 49% chance')}
  ${amtBlock('$25', '', `<span style="color:${t.ink2}">To win </span><span style="color:${t.ink}">$51.02</span> <span style="color:${t.yes}">+$26.02</span>`)}
  ${chips(['$5', '$10', '$25', 'Max'], 2)}<div class="m20 avail" style="color:${t.ink3}"><span>$412.35 cash</span><span>51.02 shares</span></div>${keypad()}
  <div class="m20 sb2">${btn('Buy Yes · $25', 'yes')}</div>`));
S.sell = () => phone(sheet(`${sheetHead('Sell No change', M.image, 'Fed decision in January', 'You hold 120 shares · paid 9¢')}
  ${amtBlock('120', 'shares', `<span style="color:${t.ink2}">You get about </span><span style="color:${t.ink}">$13.80</span> <span style="color:${t.yes}">+$3.00</span>`)}
  ${chips(['25%', '50%', '75%', 'All'], 3)}<div class="m20 avail" style="color:${t.ink3}"><span>Sells at 11.5¢ now</span><span>Fee $0.04</span></div>${keypad()}
  <div class="m20 sb2">${btn('Sell 120 shares · $13.80')}</div>`));
S.limit = () => phone(sheet(`${sheetHead('Buy Yes', B.image, 'US x Iran ceasefire through Jan 15', 'Market 49¢ · 49% chance')}
  <div class="m20" style="margin-top:20px">${seg(['Market', 'Limit'], 1)}</div>
  <div class="m20 lim" style="border-bottom:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">Your price</div><div class="lv" style="color:${t.ink}">45¢</div></div><div class="step2"><div style="${t.glass}">−</div><div style="${t.glass}">+</div></div></div>
  <div class="m20 lim" style="border-bottom:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">Shares</div><div class="lv" style="color:${t.ink}">50<span class="caret" style="background:${t.lilac}"></span></div></div><div class="fl" style="color:${t.ink3}">Max 916</div></div>
  <div class="m20 facts" style="margin-top:6px"><div><div class="fl" style="color:${t.ink3}">Total</div><div class="fv" style="color:${t.ink}">$22.50</div></div><div><div class="fl" style="color:${t.ink3}">To win</div><div class="fv" style="color:${t.ink}">$50.00</div></div><div><div class="fl" style="color:${t.ink3}">Below market</div><div class="fv" style="color:${t.ink}">4¢</div></div></div>
  <div class="m20 fine2" style="color:${t.ink2};margin-top:18px">Fills at 45¢ or better. Stays open until it fills or you cancel.</div>
  <div class="m20" style="position:absolute;left:0;right:0;bottom:34px">${btn('Place order · $22.50')}</div>`));
S.short = () => phone(sheet(`${sheetHead('Buy Yes', B.image, 'US x Iran ceasefire through Jan 15', 'Yes · 49¢ · 49% chance')}
  ${amtBlock('$500', '', `<span style="color:${t.no}">You have $412.35</span><span style="color:${t.ink3}"> · </span><span style="color:${t.ink}">Deposit</span>`)}
  ${chips(['$5', '$10', '$25', 'Max'], -1)}<div class="m20 avail" style="color:${t.ink3}"><span>$412.35 cash</span><span>&nbsp;</span></div>${keypad()}
  <div class="m20 sb2">${btn('Not enough cash', 'disabled')}</div>`));
S.receipt = () => phone(`<div class="m20 rcpH" style="color:${t.ink}">${I.check(t.yes, 18)}<span>Order filled</span></div>
  <div class="paper"><div class="ptop"><div style="display:flex;align-items:center;gap:8px">${mark(18, '#111113', '#8F7CF2')}<b>Pulse</b></div><span>Dec 23 · 9:41 AM</span></div>
    <div class="pmk">${art(B.image, 36, 9)}<div><div class="pq">US x Iran ceasefire continues through January 15?</div><div class="ps"><span class="ptag">Buy</span> Yes</div></div></div>
    <div class="pamt"><div class="pl">You paid</div><div class="pa">$25.00</div><div class="pw">Pays $51.02 if Yes</div></div>
    ${[['Shares', '51.02'], ['Average price', '49¢'], ['Fee', '$0.10'], ['If No', '−$25.00']].map(([a, b]) => `<div class="pr"><span>${a}</span><span>${b}</span></div>`).join('')}
    <div class="pr tot"><span>Profit if right</span><span>+$26.02</span></div><div class="tear"></div></div>
  <div class="m20" style="position:absolute;left:0;right:0;bottom:34px;display:flex;gap:10px"><div class="cb big" style="${t.glass}">${I.share(t.ink)}</div>${btn('Done', 'primary', 'flex:1')}</div>`);
S.failed = () => phone(sheet(`<div class="m20 shh"><div class="cb sm" style="${t.glass}">${I.close(t.ink)}</div><div style="width:36px"></div></div>
  ${stateBlock(I.alert(t.no), 'Order didn\u2019t go through', 'The price moved from 49¢ to 53¢ while you were confirming. Nothing was spent.', `${btn('Buy at 53¢ · $25')}<div style="height:10px"></div>${btn('Cancel', 'glass')}`, 150)}`, 300));

// ---------- money and account ----------
S.portfolio = () => phone(`${largeTitle('Portfolio')}
  <div class="m20" style="margin-top:8px"><div class="fl" style="color:${t.ink3}">Total value</div><div class="hero md" style="color:${t.ink};margin-top:6px">${usd(total)}</div>
  <div class="mv" style="margin-top:8px"><span style="color:${t.yes}">+${usd(pnl)}</span><span style="color:${t.ink2}"> on open positions</span></div></div>
  <div class="m20 split"><div style="flex:${cash};background:${t.ink3}"></div><div style="flex:${posValue};background:${t.lilac}"></div></div>
  <div class="m20 splitl"><span style="color:${t.ink2}"><i style="background:${t.ink3}"></i>Cash ${usd(cash)}</span><span style="color:${t.ink2}"><i style="background:${t.lilac}"></i>Positions ${usd(posValue)}</span></div>
  <div class="m20" style="display:flex;gap:10px;margin-top:18px">${btn(`${I.down(t.ink)} Deposit`, 'glass', 'flex:1;height:46px')}${btn(`${I.up(t.ink)} Withdraw`, 'glass', 'flex:1;height:46px')}</div>
  ${sectionHead('Positions', `${PORT.length} open`, 26)}
  <div class="m20">${PORT.map((p, i) => row({ img: p.img, title: p.title, sub: `${p.side} · ${p.sh} sh · ${cents(p.avg)} → ${cents(p.now)}`, val: usd(p.sh * p.now), valSub: `<span style="color:${p.now >= p.avg ? t.yes : t.no}">${p.now >= p.avg ? '+' : '−'}${usd(Math.abs(p.sh * (p.now - p.avg)))}</span>`, first: i === 0 })).join('')}</div>`, { tab: 'portfolio' });
S.orders = () => phone(`${largeTitle('Activity')}
  <div class="m20" style="margin-top:10px">${seg(['Open orders · 3', 'History'], 0)}</div>
  <div class="m20" style="margin-top:8px">${[[B.image, 'US x Iran ceasefire through Jan 15', 'Buy Yes at 42¢', 12, 40, '49¢'], [MAGIC.image, 'Hornets vs. Magic', 'Buy Magic at 55¢', 0, 30, '60¢'], [M.image, 'Fed decision in January', 'Sell No change at 16¢', 25, 60, '11.5¢']].map(([img, ti, o, f, s, mk], i) => `<div class="row" style="${i ? `border-top:1px solid ${t.rule}` : ''}">${art(img)}<div style="flex:1;min-width:0"><div class="rt" style="color:${t.ink}">${ti}</div><div class="rs" style="color:${t.ink2}">${o}</div><div class="rs" style="color:${t.ink3};display:flex;align-items:center;gap:6px;margin-top:5px">${ring(f / s, 14)}${f} of ${s} filled · market ${mk}</div></div><div class="cancel" style="color:${t.ink2}">Cancel</div></div>`).join('')}</div>
  <div class="m20 fine2" style="color:${t.ink3};margin-top:16px">Swipe left on an order to cancel it.</div>`, { tab: 'activity' });
S.history = () => {
  const day = (d, items) => `${sectionHead(d, '', 20)}<div class="m20">${items.map(([img, a, b, v, c], i) => row({ img, title: a, sub: b, val: `<span style="color:${c || t.ink}">${v}</span>`, first: i === 0 })).join('')}</div>`;
  return phone(`${largeTitle('Activity')}<div class="m20" style="margin-top:10px">${seg(['Open orders · 3', 'History'], 1)}</div>
  ${day('Today', [[B.image, 'Bought Yes', 'US x Iran ceasefire · 51.02 sh at 49¢', '−$25.00'], [H[1].image, 'Collected', 'US-Iran ceasefire through Dec 22', '+$60.00', t.yes]])}
  ${day('Yesterday', [[M.image, 'Sold No change', 'Fed decision · 40 sh at 12¢', '+$4.80'], [MAGIC.image, 'Bought Magic', 'Hornets vs. Magic · 50 sh at 55¢', '−$27.50']])}
  ${day('Dec 20', [[H[2].image, 'Deposited', 'pUSD on Polygon', '+$300.00', t.yes]])}`, { tab: 'activity' });
};
S.deposit = () => phone(`${navRow('')}
  <div class="m20 h1" style="color:${t.ink};margin-top:22px">Add money</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">Send pUSD or USDC on Polygon to your Pulse address. It arrives in about a minute.</div>
  <div class="qrbox">${qr(176)}</div>
  <div class="m20 addr" style="border-top:1px solid ${t.rule};border-bottom:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">Your address · Polygon</div><div class="mono" style="color:${t.ink}">0x7a3c…91f2</div></div><div class="cb" style="${t.glass}">${I.copy(t.ink)}</div></div>
  <div class="m20 note2" style="color:${t.no}">${I.alert(t.no).replace('width="34" height="34"', 'width="16" height="16"')}<span>Polygon only. Funds sent on another network can\u2019t be recovered.</span></div>
  <div class="bottom">${btn('Share address', 'glass')}</div>`);
S.withdraw = () => phone(`${navRow('')}
  <div class="m20 h1" style="color:${t.ink};margin-top:22px">Withdraw</div>
  ${amtBlock('$100', '', `<span style="color:${t.ink2}">of ${usd(cash)} cash · </span><span style="color:${t.ink}">Max</span>`)}
  <div class="m20" style="margin-top:34px">${field('To address · Polygon', '0x51e0…c4d8', { right: `<span style="color:${t.ink2};font:500 14px AT;margin-left:auto">Paste</span>` })}</div>
  <div class="m20 facts" style="margin-top:14px"><div><div class="fl" style="color:${t.ink3}">You receive</div><div class="fv" style="color:${t.ink}">$100.00 pUSD</div></div><div><div class="fl" style="color:${t.ink3}">Network fee</div><div class="fv" style="color:${t.ink}">Paid by Pulse</div></div></div>
  <div class="bottom">${btn(`${I.face('#0B0B0D')} Withdraw $100`)}<div class="fine" style="color:${t.ink3}">Confirm with Face ID. Can\u2019t be undone.</div></div>`);
S.account = () => {
  const grp = (items) => `<div class="m20 grp" style="border-top:1px solid ${t.rule}">${items.map(([a, b, c]) => `<div class="arow" style="border-bottom:1px solid ${t.rule}"><span style="color:${c || t.ink}">${a}</span><span style="color:${t.ink3};display:flex;align-items:center;gap:6px">${b || ''}${c ? '' : I.chev(t.ink3)}</span></div>`).join('')}</div>`;
  return phone(`${navRow('')}
  <div class="m20 prof"><div class="av big">A</div><div><div style="color:${t.ink};font:600 22px AD">alex</div><div class="mono sm" style="color:${t.ink3}">0x7a3c…91f2 · Polygon</div></div></div>
  ${grp([['Trading', `<span style="color:${t.yes}">Ready</span>`], ['Wallet and keys', 'Face ID'], ['Linked Polymarket account', 'Connected']])}
  ${grp([['Notifications', 'On'], ['Haptics and sounds', 'On'], ['Appearance', 'System']])}
  ${grp([['Help and support'], ['Terms and risk']])}
  <div class="m20" style="margin-top:22px;color:${t.no};font:500 16px AT">Sign out</div>`);
};

// ---------- empty, loading and errors ----------
const sk = (w, h = 12, r = 6, mt = 0) => `<div class="sk" style="width:${w}px;height:${h}px;border-radius:${r}px;margin-top:${mt}px"></div>`;
S.loading = () => phone(`
  <div class="m20 hdr"><div style="display:flex;align-items:center;gap:10px">${mark(26)}<span class="brand" style="color:${t.ink}">Pulse</span></div><div class="av">A</div></div>
  ${sectionHead('Trending', '', 24)}
  <div class="m20">${Array.from({ length: 7 }, (_, i) => `<div class="row" style="${i ? `border-top:1px solid ${t.rule}` : ''}">${sk(40, 40, 10)}<div style="flex:1">${sk(190 - (i % 3) * 30)}${sk(110 - (i % 2) * 24, 10, 5, 8)}</div>${sk(38, 14, 7)}</div>`).join('')}</div>`, { tab: 'home' });
S.offline = () => phone(`
  <div class="m20 hdr"><div style="display:flex;align-items:center;gap:10px">${mark(26)}<span class="brand" style="color:${t.ink}">Pulse</span></div><div class="av">A</div></div>
  <div class="m20 offb" style="${t.glass}">${I.wifiOff(t.ink2).replace('width="34" height="34"', 'width="18" height="18"')}<span style="color:${t.ink}">You\u2019re offline</span><span style="color:${t.ink3}">· prices from 9:38</span></div>
  ${sectionHead('Trending', '', 18)}
  <div class="m20" style="opacity:.5">${H.slice(0, 6).map((m, i) => row({ img: m.image, title: m.title.replace('...?', '?'), sub: m.n > 1 ? m.lead : '', val: pct(m.p), first: i === 0 })).join('')}</div>`, { tab: 'home' });
S.serverDown = () => phone(`${largeTitle('Portfolio')}
  ${stateBlock(I.alert(t.ink2), 'Polymarket isn\u2019t responding', 'Your money is safe. We\u2019ll keep trying, or you can try again now.', btn('Try again', 'glass', 'width:180px'))}`, { tab: 'portfolio' });
S.emptyPortfolio = () => phone(`${largeTitle('Portfolio')}
  <div class="m20" style="margin-top:8px"><div class="fl" style="color:${t.ink3}">Cash</div><div class="hero md" style="color:${t.ink};margin-top:6px">$0.00</div></div>
  ${stateBlock(I.inbox(t.ink2), 'No positions yet', 'Add money, then buy Yes or No on any market. Your positions show up here.', `${btn(`${I.down('#0B0B0D')} Add money`, 'primary', 'width:220px')}<div style="height:10px"></div>${btn('Explore markets', 'glass', 'width:220px')}`, 310)}`, { tab: 'portfolio' });
S.emptySearch = () => phone(`<div class="m20" style="margin-top:12px;display:flex;gap:12px;align-items:center"><div class="sfield on" style="${t.glass};flex:1;margin:0">${I.search(t.ink2, 18)}<span style="color:${t.ink}">xyzq</span></div><span style="color:${t.ink};font:500 16px AT">Cancel</span></div>
  ${stateBlock(I.search(t.ink2, 34), 'No markets for \u201cxyzq\u201d', 'Try a team, a person or a topic, like \u201cFed\u201d or \u201cBitcoin\u201d.', '', 200)}`);
S.emptyOrders = () => phone(`${largeTitle('Activity')}<div class="m20" style="margin-top:10px">${seg(['Open orders', 'History'], 0)}</div>
  ${stateBlock(I.list(t.ink2).replace('width="22" height="22"', 'width="34" height="34"'), 'No open orders', 'Limit orders wait here until they fill. Market orders fill straight away.', '', 270)}`, { tab: 'activity' });
S.region = () => phone(`${navRow()}${metaLine(B.image, 'Geopolitics')}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">US x Iran ceasefire continues through January 15?</div>
  <div class="m20 herorow"><div class="hero" style="color:${t.ink}">49<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">chance</div></div>
  <div style="margin-top:20px;padding-left:18px;opacity:.7">${chart(372, 130, B.hist)}</div>
  <div class="dock2" style="${t.bar}">${I.globe(t.ink2).replace('width="34" height="34"', 'width="22" height="22"')}<div><div style="color:${t.ink};font:500 15px AT">Trading isn\u2019t available in your region</div><div style="color:${t.ink2};font:400 13px AT;margin-top:2px">You can still follow markets and prices.</div></div></div>`);
S.signedOut = () => phone(`${stateBlock(I.lock(t.ink2), 'Signed out for safety', 'Your session ended after 30 days. Sign in again to trade. Your money and positions are unchanged.', `${btn(`${APPLE} Continue with Apple`, 'primary', 'width:260px')}<div style="height:10px"></div>${btn('Other ways to sign in', 'glass', 'width:260px')}`, 250)}`);


// ---------- full-bleed pictures: flat vs normal vs blurred vs tinted ----------
const fade = 'linear-gradient(180deg,rgba(11,11,13,.30) 0%,rgba(11,11,13,.08) 16%,rgba(11,11,13,.45) 36%,rgba(11,11,13,.82) 50%,rgba(11,11,13,.97) 60%,#0B0B0D 66%)';
const layer = (src, mode) => {
  if (mode === 'flat') return '';
  const base = 'position:absolute;inset:0;z-index:-1;overflow:hidden';
  const img = (f) => `<img src="${src}" style="position:absolute;left:50%;top:0;height:70%;min-width:100%;transform:translateX(-50%)${f ? ' scale(1.25)' : ''};object-fit:cover;${f || ''}"/>`;
  if (mode === 'normal') return `<div style="${base}">${img('')}<div style="position:absolute;inset:0;background:${fade}"></div></div>`;
  if (mode === 'blur') return `<div style="${base}"><img src="${src}" style="position:absolute;inset:-60px;width:calc(100% + 120px);height:calc(100% + 120px);object-fit:cover;filter:blur(46px) saturate(1.5) brightness(.8)"/><div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(11,11,13,.15),rgba(11,11,13,.45) 45%,rgba(11,11,13,.82) 75%,rgba(11,11,13,.92))"></div></div>`;
  // tinted: the photo in Pulse lilac, like a duotone.
  return `<div style="${base}">${img('filter:grayscale(1) contrast(1.15) brightness(.75)')}<div style="position:absolute;left:0;right:0;top:0;height:70%;background:#5B48C7;mix-blend-mode:multiply;opacity:.85"></div><div style="position:absolute;left:0;right:0;top:0;height:70%;background:#A797FF;mix-blend-mode:screen;opacity:.18"></div><div style="position:absolute;inset:0;background:${fade}"></div></div>`;
};
const bleedMarket = (mode) => phone(`${navRow()}
  <div style="height:${mode === 'flat' ? 0 : 150}px"></div>
  ${metaLine(B.image, 'Geopolitics').replace(art(B.image, 22, 6), mode === 'flat' ? art(B.image, 22, 6) : '')}
  <div class="m20 title" style="color:${t.ink};margin-top:12px">US x Iran ceasefire continues through January 15?</div>
  <div class="m20 herorow"><div class="hero" style="color:${t.ink}">${Math.round(B.p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">chance</div></div>
  <div class="m20 mv"><span style="color:${t.yes}">+${weekMove}</span><span style="color:${t.ink2}"> pts this week</span></div>
  <div style="margin-top:16px;padding-left:18px">${chart(372, mode === 'flat' ? 150 : 112, B.hist)}</div>${mode === 'flat' ? ranges() : ''}
  ${mode === 'flat' ? `<div class="m20 facts" style="border-top:1px solid ${t.rule}"><div><div class="fl" style="color:${t.ink3}">Volume</div><div class="fv" style="color:${t.ink}">${vol(B.volume)}</div></div><div><div class="fl" style="color:${t.ink3}">Ends</div><div class="fv" style="color:${t.ink}">Jan 15</div></div><div><div class="fl" style="color:${t.ink3}">Time left</div><div class="fv" style="color:${t.ink}">24 days</div></div></div>` : ranges()}
  ${dock(['Yes', Math.round(B.ask * 100) + '¢'], ['No', Math.round((1 - B.bid) * 100) + '¢'])}`, { layer: layer(B.image, mode) });
const bleedWelcome = (mode) => phone(`
  <div class="m20" style="margin-top:26px;display:flex;justify-content:space-between;align-items:center">${mark(34)}<span class="date" style="color:${t.ink2};margin:0">${TODAY}</span></div>
  <div style="height:${mode === 'flat' ? 0 : 120}px"></div>
  <div class="m20 kick2" style="color:${mode === 'flat' ? t.ink3 : t.ink2}">#1 today · ${vol(M.volume)} traded</div>
  <div class="m20 hero2" style="color:${t.ink};margin-top:10px;font-size:38px">${M.title}</div>
  <div class="m20 herorow" style="margin-top:14px"><div class="hero sm" style="color:${t.ink}">${Math.round(M.outcomes[0].p * 100)}<span class="hpc" style="color:${t.ink2}">%</span></div><div class="cap" style="color:${t.ink2}">${M.outcomes[0].label}</div></div>
  <div class="m20 chips2" style="margin-top:22px">${chip(`${L.length} live now`, { dot: true })}${chip(`${E.length} end today`)}${chip(`NBA from ${clock(MAGIC.start)}`)}</div>
  <div class="bottom">${btn(`${APPLE} Continue with Apple`)}<div style="display:flex;gap:10px;margin-top:10px">${btn('Google', 'glass', 'flex:1')}${btn('Email', 'glass', 'flex:1')}</div>
  <div class="fine" style="color:${t.ink3}">Already on Polymarket? <span style="color:${t.ink}">Link your account</span></div></div>`, { layer: layer(M.image, mode) });
for (const m of ['flat', 'normal', 'blur', 'tint']) { S['bm_' + m] = () => bleedMarket(m); S['bw_' + m] = () => bleedWelcome(m); }


// ---------- welcome, better: one focus over a blurred picture ----------
const signIn = () => `<div class="bottom">${btn(`${APPLE} Continue with Apple`)}<div style="display:flex;gap:10px;margin-top:10px">${btn('Google', 'glass', 'flex:1')}${btn('Email', 'glass', 'flex:1')}</div>
  <div class="fine" style="color:${t.ink3}">Already on Polymarket? <span style="color:${t.ink}">Link your account</span></div></div>`;
const blurBg = (src, dim = .5) => `<div style="position:absolute;inset:0;z-index:-1;overflow:hidden"><img src="${src}" style="position:absolute;inset:-80px;width:calc(100% + 160px);height:calc(100% + 160px);object-fit:cover;filter:blur(50px) saturate(1.6) brightness(.85)"/><div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(11,11,13,${dim * .4}),rgba(11,11,13,${dim}) 40%,rgba(11,11,13,.9) 72%,#0B0B0D 90%)"></div></div>`;
const topBar = () => `<div class="m20" style="margin-top:10px;display:flex;justify-content:space-between;align-items:center"><div style="display:flex;align-items:center;gap:9px">${mark(26)}<span class="brand" style="color:${t.ink};font-size:20px">Pulse</span></div><span class="date" style="color:${t.ink2};margin:0">${TODAY}</span></div>`;

// A. Story: today's three moments rotate like stories; one at a time, big.
S.w_story = () => { const [a, b] = gameNames(), [sa, sb] = G.score.split('-');
  return phone(`<div class="m20 stories">${[1, .45, 0].map((f) => `<div><i style="width:${f * 100}%"></i></div>`).join('')}</div>${topBar()}
  <div class="m20 skick" style="color:${t.ink}"><i class="rd"></i>Live · ${G.elapsed}′ <span style="color:${t.ink2}">· Greek Super League 2</span></div>
  <div class="m20 sgame">${[[a, sa, G.lines[0].p], [b, sb, G.lines[2].p]].map(([n, sc, p], i) => `<div class="sgr"><span class="sgn" style="color:${i ? t.ink2 : t.ink}">${n}</span><span class="sgs" style="color:${i ? t.ink2 : t.ink}">${sc}</span></div>`).join('')}</div>
  <div class="m20 crow" style="margin-top:14px;font-size:15px"><span style="color:${t.ink2}">${a} to win</span><b style="font-size:22px">${pct(G.lines[0].p)}</b></div>
  <div class="m20">${cbar(G.lines[0].p)}</div>
  <div class="m20 next" style="color:${t.ink3}">Next · ${tidy(E[0].title).replace(/\?$/, '')}, ends ${clock(E[0].end)}</div>
  <div class="m20 h1" style="color:${t.ink};margin-top:44px;font-size:30px">Trade what happens next.</div>
  ${signIn()}`, { layer: blurBg(G.image, .62) }); };

// B. Board: today's markets ticking past, like a departures board.
S.w_board = () => { const rows = [
    ['live', `${gameNames()[0]} ${G.score.replace('-', '–')} ${gameNames()[1]}`, `Live · ${G.elapsed}′`, pct(G.lines[0].p), 0],
    ['end', tidy(E[0].title, E[0].lead), `Ends ${clock(E[0].end)}`, pct(E[0].p), MV[0] ? MV[0].d : 0],
    ['', M.title, M.outcomes[0].label, pct(M.outcomes[0].p), M.outcomes[0].d],
    ['', tidy(E[1].title, E[1].lead), `Ends ${clock(E[1].end)}`, pct(E[1].p), MV[2] ? MV[2].d : 0],
    ['', MAGIC.title, `Tonight ${clock(MAGIC.start)}`, pct(MAGIC.p[1]), 0],
    ['', H[2].title, H[2].lead, pct(H[2].p), H[2].d],
    ['', H[3].title.replace(' end of 2026?', '?'), H[3].lead, pct(H[3].p), H[3].d]];
  return phone(`${topBar()}
  <div class="m20 h1" style="color:${t.ink};margin-top:30px;font-size:34px">Trade what<br>happens next.</div>
  <div class="m20 body" style="color:${t.ink2};margin-top:8px">What\u2019s moving on Polymarket right now.</div>
  <div class="tick">${rows.map(([k, ti, sub, v, d], i) => `<div class="trow ${i === 2 ? 'flash' : ''}" style="${i ? `border-top:1px solid ${t.rule}` : ''}"><div style="flex:1;min-width:0"><div class="rt" style="color:${t.ink}">${k === 'live' ? '<i class="rd"></i>' : ''}${ti}</div><div class="rs" style="color:${t.ink3}">${sub}</div></div><div style="text-align:right"><div class="rv" style="color:${t.ink}">${v}</div><div class="rs">${pts(d) || '&nbsp;'}</div></div></div>`).join('')}</div>
  ${signIn()}`, { layer: blurBg(M.image, .55) }); };

// C. Mark: the brand, big and calm, with one live line underneath.
S.w_mark = () => { const [a, b] = gameNames();
  return phone(`<div class="center" style="top:200px;text-align:center">${mark(132)}</div>
  <div class="m20 h1" style="color:${t.ink};text-align:center;position:absolute;left:0;right:0;top:372px;font-size:34px">Trade what<br>happens next.</div>
  <div class="pill1" style="${t.glass}"><i class="rd"></i><span style="color:${t.ink}">${a} ${G.score.replace('-', '–')} ${b}</span><span style="color:${t.ink3}">·</span><span style="color:${t.ink}">${pct(G.lines[0].p)}</span><span style="color:${t.ink3}">${G.elapsed}′</span></div>
  ${signIn()}`, { layer: blurBg(B.image, .5) }); };


// ---------- market page, recommended: blurred picture glow at the top ----------
const glowTop = (src, h = 560) => `<div style="position:absolute;left:0;right:0;top:0;height:${h}px;z-index:-1;overflow:hidden"><img src="${src}" style="position:absolute;left:-90px;top:-90px;width:calc(100% + 180px);height:${h + 120}px;object-fit:cover;filter:blur(54px) saturate(1.7) brightness(.82)"/><div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(11,11,13,.18) 0%,rgba(11,11,13,.38) 40%,rgba(11,11,13,.82) 72%,#0B0B0D 100%)"></div></div>`;
const withGlow = (html, src, h) => html.replace(/(<div class="ph"[^>]*>)/, `$1${glowTop(src, h)}`).replace(/class="dock" style="[^"]*"/, 'class="dock" style="background:rgba(30,30,34,.55);backdrop-filter:blur(30px) saturate(1.8);box-shadow:inset 0 .5px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.1),0 12px 30px rgba(0,0,0,.4)"');
S.mk_binary = () => withGlow(S.binary(), B.image, 520);
S.mk_multi = () => withGlow(S.multi(), M.image, 460);
S.mk_game = () => withGlow(S.game().replace(/color:[^"]*"> · Greek/, `color:${t.ink2}"> · Greek`), G.image, 420);
S.mk_buy = () => withGlow(S.buy(), B.image, 520);

// ===================== boards =====================
// Market page options live in their own file to keep this one readable.
eval(['market-options.inc.js', 'market-a.inc.js', 'nav-options.inc.js'].map((f) => fs.readFileSync(path.join(__dirname, f), 'utf8')).join('\n'));

const boards = [
  ['nav-scroll', 'Tab bar, scrolling and access', 'How B with D answers the thumb: at rest, scrolling down (the tabs fold to orbs, the strip rides between them on one line, the page gets 76pt back), coming back up (everything opens from the orb out), and a market (E). Then the same bar for Reduce Motion, the largest text and Reduce Transparency.', [
    ['sc_rest', '1 · At rest'], ['sc_down', '2 · Scrolling down'], ['sc_up', '3 · Coming back up'], ['sc_market', '4 · On a market'], ['sc_rest_l', '5 · At rest, light'], ['sc_down_l', '6 · Scrolling down, light'],
    ['sc_rm', 'Reduce Motion: no fold'], ['sc_big', 'Largest text: icons, no labels'], ['sc_rt', 'Reduce Transparency: frosted solid']], 6],
  ['nav', 'Tab bar, Liquid Glass', 'Five ways to float the tab bar, each over the real Home in dark and a page of pictures in light, so the glass has something to bend. A and B keep the system\u2019s layout; C, D and E go further.', [
    ['nav_a_d', 'A · Lens'], ['nav_b_d', 'B · Split with search orb'], ['nav_bmin_d', 'B · scrolled: the bar steps aside'], ['nav_c_d', 'C · Morph'], ['nav_d_d', 'D · Live accessory'], ['nav_e_d', 'E · Market morph'],
    ['nav_a_l', 'A · Lens'], ['nav_b_l', 'B · Split with search orb'], ['nav_bmin_l', 'B · scrolled'], ['nav_c_l', 'C · Morph'], ['nav_d_l', 'D · Live accessory'], ['nav_e_l', 'E · Market morph']], 6],
  ['market-a', 'Market page A, refined', 'Each page glows in its own picture\u2019s colours, found in the picture and placed where they sit in it, then toned for dark and light so text stays sharp. Top: the picture and its palette. Then the page in dark and in light.', [
    ['pal_cease', 'US x Iran ceasefire · picture and palette'], ['pal_fed', 'Fed decision · picture and palette'], ['pal_btc', 'Bitcoin $40K · picture and palette'], ['pal_ai', 'Best AI model · picture and palette'],
    ['ad_cease', 'Dark'], ['ad_fed', 'Dark'], ['ad_btc', 'Dark'], ['ad_ai', 'Dark'],
    ['al_cease', 'Light'], ['al_fed', 'Light'], ['al_btc', 'Light'], ['al_ai', 'Light']]],
  ['market-options', 'Market page, four options', 'The same two live markets in four directions, each with the moment you touch it. Glow polishes today\u2019s page; Cut makes the Pulse mark the page; Two sides puts Yes and No first; Canvas gives the chart the whole width.', [
    ['oa_binary', 'A · Glow · Yes / No'], ['oa_multi', 'A · Glow · many outcomes'], ['oa_scrub', 'A · Glow · scrubbing the chart'],
    ['ob_binary', 'B · Cut · Yes / No'], ['ob_multi', 'B · Cut · many outcomes'], ['ob_press', 'B · Cut · tap Yes'],
    ['oc_binary', 'C · Two sides · Yes / No'], ['oc_multi', 'C · Two sides · many outcomes'], ['oc_open', 'C · Two sides · tap Yes'],
    ['od_binary', 'D · Canvas · Yes / No'], ['od_multi', 'D · Canvas · many outcomes'], ['od_scrub', 'D · Canvas · scrubbing']], 3],
  ['market-final', 'Market page, recommended', 'The market\u2019s picture glows softly behind the top of the page and fades into the dark before the chart, so numbers stay crisp. The small sharp thumbnail keeps the market recognisable; the buy dock is glass over the glow.', [
    ['mk_binary', 'Yes / No market'], ['mk_multi', 'Many outcomes'], ['mk_game', 'Live game'], ['mk_buy', 'Buy sheet over it']]],
  ['welcome', 'Welcome, better', 'Today\u2019s welcome tries to say four things at once. Each option below has one focus, sits on the blurred picture of a real market, and keeps sign-in in the same place.', [
    ['welcome', 'Today'], ['w_story', 'A · Story'], ['w_board', 'B · Board'], ['w_mark', 'C · Mark']]],
  ['bleed', 'Full-bleed pictures', 'The market\u2019s own picture behind the page, in three treatments, next to today\u2019s flat page. Pictures from Polymarket are about 600px wide, so a plain photo looks a little soft at full size; blur and tint hide that.', [
    ['bm_flat', 'Market · flat (today)'], ['bm_normal', 'Market · picture'], ['bm_blur', 'Market · blurred'], ['bm_tint', 'Market · lilac tint'],
    ['bw_flat', 'Welcome · flat'], ['bw_normal', 'Welcome · picture'], ['bw_blur', 'Welcome · blurred'], ['bw_tint', 'Welcome · lilac tint']]],
  ['onboarding', 'Onboarding', `Alive from the first second: what\u2019s live, ending and on tonight, ${TODAY}. Pick interests, learn the one idea, get set up while the markets move.`, [
    ['opening', 'Opening'], ['w_story', 'Welcome · story'], ['interests', 'What you follow'], ['how', 'How it works'], ['email', 'Email'],
    ['code', 'Code'], ['link', 'Or link Polymarket'], ['setup', 'Setting up'], ['notify', 'Notifications'], ['ready', 'You\u2019re in']], 5],
  ['browse', 'Browse', 'Live games first, then what\u2019s trending. Plain rows: picture, question, one number.', [
    ['home', 'Home'], ['search', 'Search'], ['results', 'Typing a search'], ['live', 'Live'], ['watchlist', 'Watchlist']]],
  ['market', 'Market', 'One big number, the chart and the buttons. Every kind of market reads the same way.', [
    ['binary', 'Yes / No market'], ['multi', 'Many outcomes'], ['game', 'Live game'], ['awaiting', 'Trading ended'], ['resolved', 'Resolved · you won']]],
  ['trade', 'Trade', 'Price in plain words, what you\u2019d win as you type, one button. Problems explained in one sentence.', [
    ['buy', 'Buy'], ['sell', 'Sell'], ['limit', 'Limit order'], ['short', 'Not enough cash'], ['receipt', 'Receipt'], ['failed', 'Order failed']]],
  ['money', 'Money and account', 'Portfolio, activity, deposits and withdrawals, settings.', [
    ['portfolio', 'Portfolio'], ['orders', 'Open orders'], ['history', 'History'], ['deposit', 'Add money'], ['withdraw', 'Withdraw'], ['account', 'Account']]],
  ['states', 'Empty, loading and errors', 'Every state says what happened, whether money is safe, and the one thing to do next.', [
    ['loading', 'Loading'], ['offline', 'Offline'], ['serverDown', 'Server error'], ['emptyPortfolio', 'Empty portfolio'], ['emptySearch', 'No results'], ['emptyOrders', 'No open orders'], ['region', 'Region blocked'], ['signedOut', 'Signed out']]],
];

const css = `@font-face{font-family:AT;font-weight:400;src:url(${font('AlloText-Regular.woff2')})}@font-face{font-family:AT;font-weight:500;src:url(${font('AlloText-Medium.woff2')})}@font-face{font-family:AD;font-weight:500;src:url(${font('AlloDisplay-Medium.woff2')})}@font-face{font-family:AD;font-weight:600;src:url(${font('AlloDisplay-SemiBold.woff2')})}
*{box-sizing:border-box;margin:0;padding:0}body{background:#161618;font-family:AT;-webkit-font-smoothing:antialiased;padding:84px 96px 96px}
.head{display:flex;justify-content:space-between;align-items:flex-end;color:#F4F4F6}.head .k{font:500 15px AT;color:#A797FF}.head h1{font:600 52px/1 AD;letter-spacing:-.03em;margin-top:12px}.head p{font:400 18px/1.5 AT;color:#8A8A94;margin-top:14px;max-width:820px}.head .src{font:400 14px/1.6 AT;color:#6E6E78;text-align:right}
.grid{display:grid;grid-template-columns:repeat(4,390px);gap:64px 56px;margin-top:60px}.lab{font:500 15px AT;color:#F4F4F6;margin-top:20px}.lab span{color:#6E6E78;margin-right:8px}
.ph{isolation:isolate;position:relative;width:390px;height:844px;border-radius:56px;overflow:hidden;box-shadow:0 0 0 1px rgba(255,255,255,.06),0 40px 80px rgba(0,0,0,.45)}
.sb{height:54px;display:flex;align-items:center;justify-content:space-between;padding:0 30px 0 44px;font:600 17px AD;position:relative;z-index:5}.sbr{display:flex;gap:7px;align-items:center}
.island{position:absolute;left:50%;top:11px;width:126px;height:37px;border-radius:20px;transform:translateX(-50%);background:#000}
.hb{position:absolute;left:50%;bottom:8px;width:134px;height:5px;border-radius:3px;transform:translateX(-50%);opacity:.9;z-index:9}
.m20{margin-left:20px;margin-right:20px}.center{position:absolute;left:50%;transform:translateX(-50%)}
.nav{display:flex;justify-content:space-between;padding:6px 16px 0;min-height:50px}.cb{width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;flex:none}.cb.sm{width:36px;height:36px}.cb.big{width:54px;height:54px;border-radius:27px}
.lt{display:flex;justify-content:space-between;align-items:flex-end;margin-top:14px}.ltt{font:600 34px/1.1 AD;letter-spacing:-.025em}
.hdr{display:flex;justify-content:space-between;align-items:center;margin-top:8px;height:46px}.brand{font:600 22px AD;letter-spacing:-.02em}
.av{width:36px;height:36px;border-radius:18px;background:#26232F;color:#CFC4FF;display:flex;align-items:center;justify-content:center;font:600 16px AD}.av.big{width:64px;height:64px;border-radius:32px;font-size:26px}
.sh{display:flex;justify-content:space-between;align-items:baseline;font:600 20px AD;letter-spacing:-.015em}.shr{font:400 14px AT}
.row{display:flex;align-items:center;gap:12px;min-height:66px;padding:11px 0}.rank{width:14px;font:600 15px AD;flex:none}
.rt{font:500 16px/1.25 AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.rt.two{white-space:normal;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}.rs{font:400 13px/1.3 AT;margin-top:3px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.rv{font:600 19px AD;letter-spacing:-.01em}
.lrow{padding:12px 0}.lmeta{font:500 12px AT;margin-bottom:6px}.lteam{display:flex;align-items:center;gap:12px;height:26px}.ln{flex:1;font:500 16px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.ls{font:600 17px AD;width:20px;text-align:right}.lp{font:600 16px AD;width:48px;text-align:right}
.nrow{display:flex;align-items:center;gap:16px;padding:12px 0}.ntime{font:400 13px AT;width:62px;text-align:right}
.tabbar{position:absolute;left:14px;right:14px;bottom:26px;display:flex;gap:10px;z-index:8}.tabs{flex:1;height:62px;border-radius:31px;display:flex;padding:5px;backdrop-filter:blur(30px)}.tab{flex:1;border-radius:26px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px}.tab span{font:500 10px AT}
.tsearch{width:62px;height:62px;border-radius:31px;display:flex;align-items:center;justify-content:center}.tsOn{width:52px;height:52px;border-radius:26px;display:flex;align-items:center;justify-content:center}
.sfield{display:flex;align-items:center;gap:8px;height:44px;border-radius:22px;padding:0 14px;margin-top:14px;font:400 16px AT}
.cats{display:flex;gap:24px;padding:16px 20px 0;font:500 15px AT;white-space:nowrap}.cats span{padding-bottom:9px}
.chips{display:flex;gap:8px;margin-top:12px}.chips span{height:34px;padding:0 14px;border-radius:17px;display:flex;align-items:center;font:500 14px AT}
.meta{font:500 14px AT}.title{font:600 27px/1.14 AD;letter-spacing:-.022em}.herorow{display:flex;align-items:baseline;gap:10px;margin-top:22px}
.hero{font:600 84px/.9 AD;letter-spacing:-.045em}.hero.sm{font-size:64px}.hero.md{font-size:52px;letter-spacing:-.035em}.hpc{font-size:.5em;letter-spacing:0;margin-left:3px}.cap{font:400 17px AT}.mv{font:500 15px AT;margin-top:10px}
.ranges{display:flex;justify-content:space-between;margin-top:14px}.rg{width:56px;height:30px;border-radius:15px;display:flex;align-items:center;justify-content:center;font:500 14px AT}
.facts{display:flex;justify-content:space-between;padding-top:16px;margin-top:22px}.facts>div{flex:1}.fl{font:400 13px AT}.fv{font:500 17px AT;margin-top:4px}
.rules{display:flex;align-items:center;gap:12px;margin-top:16px;padding-top:14px}.rtx{font:400 15px/1.35 AT;margin-top:4px}
.dock{position:absolute;left:12px;right:12px;bottom:30px;height:68px;border-radius:34px;padding:8px;display:flex;gap:8px;backdrop-filter:blur(30px)}.tb{flex:1;border-radius:26px;display:flex;align-items:center;justify-content:space-between;padding:0 22px;font:500 17px AT}.tp{font:600 19px AD}
.dock2{position:absolute;left:12px;right:12px;bottom:30px;border-radius:28px;padding:16px 18px;display:flex;gap:14px;align-items:center}
.orow{display:flex;align-items:center;gap:14px;height:62px}.on{font:500 16px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.obar{height:3px;border-radius:2px;margin-top:9px;overflow:hidden}.obar>div{height:100%;border-radius:2px}.op{font:600 19px AD;width:56px;text-align:right}.ob{height:34px;min-width:58px;padding:0 14px;border-radius:17px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.gmeta{font:500 14px AT;margin-top:18px}.score{display:flex;align-items:center;justify-content:space-between;margin-top:26px}.tm{width:110px;display:flex;flex-direction:column;align-items:center;gap:10px;font:500 15px AT;text-align:center}.crest{width:48px;height:48px;border-radius:24px;display:flex;align-items:center;justify-content:center;font:600 20px AD}.big3 .sc{font-size:46px;gap:8px}.big3 .tm{width:86px}.sc{font:600 64px/1 AD;letter-spacing:-.03em;display:flex;gap:12px}
.tbar{display:flex;gap:3px;height:6px;margin-top:28px}.tbar>div{border-radius:3px}
.play{display:flex;align-items:center;height:46px;font:400 15px AT}
.won{display:flex;justify-content:space-between;margin-top:28px;padding:16px 0}
.banner{display:flex;gap:14px;align-items:flex-start;border-radius:22px;padding:16px;margin-top:26px}.bdot{width:18px;height:18px;border-radius:9px;flex:none;margin-top:2px}
.bottom{position:absolute;left:20px;right:20px;bottom:40px}.btn{height:54px;border-radius:27px;display:flex;align-items:center;justify-content:center;gap:8px;font:500 17px AT}
.fine{font:400 13px AT;text-align:center;margin-top:16px}.fine2{font:400 14px/1.45 AT}
.hero2{font:600 44px/1.02 AD;letter-spacing:-.035em}.body{font:400 16px/1.45 AT}.h1{font:600 30px/1.1 AD;letter-spacing:-.025em}.h3{font:500 17px AT}
.wrow{display:flex;justify-content:space-between;align-items:center;height:50px;gap:16px}.wt{font:400 15px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.wp{font:600 17px AD}
.fld .fv2{display:flex;align-items:center;font:400 22px AT;padding:10px 0 12px;margin-top:6px}.caret{display:inline-block;width:2px;height:26px;border-radius:1px;margin-left:2px;vertical-align:middle}
.code{display:flex;gap:10px;margin-top:40px;margin-bottom:18px}.cbx{flex:1;height:64px;display:flex;align-items:center;justify-content:center;font:600 34px AD}
.kbd{position:absolute;left:0;right:0;bottom:0;height:300px;background:#1E1E22;padding:10px 4px 40px}.krow{display:flex;justify-content:center;gap:6px;margin-bottom:11px}.kk{width:33px;height:44px;border-radius:7px;background:#3A3A40;color:#F4F4F6;font:400 20px AT;display:flex;align-items:center;justify-content:center}.kk.wide{width:46px;font-size:14px;background:#2A2A2F}.kk.sp{width:170px;background:#3A3A40}
.kbd.num .krow{gap:6px}.kbd.num .kk{width:120px;height:50px;font-size:24px}
.words{display:grid;grid-template-columns:1fr 1fr 1fr;gap:4px 14px;margin-top:22px}.wd{display:flex;gap:8px;align-items:center;height:42px;font:500 15px AT}.wd span:first-child{width:16px;font-size:12px}
.note2{display:flex;gap:8px;align-items:flex-start;font:400 13px/1.4 AT;margin-top:18px}.note2 svg{flex:none;margin-top:1px}
.seg{display:flex;height:36px;border-radius:18px;padding:3px}.seg>div{flex:1;border-radius:15px;display:flex;align-items:center;justify-content:center;font:500 14px AT}
.step{display:flex;align-items:center;gap:14px;height:56px;font:500 16px AT}.sdot{width:22px;height:22px;border-radius:11px;display:flex;align-items:center;justify-content:center;flex:none}
.dim{position:absolute;inset:0;background:rgba(0,0,0,.55);z-index:6}.sheet{position:absolute;left:0;right:0;bottom:0;border-radius:38px 38px 0 0;z-index:7;box-shadow:inset 0 .5px 0 rgba(255,255,255,.1)}.grab{width:36px;height:5px;border-radius:3px;background:rgba(255,255,255,.2);margin:8px auto 0}
.shh{display:flex;justify-content:space-between;align-items:center;margin-top:10px}.smk{display:flex;gap:12px;align-items:center;margin-top:18px;padding-bottom:16px;border-bottom:1px solid rgba(255,255,255,.07)}
.amtw{text-align:center;margin-top:24px}.amt{font:600 68px/1 AD;letter-spacing:-.04em}.au{font:500 22px AT;letter-spacing:0;margin-left:6px}.aline{font:500 15px AT;margin-top:12px}
.qchips{display:flex;gap:8px;margin-top:22px}.qchips>div{flex:1;height:40px;border-radius:20px;display:flex;align-items:center;justify-content:center;font:500 15px AT}
.avail{display:flex;justify-content:space-between;font:400 13px AT;margin-top:12px}
.kp{display:grid;grid-template-columns:repeat(3,1fr);margin:10px 20px 0}.key{height:52px;display:flex;align-items:center;justify-content:center;font:500 28px AD}
.sb2{position:absolute;left:0;right:0;bottom:34px}
.lim{display:flex;justify-content:space-between;align-items:flex-end;padding:16px 0 14px;margin-top:6px}.lv{font:600 34px AD;letter-spacing:-.02em;margin-top:4px;display:flex;align-items:center}.step2{display:flex;gap:8px}.step2>div{width:44px;height:44px;border-radius:22px;display:flex;align-items:center;justify-content:center;color:#F4F4F6;font:500 22px AT}
.rcpH{display:flex;align-items:center;justify-content:center;gap:8px;font:500 16px AT;margin-top:14px}
.paper{margin:22px 26px 0;background:#FBFAF7;border-radius:6px 6px 0 0;padding:20px 20px 30px;color:#111113;position:relative;box-shadow:0 30px 60px rgba(0,0,0,.4)}.ptop{display:flex;justify-content:space-between;align-items:center;font:400 12px AT;color:#6B6B74}.ptop b{font:600 16px AD;color:#111113}
.pmk{display:flex;gap:12px;margin-top:18px;padding-bottom:16px;border-bottom:1px dashed #D8D6CF}.pq{font:500 15px/1.3 AT}.ps{font:400 13px AT;color:#5C5C64;margin-top:5px}.ptag{background:#EDEAFF;color:#4B3BB5;padding:2px 7px;border-radius:6px;font-weight:500;margin-right:4px}
.pamt{text-align:center;padding:18px 0;border-bottom:1px dashed #D8D6CF}.pl{font:400 13px AT;color:#6B6B74}.pa{font:600 40px AD;letter-spacing:-.03em;margin-top:4px}.pw{font:500 13px AT;color:#15803D;margin-top:4px}
.pr{display:flex;justify-content:space-between;font:400 14px AT;color:#5C5C64;padding:9px 0}.pr span:last-child{color:#111113}.pr.tot{border-top:1px dashed #D8D6CF;margin-top:6px;padding-top:14px;font-weight:500;color:#111113}
.tear{position:absolute;left:0;right:0;bottom:-8px;height:10px;background:radial-gradient(circle at 6px -2px,transparent 6px,#FBFAF7 6.5px) 0 0/12px 10px repeat-x}
.state{position:absolute;left:36px;right:36px;text-align:center;display:flex;flex-direction:column;align-items:center}.sic{width:72px;height:72px;border-radius:36px;background:rgba(255,255,255,.05);display:flex;align-items:center;justify-content:center}.stt{font:600 22px/1.2 AD;letter-spacing:-.015em;margin-top:22px}.stb{font:400 15px/1.45 AT;margin-top:10px;max-width:290px}.sta{margin-top:26px;display:flex;flex-direction:column;align-items:center}.sta .btn{min-width:240px;padding:0 24px}
.split{display:flex;gap:3px;height:6px;margin-top:22px}.split>div{border-radius:3px}.splitl{display:flex;gap:18px;font:400 13px AT;margin-top:10px}.splitl i{display:inline-block;width:7px;height:7px;border-radius:4px;margin-right:6px}
.cancel{font:500 14px AT;flex:none}
.qrbox{width:208px;height:208px;margin:30px auto 0;background:#fff;border-radius:22px;display:flex;align-items:center;justify-content:center}
.addr{display:flex;justify-content:space-between;align-items:center;padding:14px 0;margin-top:30px}.mono{font:500 17px ui-monospace,Menlo,monospace;margin-top:4px;letter-spacing:-.01em}.mono.sm{font-size:13px}
.prof{display:flex;gap:16px;align-items:center;margin-top:18px}.grp{margin-top:26px}.arow{display:flex;justify-content:space-between;align-items:center;height:52px;font:400 16px AT}
.sk{background:linear-gradient(90deg,rgba(255,255,255,.06),rgba(255,255,255,.1),rgba(255,255,255,.06))}
.date{font:500 14px AT;margin-top:14px}.deck{display:flex;gap:10px;padding:14px 20px 0;overflow:hidden}
.mcard{flex:none;border-radius:22px;padding:14px 16px 16px;background:rgba(255,255,255,.045);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.08)}
.ctop{display:flex;justify-content:space-between;font:500 12px AT;color:#A3A3AD}.rd{display:inline-block;width:7px;height:7px;border-radius:4px;background:#FF6B6F;margin-right:6px;vertical-align:1px;box-shadow:0 0 0 3px rgba(255,107,111,.2)}
.cteams{margin-top:12px}.cteams>div{display:flex;justify-content:space-between;font:500 16px AT;color:#F4F4F6;height:24px}.cteams b{font:600 18px AD}
.cq{font:500 16px/1.3 AT;color:#F4F4F6;margin-top:12px;height:42px;overflow:hidden}
.crow{display:flex;justify-content:space-between;align-items:baseline;font:400 14px AT;margin-top:12px}.crow b{font:600 18px AD;color:#F4F4F6}
.cbar{height:3px;border-radius:2px;background:rgba(255,255,255,.08);margin-top:8px;overflow:hidden;display:flex}.cbar>div{height:100%;border-radius:2px}.cbar.two{gap:3px;background:none;margin-top:12px}
.chips2{display:flex;flex-wrap:wrap;gap:8px;margin-top:20px}.chip{height:32px;padding:0 12px;border-radius:16px;display:inline-flex;align-items:center;gap:6px;font:500 14px AT}.chip em{font-style:normal;font-size:13px;margin-left:2px}.chip .rd{margin-right:0}
.chipgrid{display:flex;flex-wrap:wrap;gap:8px;margin-top:24px}.chipgrid .chip{height:40px;padding:0 15px;border-radius:20px;font-size:15px}
.skip{font:500 16px AT;align-self:center}
.howcard{margin-top:22px;border-radius:24px;padding:16px;background:rgba(255,255,255,.045);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.08)}.howrow{display:flex;justify-content:space-between;align-items:baseline;margin-top:18px;font:500 17px AT}.howp{font:600 44px AD;letter-spacing:-.03em}.howcap{font:400 14px AT;margin-top:2px}
.steps3{margin-top:18px}.st3{display:flex;gap:14px;padding:14px 0}.stn{font:600 17px AD;width:14px;flex:none}
.notes{margin-top:30px;display:flex;flex-direction:column;gap:10px}.note{display:flex;gap:12px;align-items:flex-start;padding:12px 14px;border-radius:22px;background:rgba(40,40,46,.85);box-shadow:inset 0 .5px 0 rgba(255,255,255,.12)}
.nic{width:38px;height:38px;border-radius:10px;background:#0B0B0D;display:flex;align-items:center;justify-content:center;flex:none;box-shadow:inset 0 0 0 .5px rgba(255,255,255,.12)}.nh{display:flex;justify-content:space-between;gap:8px;font:400 12px AT;color:#8A8A94}.nh b{font:600 14px AT;color:#F4F4F6;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.nb{font:400 14px/1.35 AT;color:#D4D4DA;margin-top:2px}
.picks{display:flex;flex-direction:column;gap:10px;margin-top:24px}.mini2{display:flex;gap:12px;align-items:center;padding:12px 16px;border-radius:22px;background:rgba(255,255,255,.045);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.08)}
.kick2{font:500 14px AT}
.stories{display:flex;gap:4px;margin-top:4px}.stories>div{flex:1;height:3px;border-radius:2px;background:rgba(255,255,255,.22);overflow:hidden}.stories i{display:block;height:100%;background:#fff;border-radius:2px}
.skick{font:500 14px AT;margin-top:150px}.sgame{margin-top:14px}.sgr{display:flex;justify-content:space-between;align-items:baseline;height:52px}.sgn{font:600 34px AD;letter-spacing:-.025em}.sgs{font:600 40px AD}
.next{font:400 13px AT;margin-top:14px}
.tick{margin:22px 20px 0;padding:4px 16px;border-radius:24px;background:rgba(11,11,13,.38);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.1);backdrop-filter:blur(20px);-webkit-mask-image:linear-gradient(180deg,#000 75%,transparent)}
.trow{display:flex;align-items:center;gap:12px;height:56px}.trow .rd{margin-right:7px}.trow.flash .rv{color:#4ADE80!important}
.pill1{position:absolute;left:50%;top:478px;transform:translateX(-50%);display:flex;gap:8px;align-items:center;height:40px;padding:0 16px;border-radius:20px;white-space:nowrap;font:500 14px AT}.pill1 .rd{margin-right:0}
.offb{display:flex;align-items:center;gap:8px;height:44px;border-radius:22px;padding:0 16px;margin-top:14px;font:500 14px AT}${S.__css || ''}`;

(async () => {
  const b = await chromium.launch();
  for (const [key, name, line, screens, cols = 4] of boards) {
    if (ONLY && key !== ONLY) continue;
    const html = `<!doctype html><html><head><meta charset="utf-8"><style>${css}</style></head><body style="width:${cols * 390 + (cols - 1) * 56 + 192}px">
      <div class="head"><div><div class="k">Pulse · quiet</div><h1>${name}</h1><p>${line}</p></div><div class="src">Live Polymarket data<br>${D.fetchedAt}<br>Account figures are samples on real prices.</div></div>
      <div class="grid" style="grid-template-columns:repeat(${cols},390px)">${screens.map(([k, l], i) => `<div>${S[k]()}<div class="lab"><span>${String(i + 1).padStart(2, '0')}</span>${l}</div></div>`).join('')}</div></body></html>`;
    const p = await b.newPage({ viewport: { width: cols * 390 + (cols - 1) * 56 + 192, height: 1200 }, deviceScaleFactor: SCALE });
    await p.setContent(html, { waitUntil: 'networkidle' });
    await p.evaluate(() => document.fonts.ready);
    const file = path.join(OUT, `quiet-${key}.png`);
    await p.screenshot({ path: file, fullPage: true });
    await p.close();
    console.log(file);
  }
  await b.close();
})();
