// Combos and perps previews. Design only: nothing here trades.
// Matches, odds, perps prices and the Bitcoin chart are live Polymarket data; the
// account amounts, the maker's quote and the open position are samples.
// DATA=<next.json> OUT=<dir> SCALE=2 [ONLY=combos] node next-markets.js
const fs = require('fs'), path = require('path'), { chromium } = require('playwright');
const D = JSON.parse(fs.readFileSync(process.env.DATA, 'utf8'));
const OUT = process.env.OUT || '.', SCALE = Number(process.env.SCALE || 2), ONLY = process.env.ONLY || '';
const font = (f) => 'data:font/woff2;base64,' + fs.readFileSync(path.join(__dirname, 'fonts', f)).toString('base64');
const NOW = new Date(D.at), TZ = 'Asia/Dubai';
const clock = (d) => new Date(d).toLocaleTimeString('en-US', { timeZone: TZ, hour: 'numeric', minute: '2-digit' });
const DARK = { bg: '#0B0B0D', card: '#151518', ink: '#F4F4F6', ink2: '#A3A3AD', ink3: '#7A7A85', rule: 'rgba(255,255,255,.08)', lilac: '#A797FF', yes: '#4ADE80', no: '#FF6B6F', cut: '#0B0B0D', glass: 'background:rgba(44,44,50,.72);backdrop-filter:blur(22px) saturate(1.6);box-shadow:inset 0 .75px 0 rgba(255,255,255,.22),inset 0 0 0 .5px rgba(255,255,255,.10),0 14px 34px rgba(0,0,0,.45)', on: 'rgba(0,0,0,.36)', soft: 'rgba(255,255,255,.07)' };
let t = DARK;
const sv = (d, c, s = 24, w = 1.8, f = 'none') => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="${f}" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const mark = (s, ink = t.ink, hi = '#A797FF') => `<svg width="${s}" height="${s}" viewBox="0 0 100 100"><path d="M58 .7A50 50 0 1 0 58 99.3Z" fill="${ink}"/><path d="M66 2.7A50 50 0 0 1 66 97.3Z" fill="${hi}"/></svg>`;
const status = (c = t.ink) => `<div class="sb" style="color:${c}"><span>${clock(NOW).replace(/ .*/, '')}</span><i></i><span class="sbr"><svg width="18" height="12" viewBox="0 0 18 12" fill="${c}"><rect y="8" width="3" height="4" rx="1"/><rect x="5" y="5.5" width="3" height="6.5" rx="1"/><rect x="10" y="3" width="3" height="9" rx="1"/><rect x="15" width="3" height="12" rx="1"/></svg><svg width="26" height="13" viewBox="0 0 26 13"><rect x=".5" y=".5" width="22" height="12" rx="3.6" fill="none" stroke="${c}" opacity=".45"/><rect x="2" y="2" width="17" height="9" rx="2.3" fill="${c}"/><path d="M24 4.5v4c.8-.3 1.4-1.1 1.4-2s-.6-1.700-1.4-2z" fill="${c}" opacity=".5"/></svg></span></div>`;
const header = (c = t.ink, hi) => `<div class="hd"><div style="display:flex;align-items:center;gap:9px">${mark(26, c, hi)}<span style="font:600 23px AD;letter-spacing:-.03em;color:${c}">Pulse</span></div><div class="av" style="${t.glass}">${sv('<circle cx="12" cy="9" r="3.6"/><path d="M5 19.500c1.200-3.300 3.800-5 7-5s5.800 1.700 7 5"/>', c, 21)}</div></div>`;
const chips = (items, on = 0) => `<div class="ch">${items.map((x, i) => `<div style="color:${i === on ? t.bg : t.ink2};background:${i === on ? t.ink : t.soft}">${x[0]}${x[1] ? `<span style="opacity:.62;margin-left:6px">${x[1]}</span>` : ''}</div>`).join('')}</div>`;
const bar = (on = 'Home') => { const it = [['Home', (c) => `<svg width="24" height="24" viewBox="0 0 100 100"><path d="M58 6A46 46 0 1 0 58 94Z" fill="${c}"/><path d="M66 8.500A46 46 0 0 1 66 91.500Z" fill="${c}" opacity=".5"/></svg>`], ['Portfolio', (c) => sv('<rect x="3.500" y="7.500" width="17" height="12" rx="2.500"/><path d="M9 7.500V6a1.500 1.500 0 011.500-1.500h3A1.500 1.500 0 0115 6v1.500M3.500 12.500h17"/>', c)], ['Live', (c) => sv('<circle cx="12" cy="12" r="1.800" fill="' + c + '"/><path d="M8.400 8.400a5 5 0 000 7.200M15.600 8.400a5 5 0 010 7.200M5.600 5.600a9 9 0 000 12.800M18.400 5.600a9 9 0 010 12.800"/>', c)], ['Activity', (c) => sv('<circle cx="12" cy="12" r="8.500"/><path d="M12 7v5H8.500"/>', c)]];
  return `<div class="br"><div class="cap" style="${t.glass}">${it.map(([n, i]) => `<div style="${n === on ? `background:${t.on}` : ''};color:${t.ink}">${i(t.ink)}<span>${n}</span></div>`).join('')}</div><div class="orb" style="${t.glass}">${sv('<circle cx="11" cy="11" r="6.500"/><path d="M16 16l4.500 4.500"/>', t.ink, 26, 2)}</div></div><div class="fade" style="background:linear-gradient(transparent,${t.bg})"></div>`; };
const phone = (body, o = {}) => `<div class="ph" style="background:${t.bg};color:${t.ink}">${body}${o.nobar ? '' : bar(o.on)}<div class="hm" style="background:${t.ink}"></div></div>`;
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
const L = '#A797FF', V = '#5B3FE0', INK = '#0B0B0D', GR = '#4ADE80', RD = '#FF6B6F', DIM = '#26262D';
const money = (v, d = 2) => (v < 0 ? '−' : '') + '$' + Math.abs(v).toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
const p0 = (p) => Math.round(p * 100) + '%';
const chev = sv('<path d="M15 5l-7 7 7 7"/>', '#F4F4F6', 22, 2);
const top = (title, right = '') => `<div class="tp"><div class="bk">${chev}</div><span>${title}</span><div class="rr">${right}</div></div>`;
const big = (label, style = '') => `<div class="cta" style="${style}">${label}</div>`;

// ---------- combos ----------
const leg = (slug, side, name, when) => { const m = D.legs.find((x) => x.slug.startsWith(slug)); return { m, side, name, when, p: Number(m.outcome_prices[side]) }; };
const LEGS = [leg('nfl-hou', 0, 'Texans beat Eagles', 'Fri 1:15 AM'), leg('nba-sas', 0, 'Spurs beat Knicks', 'Fri 9:00 PM'), leg('epl-cry', 0, 'Arsenal beat Crystal Palace', 'Sunday')];
const ALL = LEGS.reduce((a, l) => a * l.p, 1), PAY = 10 / ALL;
const run = LEGS.map((_, i) => LEGS.slice(0, i + 1).reduce((a, l) => a * l.p, 1));

// Each pick keeps only its share of what the last one left. What is still lilac at
// the bottom is the chance that every pick is right.
function narrow(h, state) {
  let y = 0;
  const W = 353, rows = LEGS.map((l, i) => {
    const w = run[i] * W, from = (i ? run[i - 1] : 1) * W, st = state ? state[i] : null, fill = st === 'won' ? '#5B3FE0' : st === 'live' ? '#43358F' : st === 'next' ? '#2C2740' : ['#4B34C0', '#5B3FE0', '#6E54E8'][i];
    const top = y; y += h + 5;
    return `<rect x="0" y="${top}" width="${from}" height="${h}" fill="#1C1C22" rx="3"/><rect x="0" y="${top}" width="${w}" height="${h}" fill="${st ? fill : fill}" rx="3"/>`;
  }).join('');
  return `<div style="position:relative;width:353px;height:${y - 5}px;border-radius:26px;overflow:hidden"><svg width="353" height="${y}" style="position:absolute">${rows}</svg>${LEGS.map((l, i) => `<div class="lg2" style="top:${i * (h + 5)}px;height:${h}px;color:${!state && i === 2 ? '#fff' : '#fff'}"><p>${l.name}</p><span>${state ? ['Won 24–17', 'Q3 · 78–71', l.when][i] : l.when}</span><b>${p0(l.p)}</b></div>`).join('')}</div>`;
}
const S = {};
S.pick = () => { t = DARK;
  const row = (slug, a, b, when, on) => { const m = D.legs.find((x) => x.slug.startsWith(slug)), p = Number(m.outcome_prices[0]);
    const side = (n, v, sel, r) => `<div class="pk" style="flex:${Math.max(.34, v)};background:${sel ? L : '#1E1E24'};color:${sel ? INK : '#F4F4F6'};align-items:${r ? 'flex-end' : 'flex-start'}"><p>${sel ? '✓ ' : ''}${n}</p><b>${r ? 100 - Math.round((1 - v) * 100) + '%' : p0(v)}</b></div>`;
    return `<div style="margin-top:16px"><div class="wh"><span>${when}</span></div><div style="display:flex;gap:5px;border-radius:20px;overflow:hidden">${side(a, p, on === 0)}${side(b, 1 - p, on === 1, 1)}</div></div>`; };
  return phone(`${status()}${top('New combo')}${chips([['All sports'], ['NFL'], ['NBA'], ['Soccer'], ['Esports']], 0)}<div style="padding:0 20px">
   ${row('nfl-hou', 'Texans', 'Eagles', 'NFL · Fri 1:15 AM', 0)}${row('nba-sas', 'Spurs', 'Knicks', 'NBA · Fri 9:00 PM', 0)}${row('nba-phi', '76ers', 'Lakers', 'NBA · Fri')}${row('nba-den', 'Nuggets', 'Warriors', 'NBA · Sat')}${row('nfl-buf', 'Bills', 'Broncos', 'NFL · Sat')}</div>
   <div class="tray" style="${t.glass}"><div><b>2 picks</b><span>Both right: about ${p0(run[1])}</span></div><div class="go">See combo</div></div>`, { nobar: 1 }); };
S.combo = () => { t = DARK; return phone(`${status()}${top('Your combo', '<u>Edit</u>')}<div style="padding:18px 20px 0">${narrow(92)}
   <div class="res"><div style="width:${ALL * 353}px"></div><p>All three right</p><b>about ${p0(ALL)}</b></div>
   <div class="kv" style="margin-top:22px"><span>You pay</span><b>$10</b></div><div class="kv"><span>Pays if all are right</span><b style="color:${GR}">about ${money(PAY, 0)}</b></div><div class="kv"><span>If any one is wrong</span><b>−$10</b></div>
   <p class="nt">One wrong pick loses the whole $10. The exact price comes from live quotes.</p></div>${big('Get a live price')}`, { nobar: 1 }); };
S.quote = () => { t = DARK; const pay = 29.4; return phone(`${status()}${top('Live price')}<div style="padding:34px 20px 0;text-align:center"><p style="font:500 17px AT;color:#A3A3AD">$10 pays</p><h3 style="font:600 92px/1 AD;letter-spacing:-.055em;margin-top:8px">${money(pay)}</h3><p style="font:500 17px AT;color:#A3A3AD;margin-top:12px">if all three are right</p></div>
   <div style="padding:34px 20px 0">${LEGS.map((l) => `<div class="kv"><span style="color:#F4F4F6">${l.name}</span><b style="color:#A3A3AD">${p0(l.p)}</b></div>`).join('')}<div class="kv"><span>Price per share</span><b>${(1000 / pay).toFixed(1)}¢</b></div><div class="kv"><span>Fees</span><b>Included</b></div></div>
   <div style="position:absolute;left:20px;right:20px;bottom:128px"><div style="display:flex;justify-content:space-between;font:500 15px AT;color:#A3A3AD;margin-bottom:10px"><span>Price held for</span><span style="color:#F4F4F6">7 seconds</span></div><div style="height:8px;border-radius:4px;background:${DIM};overflow:hidden"><div style="width:70%;height:100%;background:${L}"></div></div></div>${big('Hold to buy')}`, { nobar: 1 }); };
S.track = () => { t = DARK; return phone(`${status()}${top('3-pick combo', '<u>Sell</u>')}<div style="padding:10px 20px 0"><p style="font:500 16px AT;color:#A3A3AD">Worth now</p><h3 style="font:600 68px/1 AD;letter-spacing:-.05em;margin-top:6px">$16.80</h3><p style="font:500 16px AT;color:${GR};margin:8px 0 24px">▲ $6.80 since you bought</p>
   ${narrow(92, ['won', 'live', 'next'])}<div class="kv" style="margin-top:22px"><span>You paid</span><b>$10.00</b></div><div class="kv"><span>Pays if all are right</span><b>$29.40</b></div><div class="kv"><span>Last match</span><b>Sunday</b></div></div>`, { on: 'Portfolio' }); };

// ---------- perps ----------
const P = (s) => D.perps.find((x) => x.sym === s), NAMES = { BTC: 'Bitcoin', ETH: 'Ethereum', SOL: 'Solana', NVDA: 'Nvidia', SP500: 'S&P 500', GOLD: 'Gold', TSLA: 'Tesla', SILVER: 'Silver', META: 'Meta', AAPL: 'Apple', WTIOIL: 'Oil' };
const px = (v) => '$' + v.toLocaleString('en-US', { minimumFractionDigits: v < 1000 ? 2 : 0, maximumFractionDigits: v < 1000 ? 2 : 0 });
const chg = (x) => (x.mark / x.open - 1) * 100;
const chgT = (v) => `<span style="color:${v >= 0 ? GR : RD}">${v >= 0 ? '▲' : '▼'} ${Math.abs(v).toFixed(1)}%</span>`;
const spark = (k, w, h, c) => { const lo = Math.min(...k), hi = Math.max(...k); return `<svg width="${w}" height="${h}" style="overflow:visible"><path d="${k.map((v, i) => `${i ? 'L' : 'M'}${(i / (k.length - 1) * w).toFixed(1)} ${(h - (v - lo) / (hi - lo || 1) * h).toFixed(1)}`).join('')}" fill="none" stroke="${c}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/></svg>`; };
const BT = P('BTC');
function chart(H, o = {}) {
  const W = 393, R = 74, k = D.btc.map((d) => d[1]).concat(BT.mark), lo = o.lo ?? Math.min(...k), hi = o.hi ?? Math.max(...k), pad = o.lo ? 0 : 16;
  const y = (v) => pad + (H - 2 * pad) * (1 - (v - lo) / (hi - lo)), w = W - R, x = (i) => i / (k.length - 1) * w;
  const ticks = (o.ticks || [47000, 48000, 49000, 50000]).filter((v) => v >= lo && v <= hi).map((v) => `<path d="M20 ${y(v)}H${w}" stroke="#1D1D22"/><text x="${w + 12}" y="${y(v) + 5}" fill="#7A7A85" font-size="13">${px(v)}</text>`).join('');
  return `<svg width="${W}" height="${H}" style="display:block;overflow:visible;font-family:AT;font-weight:500">${ticks}${o.under ? o.under(y, w) : ''}<path d="${k.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(v).toFixed(1)}`).join('')}" fill="none" stroke="${L}" stroke-width="2.5" stroke-linejoin="round"/>${o.over ? o.over(y, w) : ''}<circle cx="${w}" cy="${y(BT.mark)}" r="5.5" fill="${L}" stroke="${INK}" stroke-width="3"/></svg>`;
}
const TB2 = ['Popular', 'New', 'Live', 'Sports', 'Perps', 'Crypto'];
S.list = () => { t = DARK;
  const rows = ['ETH', 'NVDA', 'SP500', 'GOLD', 'SOL', 'TSLA'].map(P).filter(Boolean).map((x) => `<div class="rw" style="border-color:${t.rule};padding:14px 0"><div style="flex:1"><p class="rt">${NAMES[x.sym]}</p><p class="rs" style="color:${t.ink3}">Up to ${x.lev}×</p></div>${spark(x.k, 74, 26, chg(x) >= 0 ? GR : RD)}<div style="width:92px;text-align:right"><p class="rt" style="display:block">${px(x.mark)}</p><p class="rs">${chgT(chg(x))}</p></div></div>`).join('');
  return phone(`${status()}${header()}<div class="tb" style="border-color:${t.rule}">${TB2.map((n) => `<div class="tx" style="color:${n === 'Perps' ? t.ink : t.ink3}">${n}${n === 'Perps' ? `<b style="background:${t.ink}"></b>` : ''}</div>`).join('')}</div>${chips([['All', D.perps.length], ['Crypto'], ['Stocks'], ['Commodities'], ['Indices']], 0)}
   <div style="padding:20px 20px 0;display:flex;justify-content:space-between;align-items:flex-end"><div><p style="font:500 16px AT;color:${t.ink2}">Bitcoin · up to ${BT.lev}×</p><h3 style="font:600 50px/1 AD;letter-spacing:-.045em;margin-top:6px">${px(BT.mark)}</h3></div><p style="font:500 16px AT;padding-bottom:5px">${chgT(chg(BT))}</p></div><div style="margin-top:14px">${chart(148, { ticks: [] }).replace(`width="393"`, 'width="393" viewBox="0 0 334 148" preserveAspectRatio="none"')}</div>
   <div style="padding:14px 20px 0">${rows}</div>`); };
S.market = () => { t = DARK; const f = BT.fund * 100; return phone(`${status()}${top('Bitcoin', sv('<path d="M12 4l2.400 5 5.600.700-4.100 3.800 1.100 5.500-5-2.800-5 2.800 1.100-5.500L4 9.700 9.600 9z"/>', '#F4F4F6', 23))}
   <div style="padding:8px 20px 0"><h3 style="font:600 66px/1 AD;letter-spacing:-.055em">${px(BT.mark)}</h3><p style="font:500 17px AT;margin-top:8px">${chgT(chg(BT))} <span style="color:${t.ink2}">today</span></p></div><div style="margin-top:20px">${chart(270)}</div>
   <div class="rg">${['1H', '1D', '1W', '1M', 'All'].map((x, i) => `<span style="${i === 1 ? `background:${t.ink};color:${INK}` : ''}">${x}</span>`).join('')}</div>
   <div style="padding:16px 20px 0"><div class="kv"><span>Traded today</span><b>$${(BT.vol / 1e6).toFixed(1)}M</b></div><div class="kv"><span>Holding cost, each hour</span><b>${f >= 0 ? 'Longs pay' : 'Shorts pay'} ${Math.abs(f).toFixed(3)}%</b></div><div class="kv"><span>Open positions</span><b>${BT.longs} long, ${BT.shorts} short</b></div></div>
   <div class="duo"><div style="background:#12381F;color:${GR}"><b>Long</b><span>Earns if it rises</span></div><div style="background:#431C20;color:${RD}"><b>Short</b><span>Earns if it falls</span></div></div>`, { nobar: 1 }); };
const LEV = 3, M = 50, MMR = .5 / BT.lev, LIQ = BT.mark * (1 - 1 / LEV) / (1 - MMR), DROP = (1 - LIQ / BT.mark) * 100;
S.ticket = () => { t = DARK; const lo = LIQ - 3600, hi = 53000;
  return phone(`${status()}${top('Long Bitcoin')}<div style="padding:4px 20px 0;display:flex;justify-content:space-between;align-items:flex-end"><h3 style="font:600 82px/1 AD;letter-spacing:-.055em">$${M}</h3><p style="font:500 16px/1.4 AT;color:${t.ink2};text-align:right;padding-bottom:8px">controls<br><span style="color:${t.ink}">$${M * LEV} of Bitcoin</span></p></div>
   <div style="padding:20px 20px 0"><div style="display:flex;justify-content:space-between;font:500 16px AT"><span style="color:${t.ink2}">Leverage</span><span>${LEV}×</span></div><div class="sl"><i style="width:22%"></i><u style="left:22%"></u></div><div style="display:flex;justify-content:space-between;font:500 13px AT;color:${t.ink3};margin-top:8px"><span>1×</span><span>10×</span></div></div>
   <div style="margin-top:20px">${chart(226, { lo, hi, ticks: [], under: (y, w) => `<defs><pattern id="h" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="8" height="8" fill="#2A1417"/><rect width="2.5" height="8" fill="#6E2A30"/></pattern></defs><rect x="0" y="${y(LIQ)}" width="393" height="${226 - y(LIQ)}" fill="url(#h)"/><path d="M0 ${y(LIQ)}H393" stroke="${RD}" stroke-width="2"/><path d="M${w} ${y(BT.mark) + 11}V${y(LIQ) - 6}" stroke="#7A7A85" stroke-width="1.500" stroke-dasharray="3 4"/><text x="20" y="${y(LIQ) - 12}" fill="${RD}" font-size="16">Closed at ${px(LIQ)}</text><text x="${w - 12}" y="${(y(BT.mark) + y(LIQ)) / 2 + 5}" text-anchor="end" fill="#F4F4F6" font-size="16">${DROP.toFixed(0)}% away</text>` })}</div>
   <div style="padding:10px 20px 0"><div class="kv"><span>If Bitcoin rises 5%</span><b style="color:${GR}">+${money(M * LEV * .05)}</b></div><div class="kv"><span>If it falls 5%</span><b style="color:${RD}">${money(-M * LEV * .05)}</b></div><div class="kv"><span>Most you can lose, plus fees</span><b>${money(M)}</b></div></div>${big('Hold to go long')}`, { nobar: 1 }); };
S.position = () => { t = DARK; const entry = 47900, size = 150, gain = size * (BT.mark / entry - 1), liq = entry * (1 - 1 / 3) / (1 - MMR), left = (1 - liq / BT.mark);
  return phone(`${status()}${top('Bitcoin long', '<u>3×</u>')}<div style="padding:8px 20px 0"><p style="font:500 16px AT;color:${t.ink2}">Profit if you close now</p><h3 style="font:600 82px/1 AD;letter-spacing:-.055em;margin-top:6px;color:${GR}">+${money(gain)}</h3><p style="font:500 16px AT;color:${t.ink2};margin-top:10px">on $50, before fees</p></div>
   <div style="margin-top:26px">${chart(196, { ticks: [], over: (y, w) => `<path d="M0 ${y(entry)}H${w}" stroke="#F4F4F6" stroke-width="1.500" stroke-dasharray="2 5"/><text x="${w + 10}" y="${y(entry) + 5}" fill="#F4F4F6" font-size="14">You</text>` })}</div>
   <div style="padding:24px 20px 0"><div style="display:flex;justify-content:space-between;font:500 16px AT"><span>Room before it’s closed</span><span>${(left * 100).toFixed(0)}%</span></div><div class="room"><i></i><u></u></div><div style="display:flex;justify-content:space-between;font:500 14px AT;color:${t.ink2};margin-top:9px"><span style="color:${RD}">${px(liq)}</span><span>Now ${px(BT.mark)}</span></div>
   <div class="kv" style="margin-top:16px"><span>Bought at</span><b>${px(entry)}</b></div><div class="kv"><span>Stop loss</span><b style="color:${L}">Add</b></div></div>
   <div class="duo"><div style="background:${DIM};color:#F4F4F6"><b>Add money</b><span>More room</span></div><div style="background:#F4F4F6;color:${INK}"><b>Close</b><span>Take ${money(M + gain)}</span></div></div>`, { nobar: 1 }); };

const more = `.tp{display:flex;align-items:center;height:56px;padding:0 20px;font:500 17px AT;position:relative}.tp>span{position:absolute;left:0;right:0;text-align:center}.bk{width:42px;height:42px;border-radius:50%;background:#1E1E24;display:grid;place-items:center;z-index:1;margin-left:-4px;padding-right:2px}.rr{margin-left:auto;z-index:1}.rr u{font:500 16px AT;color:#A797FF}
.cta{position:absolute;left:20px;right:20px;bottom:38px;height:62px;border-radius:31px;background:#A797FF;color:#0B0B0D;display:grid;place-items:center;font:600 18px AT;z-index:3}
.kv{display:flex;justify-content:space-between;gap:16px;font:500 16px AT;padding:9px 0}.kv span{color:#A3A3AD}.nt{font:500 15px/1.45 AT;color:#A3A3AD;margin-top:14px}
.lg2{position:absolute;left:0;right:0;padding:0 18px;display:grid;grid-template-columns:1fr auto;align-content:center}.lg2 p{font:500 17px AT}.lg2 span{grid-row:2;font:500 14px AT;color:rgba(255,255,255,.82);margin-top:3px}.lg2 b{grid-row:1/3;grid-column:2;align-self:center;font:600 28px AD;letter-spacing:-.03em}
.res{position:relative;margin-top:5px;padding-top:16px}.res div{height:6px;border-radius:3px;background:#A797FF}.res p{font:500 16px AT;color:#A3A3AD;margin-top:16px}.res b{display:block;font:600 58px/1 AD;letter-spacing:-.05em;margin-top:4px}
.wh{font:500 14px AT;color:#7A7A85;margin-bottom:7px}.pk{height:66px;display:flex;flex-direction:column;justify-content:center;padding:0 16px;min-width:0;border-radius:4px}.pk p{font:500 15px AT;white-space:nowrap}.pk b{font:600 22px/1.15 AD;letter-spacing:-.03em}
.tray{position:absolute;left:14px;right:14px;bottom:30px;height:74px;border-radius:37px;display:flex;align-items:center;justify-content:space-between;padding:0 9px 0 26px;z-index:3}.tray b{display:block;font:500 17px AT}.tray span{font:500 14px AT;color:#C9C9D2}.go{height:56px;border-radius:28px;background:#A797FF;color:#0B0B0D;padding:0 24px;display:grid;place-items:center;font:600 16px AT}
.rg{display:flex;justify-content:space-between;padding:12px 20px 0}.rg span{width:62px;height:36px;border-radius:18px;display:grid;place-items:center;font:500 14px AT;color:#A3A3AD}
.duo{position:absolute;left:20px;right:20px;bottom:38px;display:flex;gap:8px;z-index:3}.duo div{flex:1;height:72px;border-radius:26px;display:flex;flex-direction:column;align-items:center;justify-content:center}.duo b{font:600 19px AT}.duo span{font:500 13.500px AT;opacity:.82;margin-top:2px}
.sl{position:relative;height:8px;border-radius:4px;background:#26262D;margin-top:18px}.sl i{position:absolute;left:0;top:0;bottom:0;border-radius:4px;background:#A797FF}.sl u{position:absolute;top:-11px;width:30px;height:30px;margin-left:-15px;border-radius:50%;background:#F4F4F6}
.room{position:relative;height:12px;margin-top:14px;border-radius:6px;overflow:hidden;background:linear-gradient(90deg,#FF6B6F 0 4px,#0B0B0D 4px 8px,#A797FF 8px)}`;
const when = `${clock(NOW)} UAE time, December 24`;
const BOARDS = {
  combos: ['Combos: several picks, one price', `Every pick keeps only its share of what the last one left, so you see the chance shrink as you add. Real matches and odds at ${when}. The quote and the held combo are samples.`, [
    ['pick', 'Pick', 'Tap a side in two or more matches. The tray keeps the running chance.'],
    ['combo', 'Your combo', 'The lilac left at the bottom is the chance that all of them are right.'],
    ['quote', 'Live price', 'Traders compete to give you a price. It’s held for a few seconds, then you hold to buy.'],
    ['track', 'Follow it', 'Each pick fills in as its match ends. You can ask for a price to sell early.']]],
  perps: ['Perps: trade a price, up or down', `Bitcoin, stocks, gold and more, with no end date. Real prices at ${when}. The amounts and the open position are samples.`, [
    ['list', 'Find', 'A Perps tab on Home, with a filter for each kind of market.'],
    ['market', 'Market', 'The price, the day’s path, what it costs to hold, and two plain choices.'],
    ['ticket', 'Choose your risk', 'Drag the leverage and the red zone moves. It’s the price where your trade is closed and the money is gone.'],
    ['position', 'Your position', 'What you’d get now, and how much room is left.']]],
};
(async () => { const b = await chromium.launch();
  for (const [k, [h, l, items]] of Object.entries(BOARDS)) { if (ONLY && !ONLY.split(',').includes(k)) continue; const p = await b.newPage({ deviceScaleFactor: SCALE });
    p.on('pageerror', (e) => console.log(e.message));
    await p.setContent(`<!doctype html><meta charset="utf-8"><style>${css}${more}</style><h1>${h}</h1><p class="lede">${l}</p><div class="gr">${items.map(([s, n, d]) => `<div>${S[s]()}<div class="cp"><h2>${n}</h2><p>${d}</p></div></div>`).join('')}</div>`);
    await p.evaluate(() => document.fonts.ready); const box = await p.evaluate(() => ({ w: Math.ceil(document.body.getBoundingClientRect().width), h: Math.ceil(document.body.getBoundingClientRect().height) }));
    await p.setViewportSize({ width: box.w, height: box.h }); await p.screenshot({ path: path.join(OUT, `next-${k}.jpg`), type: 'jpeg', quality: 90 }); console.log(k, box.w, box.h); await p.close(); }
  await b.close(); })();
