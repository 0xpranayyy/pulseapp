// Pulse on desktop: previews only. Real markets, chart, order book and scores
// from Polymarket (DATA, written by desktop_fetch.py); account figures are samples.
// Run: DATA=… OUT=… node desktop.js   (ONLY=market,home SCALE=2)
const fs = require('fs'), path = require('path');
const { chromium } = require('playwright');
const D = JSON.parse(fs.readFileSync(process.env.DATA)), OUT = process.env.OUT || '.';
const root = path.join(__dirname, '../../website/public');
const file = (f, t) => `data:${t};base64,${fs.readFileSync(path.join(root, f)).toString('base64')}`;
const pip = (n) => file(`pip/${n}.webp`, 'image/webp');
const pct = (p) => p >= 0.995 ? '>99%' : p < 0.01 ? '<1%' : `${Math.round(p * 100)}%`;
const usd = (n, d = 2) => '$' + n.toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
const big = (n) => n >= 1e6 ? `$${(n / 1e6).toFixed(1)}M` : `$${Math.round(n / 1e3)}K`;
const row = (t) => D.rows.find((r) => r.title.startsWith(t));
const H = D.hero, bids = H.book.bids.map((b) => ({ p: +b.price, s: +b.size })).sort((a, b) => b.p - a.p), asks = H.book.asks.map((b) => ({ p: +b.price, s: +b.size })).sort((a, b) => a.p - b.p);
const bid = bids[0].p, ask = asks[0].p, mid = (bid + ask) / 2;
const hist = H.day.map((h) => ({ t: h.timestamp, p: h.price }));
const last = hist.at(-1).t, before = hist[0].p;
const cents = (p) => `${+(p * 100).toFixed(1)}¢`;

const I = { // one 1.8-weight icon set
  home: '<path d="M4 11l8-7 8 7v8a1 1 0 0 1-1 1h-4v-6H9v6H5a1 1 0 0 1-1-1z"/>', live: '<circle cx="12" cy="12" r="2"/><path d="M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14"/>',
  bag: '<rect x="3.5" y="8" width="17" height="11.5" rx="2.5"/><path d="M8.5 8V6.5a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2V8M3.5 13h17"/>', clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>', star: '<path d="M12 4l2.5 5.2 5.7.8-4.1 4 1 5.7-5.1-2.7-5.1 2.7 1-5.7-4.1-4 5.7-.8z"/>', share: '<path d="M12 15V4M8 7.5L12 3.5l4 4M6 11.5H5v8h14v-8h-1"/>',
  mail: '<rect x="3.5" y="5.5" width="17" height="13" rx="2.5"/><path d="M4.5 7.5l7.5 6 7.5-6"/>', wallet: '<path d="M4 7.5A2.5 2.5 0 0 1 6.500 5H17v3M4 7.500V17a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7a2 2 0 0 0-2-2H5.500"/><circle cx="16.300" cy="13.500" r=".6"/>', grip: '<path d="M8 9l4-4 4 4M8 15l4 4 4-4"/>' };
const ic = (n, s = 20) => `<svg class="ic" width="${s}" height="${s}" viewBox="0 0 24 24">${I[n]}</svg>`;
let ids = 0;
const mark = (s = 26, cut = 62) => { const id = `k${++ids}`; return `<svg width="${s}" height="${s}" viewBox="0 0 100 100"><clipPath id="${id}"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id})"><rect width="${cut - 2.5}" height="100" fill="currentColor"/><rect x="${cut + 2.5}" width="100" height="100" fill="var(--lilac)"/></g></svg>`; };
const cut = (p, was, h = 6) => `<span class="cut" style="height:${h}px"><i style="width:calc(${p * 100}% - 1.5px)"></i><b style="left:calc(${p * 100}% + 1.5px)"></b>${was == null ? '' : `<u style="left:${was * 100}%"></u>`}</span>`;
const spark = (h, w = 132, k = 34) => { if (!h || h.length < 12) return ''; const v = h.map((x) => x.price ?? x.p), lo = Math.min(...v), hi = Math.max(...v), r = Math.max(hi - lo, 0.04), m = (hi + lo) / 2; const pts = v.map((y, i) => `${(i / (v.length - 1) * (w - 6) + 2).toFixed(1)},${(k / 2 - (y - m) / r * (k - 8)).toFixed(1)}`); return `<svg width="${w}" height="${k}"><polyline points="${pts.join(' ')}" fill="none" stroke="var(--line)" stroke-width="1.8" stroke-linejoin="round"/><circle cx="${pts.at(-1).split(',')[0]}" cy="${pts.at(-1).split(',')[1]}" r="2.6" fill="var(--line)"/></svg>`; };
const move = (m) => { const n = Math.round(m * 100); return n ? `<span class="${n > 0 ? 'up' : 'down'}">${n > 0 ? '▲' : '▼'} ${Math.abs(n)}</span>` : '<span class="flat">–</span>'; };

// Sample holdings, valued at the real prices above.
const holds = [['What price will Bitcoin hit in December', 'Yes', 80, 0.52, 'Bitcoin reaches $50,000 in December', mid], ['Which company has best AI', 'Yes', 45, 0.74, 'OpenAI has the best AI model, end of 2026'], ['Fed Decision in January', 'Yes', 40, 0.84, 'Fed raises rates 25 bps in January'], ['Pro Football', 'Yes', 60, 0.34, '49ers win the 2027 championship']]
  .map(([t, side, n, e, name, now]) => { const r = row(t); return { name, side, n, e, now: now ?? r.p, image: r.image, move: r.move }; });
const cash = 120, inPos = holds.reduce((a, h) => a + h.n * h.now, 0), gain = holds.reduce((a, h) => a + h.n * (h.now - h.e), 0);

const watch = [['Fed Decision in January', 'Fed raises 25 bps in January'], ['What price will Bitcoin hit in December', 'Bitcoin at $50,000 in December', mid], ['Which company has best AI', 'OpenAI has the best AI model'], ['Will Tesla sell', 'Tesla sells a Cybercab for $30K'], ['Pro Football', '49ers win the championship'], ['NBA: 2027', 'Spurs win the NBA title'], ['How many gifts', 'Santa delivers 8.2–8.3B gifts']];
const rail = (on) => `<aside class="rail">
  <a class="brand">${mark(26)}Pulse</a>
  <div class="find">${ic('search', 18)}<span>Search markets</span><kbd>/</kbd></div>
  <nav>${[['home', 'Home'], ['live', 'Live'], ['bag', 'Portfolio'], ['clock', 'Activity']].map(([i, n]) => `<a class="${n === on ? 'on' : ''}">${ic(i)}${n}</a>`).join('')}</nav>
  <p class="lab">Watchlist</p>
  <div class="watch">${watch.map(([t, n, p], i) => { const r = row(t), v = p ?? r.p; return `<a class="${on === 'market' && i === 1 ? 'on' : ''}"><span>${n}</span><b>${pct(v)}</b>${cut(v, null, 3)}</a>`; }).join('')}</div>
  <div class="me"><img src="${pip('hello')}"><div><b>alex</b><span>${usd(cash)} cash</span></div></div>
</aside>`;

/// One price axis: the chart's line runs into the cut, and the order book hangs off the same scale.
function axis({ limit, bought, w = 772, h = 470 } = {}) {
  const book = 168, spine = 16, pad = 40, cw = w - book - spine - 14, lo = Math.floor(Math.min(...hist.map((q) => q.p), bid - 0.1) * 100) / 100 - 0.012, hi = Math.ceil(Math.max(...hist.map((q) => q.p), ask + 0.06) * 100) / 100 + 0.012, y = (p) => +(8 + (hi - p) / (hi - lo) * (h - 34)).toFixed(1), base = h - 26;
  const t0 = hist[0].t, x = (t) => pad + (t - t0) / (last - t0) * (cw - pad), pts = hist.map((q) => `${x(q.t).toFixed(1)},${y(q.p)}`).concat(`${cw},${y(mid)}`);
  const sx = cw + 14, line = limit ?? mid, max = Math.max(...bids.slice(0, 7).map((b) => b.s), ...asks.slice(0, 7).map((b) => b.s)), len = (s) => Math.max(3, Math.sqrt(s / max) * 84);
  // Only the biggest orders carry a number, never closer than a line of text.
  const shown = []; for (const b of [...asks.slice(0, 7), ...bids.slice(0, 12)].sort((a, b) => b.s - a.s)) if (b.s >= 1000 && b.p <= hi && b.p >= lo && shown.every((q) => Math.abs(y(q.p) - y(b.p)) >= 18)) shown.push(b);
  const level = (b, k) => b.p <= hi && b.p >= lo ? `<rect x="${sx + spine + 6}" y="${y(b.p) - 4}" width="${len(b.s)}" height="8" rx="2" fill="var(--${k})"/>${shown.includes(b) ? `<text x="${w}" y="${y(b.p) + 4.5}" text-anchor="end" class="bk">${Math.round(b.s).toLocaleString('en-US')}</text>` : ''}` : '';
  const days = []; for (let d = Math.ceil(t0 / 14400) * 14400; d < last - 3000; d += 14400) days.push(d);
  const grid = []; for (let c = Math.ceil(lo * 20) / 20; c < hi; c += 0.05) grid.push(c);
  const topAsk = asks.slice(0, 7).filter((b) => b.p <= hi).at(-1).p, lowBid = bids.slice(0, 12).filter((b) => b.p >= lo).at(-1).p;
  const id = `a${++ids}`;
  return `<svg class="axis" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">
    <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--lilac)" stop-opacity=".20"/><stop offset="1" stop-color="var(--lilac)" stop-opacity="0"/></linearGradient><clipPath id="${id}c"><rect x="${sx}" y="4" width="${spine}" height="${base - 4}" rx="8"/></clipPath></defs>
    ${grid.map((p) => `<line x1="${pad}" x2="${cw}" y1="${y(p)}" y2="${y(p)}" stroke="var(--rule)"/><text x="0" y="${y(p) + 4.5}" class="ax">${Math.round(p * 100)}¢</text>`).join('')}
    ${days.map((d) => `<text x="${x(d)}" y="${h - 4}" text-anchor="middle" class="ax">${new Date(d * 1e3).toLocaleTimeString('en-US', { hour: 'numeric', timeZone: 'America/New_York' })}</text>`).join('')}
    <polygon points="${pad},${base} ${pts.join(' ')} ${cw},${base}" fill="url(#${id})"/>
    <polyline points="${pts.join(' ')}" fill="none" stroke="var(--line)" stroke-width="2.4" stroke-linejoin="round" stroke-linecap="round"/>
    <g clip-path="url(#${id}c)"><rect x="${sx}" y="0" width="${spine}" height="${y(line) - 2.5}" fill="var(--rest)"/><rect x="${sx}" y="${y(line) + 2.5}" width="${spine}" height="${h}" fill="var(--lilac)"/></g>
    ${asks.slice(0, 7).map((b) => level(b, 'askbar')).join('')}${bids.slice(0, 12).map((b) => level(b, 'bidbar')).join('')}
    <text x="${sx + spine + 6}" y="${Math.max(13, y(topAsk) - 14)}" class="ax">For sale</text><text x="${sx + spine + 6}" y="${y(lowBid) + 24}" class="ax">Wanted</text>
    ${limit ? `<line x1="${pad}" x2="${sx + spine}" y1="${y(mid)}" y2="${y(mid)}" stroke="var(--quiet)" stroke-width="1.5" stroke-dasharray="4 5"/><line x1="${pad}" x2="${sx}" y1="${y(limit)}" y2="${y(limit)}" stroke="var(--ink)" stroke-width="1.600"/><g transform="translate(${sx + spine / 2},${y(limit)})"><circle r="19" fill="var(--ink)"/><g transform="translate(-10,-10) scale(.8333)" class="gr">${I.grip}</g></g><g transform="translate(${sx - 92},${y(limit)})"><rect x="-60" y="-17" width="118" height="34" rx="17" fill="var(--ink)"/><text x="-1" y="5.500" text-anchor="middle" class="pill">Buy at ${cents(limit)}</text></g>`
      : `<circle cx="${cw}" cy="${y(mid)}" r="9" fill="var(--lilac)" opacity=".25"/><circle cx="${cw}" cy="${y(mid)}" r="4.500" fill="var(--line)"/>`}
    ${bought ? `<g transform="translate(${cw - 74},${y(mid) - 62})"><rect x="-70" y="-17" width="140" height="34" rx="17" fill="var(--ink)"/><text y="5.500" text-anchor="middle" class="pill">You bought at ${cents(ask)}</text></g>` : ''}
  </svg>`;
}
const strikes = row('What price will Bitcoin hit in December').outs.filter((o) => /↑/.test(o.l) && !/50,000/.test(o.l)).slice(0, 3).concat(row('What price will Bitcoin hit in December').outs.filter((o) => /↓/.test(o.l)).slice(0, 1));
const market = (o = {}) => `<main class="mk">
  <div class="mh"><img src="${H.image}"><div><h1>${H.q}</h1><p class="sub">${big(+H.vol)} traded. Ends Dec 31.</p></div><div class="tools">${ic('star')}${ic('share')}</div></div>
  <div class="fig"><strong>${pct(mid)}</strong><div><span>chance of Yes</span>${(() => { const n = Math.round((mid - before) * 100); return `<span class="${n >= 0 ? 'up' : 'down'}">${n >= 0 ? '▲' : '▼'} ${Math.abs(n)} points in a day</span>`; })()}</div>
  <div class="range">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<a class="${r === '1D' ? 'on' : ''}">${r}</a>`).join('')}</div></div>
  ${axis(o)}
  <div class="under"><section><h3>Other prices this month</h3>${strikes.map((s) => `<div class="st"><span>${s.l.replace('↑ ', 'Up to $').replace('↓ ', 'Down to $')}</span>${cut(s.p, null, 4)}<b>${pct(s.p)}</b></div>`).join('')}</section>
  <section><h3>How it resolves</h3><p>Yes if any Binance one-minute candle for BTC/USDT in December has a high of $50,000 or more. Otherwise No.</p><a class="more">Read the full rules</a></section></div>
</main>`;
const ticket = ({ limit } = {}) => {
  const spend = 25, p = limit ?? ask, n = spend / p, fee = limit ? spend * 0.0024 : spend * 0.0025 + n * 0.01 * p * (1 - p);
  return `<aside class="tk"><div class="tabs"><a class="on">Buy</a><a>Sell</a><span></span><a class="${limit ? '' : 'on'}">Market</a><a class="${limit ? 'on' : ''}">Limit</a></div>
  <div class="seg"><a class="on">Yes <b>${cents(ask)}</b><kbd>Y</kbd></a><a>No <b>${cents(1 - bid)}</b><kbd>N</kbd></a></div>
  <div class="amt">$${spend}<i></i></div>
  <div class="chips">${[5, 10, 25, 100].map((c) => `<a class="${c === spend ? 'on' : ''}">$${c}</a>`).join('')}<a>Max</a></div>
  <div class="win"><span>${limit ? 'Pays if it fills and Yes is right' : 'Pays if Yes is right'}</span><b>${usd(n)}</b><em>+${usd(n - spend)}</em></div>
  <dl><dt>${limit ? 'Your price' : 'Average price'}</dt><dd>${cents(p)}</dd><dt>Shares</dt><dd>${n.toFixed(2)}</dd><dt>Fees, about</dt><dd>${usd(fee)}</dd><dt>Most you can lose</dt><dd>${usd(spend + fee)}</dd></dl>
  <a class="hold">${limit ? `Hold to place at ${cents(limit)}` : 'Hold to buy Yes'}<kbd>Enter</kbd></a>
  <p class="note">${limit ? 'Drag the line on the chart to change your price. The order waits until someone takes it.' : `${usd(cash)} available. Hold the button or the Enter key.`}</p></aside>`;
};
const receipt = () => { const spend = 25, n = spend / ask, fee = spend * 0.0025 + n * 0.01 * ask * (1 - ask); return `<aside class="tk done"><div class="slot"></div><div class="paper"><div class="in">
  <header>${mark(22)}<b>Pulse</b><time>Dec 24, 5:46 PM</time></header>
  <div class="what"><img src="${H.image}"><div><strong>Order filled</strong><em>Yes on “${H.q}”</em></div></div>
  <span class="q">Shares</span><div class="n">${n.toFixed(2)}</div>
  <dl><dt>Average price</dt><dd>${cents(ask)}</dd><dt>Cost</dt><dd>${usd(spend)}</dd><dt>Fees</dt><dd>${usd(fee)}</dd><dt>Pays if Yes is right</dt><dd>${usd(n)}</dd><dt>If it’s wrong</dt><dd>−${usd(spend + fee)}</dd></dl></div></div>
  <img class="cheer" src="${pip('celebrate')}"><div class="after"><a class="hold">Trade again</a><a class="ghost">Share</a></div></aside>`; };

const list = [['Fed Decision in January', 'Will the Fed raise rates 25 bps in January?'], ['What price will Bitcoin hit in 2026', 'Will Bitcoin hit $55,000 in 2026?'], ['Elon Musk # tweets December 18', 'Will Elon Musk post 380–399 times, Dec 18–25?'], ['What price will Bitcoin hit in December', H.q, mid], ['Will Variational', 'Will Variational launch a token by Dec 31?'], ['Pro Football', 'Will the 49ers win the 2027 championship?'], ['Which company has best AI', 'Will OpenAI have the best AI model, end of 2026?'], ['NBA: 2027', 'Will the Spurs win the 2027 NBA title?']];
const games = ['Sam Olszakowski', 'Kylian Collignon', 'Artur Kukasian'].map((n) => D.games.find((g) => g.title.includes(n))).filter(Boolean);
const home = () => `<main class="hm"><div class="hh"><h1>Moving now</h1><div class="cats">${['All', 'Sports', 'Crypto', 'Economy', 'Tech', 'Culture'].map((c, i) => `<a class="${i ? '' : 'on'}">${c}</a>`).join('')}</div></div>
  <div class="games">${games.map((g) => `<a><p><i></i>Tennis, set ${g.period.replace('S', '')}<span>${g.score.split(', ').join('  ')}</span></p>${g.teams.map((t, i) => `<div><span>${t}</span><b>${i ? 100 - Math.round(g.p[0] * 100) : Math.round(g.p[0] * 100)}%</b></div>`).join('')}${cut(g.p[0], null, 6)}</a>`).join('')}</div>
  <div class="tb"><div class="th"><span>Trending</span><span>This week</span><span>Today</span><span>Traded today</span><span>Chance</span></div>
  ${list.map(([t, q, p], i) => { const r = row(t), v = p ?? r.p; return `<a class="tr ${i === 3 ? 'hov' : ''}" style="--p:${v * 100}%"><img src="${r.image}"><span class="tq">${q}</span><span>${spark(r.hist)}</span><span>${move(r.move)}</span><span class="vol">${big(r.vol)}</span><b>${pct(v)}</b></a>`; }).join('')}</div></main>
  <aside class="tk side"><h3>Your money</h3><div class="amt sm">${usd(cash + inPos)}</div><p class="${gain >= 0 ? 'up' : 'down'} g">${gain >= 0 ? '+' : '−'}${usd(Math.abs(gain))} on open positions</p>
  <div class="hl">${holds.map((h) => `<div><span>${h.name}</span><b class="${h.now >= h.e ? 'up' : 'down'}">${h.now >= h.e ? '+' : '−'}${usd(Math.abs(h.n * (h.now - h.e)))}</b>${cut(h.now, h.e, 4)}</div>`).join('')}</div>
  <div class="callc"><img src="${pip('perch')}"><p>Today’s free call</p><strong>Will Ethereum hit $1,750 in 2026?</strong><div><a class="y">Yes</a><a class="nn">No</a></div></div></aside>`;

const portfolio = () => { const tot = cash + inPos; return `<main class="pf"><div class="pt"><div><p class="sub">Portfolio</p><div class="huge">${usd(tot)}</div><p class="${gain >= 0 ? 'up' : 'down'} g">${gain >= 0 ? '+' : '−'}${usd(Math.abs(gain))} on open positions</p></div><div class="btns"><a class="solid">Deposit</a><a class="ghost">Withdraw</a></div></div>
  <div class="split">${holds.map((h, i) => `<div style="flex:${h.n * h.now};opacity:${[1, 0.78, 0.58, 0.42][i]}"></div>`).join('')}<div class="cash" style="flex:${cash}"></div></div>
  <div class="slab">${holds.map((h) => `<div style="flex:${h.n * h.now}"><span>${h.name.split(' ')[0]}</span><b>${usd(h.n * h.now)}</b></div>`).join('')}<div style="flex:${cash}"><span>Cash</span><b>${usd(cash)}</b></div></div>
  <div class="tabs2"><a class="on">Positions</a><a>Open orders</a><a>History</a></div>
  <div class="ph"><span>Market</span><span>Your price to now</span><span>Value</span><span>Profit</span><span>If right</span></div>
  ${holds.map((h, i) => { const g = h.n * (h.now - h.e); return `<div class="pr ${i ? '' : 'hov'}"><img src="${h.image}"><div class="nm"><b>${h.name}</b><span>${h.side}, ${h.n} shares</span></div><div class="gh">${cut(h.now, h.e, 10)}<p><span>${cents(h.e)}</span><span>${cents(h.now)}</span></p></div><b>${usd(h.n * h.now)}</b><b class="${g >= 0 ? 'up' : 'down'}">${g >= 0 ? '+' : '−'}${usd(Math.abs(g))}</b><b>${i ? usd(h.n) : '<a class="sell">Sell</a>'}</b></div>`; }).join('')}
  <p class="key"><u></u>The dashed line is the price you paid. Lilac past it is profit.</p></main>`; };

const google = '<svg width="20" height="20" viewBox="0 0 48 48"><path fill="#4285F4" d="M45.100 24.500c0-1.600-.1-3.100-.4-4.500H24v8.500h11.800a10 10 0 0 1-4.400 6.600v5.500h7.100c4.200-3.800 6.600-9.500 6.600-16.100z"/><path fill="#34A853" d="M24 46c5.900 0 10.900-2 14.500-5.300l-7.100-5.500c-2 1.300-4.500 2.100-7.400 2.100-5.700 0-10.500-3.900-12.300-9H4.400v5.700A22 22 0 0 0 24 46z"/><path fill="#FBBC05" d="M11.700 28.200a13 13 0 0 1 0-8.400v-5.700H4.400a22 22 0 0 0 0 19.800z"/><path fill="#EA4335" d="M24 10.800c3.200 0 6.100 1.100 8.400 3.300l6.300-6.300A22 22 0 0 0 4.400 14.100l7.300 5.700c1.800-5.200 6.600-9 12.300-9z"/></svg>';
const apple = '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><path d="M16.700 12.700c0-2.500 2-3.700 2.100-3.800-1.200-1.700-3-1.900-3.600-1.900-1.500-.2-3 .9-3.800.9s-2-.9-3.300-.9c-1.700 0-3.200 1-4.100 2.500-1.800 3-.5 7.500 1.200 10 .9 1.200 1.900 2.600 3.200 2.500 1.300-.1 1.800-.8 3.300-.8s2 .8 3.400.8c1.400 0 2.300-1.200 3.100-2.400 1-1.400 1.400-2.800 1.400-2.800-.1-.1-2.900-1.100-2.900-4.100zM14.300 5.400c.7-.8 1.100-2 1-3.100-1 0-2.200.7-2.900 1.500-.6.7-1.200 1.900-1 3 1.100.1 2.200-.6 2.900-1.400z"/></svg>';
const signin = () => `<div class="si" style="--c:${mid * 100}%"><div class="l"><a class="brand">${mark(28)}Pulse</a><h1>Trade what happens next.</h1><div class="qn"><strong>${pct(mid)}</strong><p>${H.q}<br><span>Live on Polymarket</span></p></div></div>
  <div class="r"><h2>Sign in</h2><a class="b dark">${apple}Continue with Apple</a><a class="b">${google}Continue with Google</a><a class="b">${ic('mail')}Continue with email</a>
  <p class="or">Already trade on Polymarket?</p><a class="b line">${ic('wallet')}Connect your wallet</a><p class="fine">You approve Pulse once. It can place trades, but it can’t withdraw your money.</p><p class="fine">Use the same sign-in as on your iPhone to see the same account.</p></div></div>`;

const css = `@font-face{font-family:Display;src:url(${file('AlloDisplay-SemiBold.woff2', 'font/woff2')})}@font-face{font-family:Text;src:url(${file('AlloText-Medium.woff2', 'font/woff2')})}
:root{--bg:#0b0b0d;--ink:#f4f4f6;--soft:#b9b9c4;--quiet:#8d8d99;--rule:rgba(244,244,246,.1);--fill:rgba(244,244,246,.07);--lilac:#a797ff;--line:#a797ff;--rest:#33333b;--up:#4ade80;--down:#ff8a8d;--askbar:#4b4b56;--bidbar:rgba(167,151,255,.62);--on:#0b0b0d}
.light{--bg:#f7f7f9;--ink:#0b0b0d;--soft:#4d4d57;--quiet:#6c6c78;--rule:rgba(11,11,13,.1);--fill:rgba(11,11,13,.055);--lilac:#a797ff;--line:#6d4aff;--rest:#cfcfd8;--up:#0c7a3d;--down:#c4282d;--askbar:#bcbcc8;--bidbar:rgba(125,100,255,.5);--on:#f4f4f6}
*{box-sizing:border-box;margin:0;font-weight:400;font-style:normal;text-decoration:none}body{width:1440px;height:900px;overflow:hidden;background:var(--bg);color:var(--ink);font:15px/1.4 Text;display:flex;-webkit-font-smoothing:antialiased;font-variant-numeric:tabular-nums}
h1,h2,h3,.amt,.huge,strong{font-family:Display;letter-spacing:-.04em;line-height:1.04}h3{font-size:18px;letter-spacing:-.025em}.ic{fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;flex:none}.up{color:var(--up)}.down{color:var(--down)}.flat{color:var(--quiet)}
kbd{font:12px/1 Text;color:var(--quiet);border:1px solid var(--rule);border-radius:6px;padding:4px 7px}
.rail{width:256px;padding:24px 16px 18px;border-right:1px solid var(--rule);display:flex;flex-direction:column;flex:none}.brand{display:flex;align-items:center;gap:10px;font:25px/1 Display;letter-spacing:-.045em;padding:0 10px}
.find{display:flex;align-items:center;gap:9px;height:42px;border-radius:21px;background:var(--fill);color:var(--quiet);padding:0 9px 0 14px;margin:24px 0 14px}.find kbd{margin-left:auto}
nav a{display:flex;gap:12px;align-items:center;height:42px;padding:0 12px;border-radius:21px;color:var(--soft);font-size:16px}nav .on{color:var(--ink);background:var(--fill)}.lab{color:var(--quiet);font-size:14px;padding:22px 12px 6px}
.watch a{position:relative;display:grid;grid-template-columns:1fr auto;gap:10px;padding:9px 12px 12px;border-radius:12px;font-size:14px;color:var(--soft)}.watch a span:first-child{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.watch b{color:var(--ink)}.watch .cut{position:absolute!important;left:12px;right:12px;bottom:4px;width:auto}.watch .on{background:var(--fill);color:var(--ink)}
.me{margin-top:auto;display:flex;gap:10px;align-items:center;padding:0 8px}.me img{width:42px;height:42px;border-radius:50%;background:var(--fill);object-fit:cover}.me b,.me span{display:block;line-height:1.3}.me span{color:var(--quiet);font-size:14px}
.cut{position:relative;display:block;width:100%;border-radius:9px;overflow:hidden}.cut i{position:absolute;inset:0 auto 0 0;background:var(--lilac)}.cut b{position:absolute;inset:0 0 0 auto;background:var(--rest)}.cut u{position:absolute;top:0;bottom:0;border-left:2px dashed var(--ink)}
main{flex:1;min-width:0;padding:30px 32px 0}
.mh{display:flex;gap:16px;align-items:center}.mh img{width:54px;height:54px;border-radius:14px}.mh h1{font-size:31px}.sub{color:var(--quiet);margin-top:5px}.tools{margin-left:auto;display:flex;gap:18px;color:var(--soft)}
.fig{display:flex;align-items:flex-end;gap:16px;margin:26px 0 14px}.fig strong{font-size:92px;line-height:.8;letter-spacing:-.06em}.fig div span{display:block;line-height:1.42}.fig>div:nth-child(2){font-size:16px;margin-bottom:-5px}.range{margin-left:auto;display:flex;gap:4px}.range a{padding:7px 12px;border-radius:16px;color:var(--quiet);font-size:14px}.range .on{background:var(--lilac);color:#0b0b0d}
.axis{display:block}.ax{font:13px Text;fill:var(--quiet)}.bk{font:13px Text;fill:var(--soft)}.pill{font:15px Text;fill:var(--bg)}.gr{fill:none;stroke:var(--bg);stroke-width:2.400;stroke-linecap:round;stroke-linejoin:round}
.under{display:grid;grid-template-columns:1fr 1fr;gap:44px;border-top:1px solid var(--rule);margin-top:20px;padding-top:20px}.under h3{margin-bottom:12px}.under p{color:var(--soft)}.st{display:grid;grid-template-columns:136px 1fr 42px;gap:14px;align-items:center;height:31px;color:var(--soft)}.st b{color:var(--ink);text-align:right}.more{display:inline-block;margin-top:10px;border-bottom:1.5px solid var(--lilac)}
.tk{width:348px;flex:none;border-left:1px solid var(--rule);padding:28px 26px;position:relative}.tabs{display:flex;gap:18px;font-size:16px;color:var(--quiet)}.tabs span{flex:1}.tabs .on{color:var(--ink)}
.seg{display:flex;background:var(--fill);border-radius:29px;padding:5px;margin-top:22px}.seg a{flex:1;height:48px;border-radius:24px;display:flex;align-items:center;justify-content:center;gap:7px;font-size:16px;color:var(--soft)}.seg .on{background:var(--lilac);color:#0b0b0d}.seg .on kbd{color:#0b0b0d;border-color:rgba(11,11,13,.3)}
.amt{font-size:104px;letter-spacing:-.06em;line-height:1;margin:26px 0 16px;display:flex;align-items:center}.amt i{width:3px;height:74px;background:var(--line);border-radius:2px;margin-left:8px}.amt.sm{font-size:52px;margin:8px 0 6px}
.chips{display:flex;gap:6px}.chips a{flex:1;height:38px;border-radius:19px;display:grid;place-items:center;box-shadow:inset 0 0 0 1px var(--rule);color:var(--soft);font-size:15px}.chips .on{color:var(--ink);box-shadow:inset 0 0 0 1.5px var(--ink)}
.win{display:grid;grid-template-columns:1fr auto;align-items:end;margin-top:30px}.win span{grid-column:1/3;color:var(--soft)}.win b{font:42px/1.1 Display;letter-spacing:-.045em}.win em{color:var(--up);font-size:17px;padding-bottom:6px}
dl{display:grid;grid-template-columns:1fr auto;margin-top:16px}dt,dd{padding:9px 0;border-top:1px solid var(--rule)}dt{color:var(--soft)}dd{text-align:right}
.hold{height:60px;border-radius:30px;background:var(--ink);color:var(--bg);display:flex;align-items:center;justify-content:center;gap:12px;font-size:17px;margin-top:20px}.hold kbd{color:inherit;border-color:currentColor;opacity:.6}.note{color:var(--quiet);font-size:14px;margin-top:14px;line-height:1.45}
.done{overflow:hidden}.slot{height:22px;border-radius:11px;background:#1d1d22;box-shadow:inset 0 1px 0 rgba(255,255,255,.2),inset 0 -6px 0 -3px #000;position:relative;z-index:2;margin:6px -6px 0}.paper{margin:-9px 12px 0;filter:drop-shadow(0 16px 18px rgba(0,0,0,.4))}.in{background:#fffefa;color:#0b0b0d;padding:32px 22px 34px;--rule:#e8e6de;--soft:#56565f;-webkit-mask:conic-gradient(from -45deg at bottom,#0000,#000 1deg 89deg,#0000 90deg) 50%/11px 100%}
.in header{display:flex;gap:8px;align-items:center;font:21px/1 Display;letter-spacing:-.04em}.in time{margin-left:auto;font:13px Text;color:#6b6b74;letter-spacing:0}.what{display:flex;gap:12px;align-items:center;margin:20px 0 16px;padding:16px 0;border-block:1.5px dashed #d9d7cf}.what img{width:46px;height:46px;border-radius:12px}.what strong{font-size:22px;display:block;letter-spacing:-.03em}.what em{display:block;color:#56565f;font-size:14px;line-height:1.35;margin-top:3px}.q{color:#6b6b74}.n{font:62px/1 Display;letter-spacing:-.055em}
.cheer{position:absolute;width:132px;left:50%;margin-left:-66px;bottom:70px}.after{position:absolute;z-index:1;left:26px;right:26px;bottom:28px;display:flex;gap:8px}.after a{flex:1}.after .hold{margin:0;height:54px}.ghost{height:54px;border-radius:27px;display:grid;place-items:center;box-shadow:inset 0 0 0 1.5px var(--rule);font-size:16px;padding:0 24px}
.hh{display:flex;align-items:end;justify-content:space-between}.hh h1{font-size:48px;letter-spacing:-.05em}.cats{display:flex;gap:2px}.cats a{padding:8px 13px;border-radius:18px;color:var(--soft)}.cats .on{background:var(--fill);color:var(--ink)}
.games{display:grid;grid-template-columns:repeat(3,1fr);gap:28px;margin:28px 0 30px}.games p{display:flex;align-items:center;gap:7px;color:var(--quiet);font-size:14px;margin-bottom:10px;white-space:pre}.games p i{width:7px;height:7px;border-radius:50%;background:var(--up)}.games p span{margin-left:auto;color:var(--ink)}.games div{display:flex;justify-content:space-between;font-size:17px;line-height:1.6}.games .cut{margin-top:10px}
.th,.tr{display:grid;grid-template-columns:minmax(0,1fr) 132px 60px 96px 74px;gap:18px;align-items:center}.th{color:var(--quiet);font-size:14px;padding-bottom:10px}.th span:nth-child(n+3){text-align:right}.tr{position:relative;grid-template-columns:40px minmax(0,1fr) 132px 60px 96px 74px;height:67px;border-top:1px solid var(--rule);isolation:isolate}.tr::after{content:"";position:absolute;left:0;bottom:0;height:2px;width:var(--p);background:var(--lilac)}.tr.hov::before{content:"";position:absolute;z-index:-1;inset:0 auto 0 0;width:var(--p);background:var(--lilac);opacity:.2}.tr img{width:40px;height:40px;border-radius:10px}.tr.hov img{translate:10px}.tr.hov .tq{translate:10px}.tq{font-size:17px;line-height:1.25}.tr span:nth-child(n+4){text-align:right}.vol{color:var(--soft)}.tr b{font:29px/1 Display;letter-spacing:-.045em;text-align:right}
.side h3{color:var(--soft);font:15px Text;letter-spacing:0}.g{font-size:16px}.hl{margin-top:24px}.hl>div{display:grid;grid-template-columns:1fr auto;gap:6px 14px;padding:12px 0 14px;border-top:1px solid var(--rule)}.hl span:first-child{line-height:1.3}.hl .cut{grid-column:1/3}
.callc{position:absolute;left:26px;right:26px;bottom:26px;background:var(--lilac);color:#0b0b0d;border-radius:28px;padding:58px 20px 18px}.callc img{position:absolute;width:150px;top:-92px;left:50%;margin-left:-70px}.callc strong{display:block;font-size:23px;letter-spacing:-.035em;margin:4px 0 16px;line-height:1.12}.callc div{display:flex;gap:8px}.callc a{flex:1;height:48px;border-radius:24px;display:grid;place-items:center;font-size:16px;background:#0b0b0d;color:#4ade80}.callc .nn{color:#ff8a8d}
.pf{padding:36px 56px 0}.pt{display:flex;justify-content:space-between;align-items:flex-end}.huge{font-size:104px;letter-spacing:-.06em;line-height:.98;margin:2px 0 8px}.btns{display:flex;gap:8px}.solid{height:54px;border-radius:27px;background:var(--ink);color:var(--bg);display:grid;place-items:center;padding:0 30px;font-size:16px}
.split{display:flex;gap:4px;height:64px;margin-top:34px;border-radius:32px;overflow:hidden}.split div{background:var(--lilac)}.split .cash{background:var(--ink)}.slab{display:flex;gap:4px;margin-top:12px}.slab div{min-width:0;padding-left:4px}.slab span{display:block;color:var(--quiet);font-size:14px}
.tabs2{display:flex;gap:26px;font:23px/1 Display;letter-spacing:-.035em;color:var(--quiet);margin:42px 0 20px}.tabs2 .on{color:var(--ink)}.ph,.pr{display:grid;grid-template-columns:minmax(0,1fr) 250px 100px 100px 90px;gap:28px;align-items:center}.ph{color:var(--quiet);font-size:14px;padding-bottom:10px}.ph span:nth-child(n+3),.pr>b{text-align:right}.pr{grid-template-columns:44px minmax(0,1fr) 250px 100px 100px 90px;height:80px;border-top:1px solid var(--rule);font-size:17px}.pr .nm{margin-left:-12px}.pr img{width:44px;height:44px;border-radius:11px}.nm b,.nm span{display:block;line-height:1.35}.nm span{color:var(--quiet);font-size:14px}.gh p{display:flex;justify-content:space-between;font-size:14px;color:var(--soft);margin-top:7px}.sell{display:inline-grid;place-items:center;height:40px;width:78px;border-radius:20px;background:var(--ink);color:var(--bg);font-size:15px}.key{color:var(--quiet);font-size:14px;margin-top:18px;display:flex;align-items:center;gap:10px}.key u{height:14px;border-left:2px dashed var(--ink)}
.si{position:relative;width:1440px;height:900px;background:#0b0b0d;color:#0b0b0d;--lilac:#7d68f0}.si .l{position:absolute;inset:0 auto 0 0;width:calc(var(--c) - 7px);background:#f4f4f6;padding:36px 48px}.si .r{position:absolute;inset:0 0 0 auto;width:calc(100% - var(--c) - 7px);background:#a797ff;padding:0 64px;display:flex;flex-direction:column;justify-content:center}.si h1{font-size:138px;letter-spacing:-.06em;line-height:.88;margin-top:76px}.si .brand{padding:0;font-size:28px}.qn{position:absolute;left:48px;right:48px;bottom:44px;display:flex;justify-content:space-between;align-items:flex-end}.qn strong{order:2;font-size:112px;line-height:.8;letter-spacing:-.06em}.qn p{font-size:20px;line-height:1.4}.qn span{color:#5f5f6a;font-size:16px}.si h2{font-size:52px;margin-bottom:26px}.b{height:58px;border-radius:29px;background:#fff;display:flex;align-items:center;justify-content:center;gap:12px;font-size:17px;margin-bottom:10px}.b.dark{background:#0b0b0d;color:#fff}.b.line{background:none;box-shadow:inset 0 0 0 1.5px #0b0b0d;margin-bottom:0}.or{margin:28px 0 12px;font-size:16px}.fine{font-size:15px;line-height:1.45;margin-top:14px;color:#24203f}`;
const S = {
  signin: ['', signin], home: ['', () => rail('Home') + home()], market: ['', () => rail('market') + market() + ticket()], limit: ['', () => rail('market') + market({ limit: 0.58 }) + ticket({ limit: 0.58 })],
  filled: ['', () => rail('market') + market({ bought: true }) + receipt()], portfolio: ['', () => rail('Portfolio') + portfolio()], light: ['light', () => rail('market') + market() + ticket()],
};
(async () => { const b = await chromium.launch(); const only = process.env.ONLY?.split(',');
  await Promise.all(Object.entries(S).filter(([n]) => !only || only.includes(n)).map(async ([n, [cls, fn]]) => {
    const p = await b.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: +(process.env.SCALE || 1) });
    await p.setContent(`<!doctype html><meta charset="utf-8"><style>${css}</style><body class="${cls}">${fn()}</body>`); await p.evaluate(() => document.fonts.ready); await p.waitForTimeout(150);
    const over = await p.evaluate(() => [...document.querySelectorAll('main,.tk,.rail')].map((e) => e.className + ':' + (e.scrollHeight - e.clientHeight) + '/' + (e.scrollWidth - e.clientWidth)).join(' '));
    await p.screenshot({ path: `${OUT}/pulse-desktop-${n}.png` }); console.log(n, over); }));
  await b.close(); })();
