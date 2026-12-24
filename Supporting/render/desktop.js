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
  mail: '<rect x="3.5" y="5.5" width="17" height="13" rx="2.5"/><path d="M4.5 7.5l7.5 6 7.5-6"/>', wallet: '<path d="M4 7.5A2.5 2.5 0 0 1 6.500 5H17v3M4 7.500V17a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7a2 2 0 0 0-2-2H5.500"/><circle cx="16.300" cy="13.500" r=".6"/>', up: '<path d="M7 14l5-5 5 5"/>', grip: '<path d="M8 9l4-4 4 4M8 15l4 4 4-4"/>' };
const ic = (n, s = 20) => `<svg class="ic" width="${s}" height="${s}" viewBox="0 0 24 24">${I[n]}</svg>`;
let ids = 0;
const mark = (s = 26, cut = 62) => { const id = `k${++ids}`; return `<svg width="${s}" height="${s}" viewBox="0 0 100 100"><clipPath id="${id}"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id})"><rect width="${cut - 2.5}" height="100" fill="currentColor"/><rect x="${cut + 2.5}" width="100" height="100" fill="var(--lilac)"/></g></svg>`; };
const spark = (h, w = 132, k = 34) => { if (!h || h.length < 12) return ''; const v = h.map((x) => x.price ?? x.p), lo = Math.min(...v), hi = Math.max(...v), r = Math.max(hi - lo, 0.04), m = (hi + lo) / 2; const pts = v.map((y, i) => `${(i / (v.length - 1) * (w - 6) + 2).toFixed(1)},${(k / 2 - (y - m) / r * (k - 8)).toFixed(1)}`); return `<svg width="${w}" height="${k}"><polyline points="${pts.join(' ')}" fill="none" stroke="var(--line)" stroke-width="1.8" stroke-linejoin="round"/><circle cx="${pts.at(-1).split(',')[0]}" cy="${pts.at(-1).split(',')[1]}" r="2.6" fill="var(--line)"/></svg>`; };

const move = (m) => { const n = Math.round(m * 100); return n ? `<span class="${n > 0 ? 'up' : 'down'}">${n > 0 ? '▲' : '▼'} ${Math.abs(n)}</span>` : '<span class="flat">0</span>'; };
const at = new Date(last * 1e3).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZone: 'America/New_York' });
const dayMove = mid - before, noAsk = 1 - bid;

// Sample holdings, valued at the real prices above.
const holds = [['What price will Bitcoin hit in December', 80, 0.52, 'Bitcoin reaches $50,000 in December', 'Bitcoin', mid], ['Which company has best AI', 45, 0.74, 'OpenAI ends 2026 with the best AI model', 'OpenAI'], ['Fed Decision in January', 40, 0.84, 'Fed raises rates 25 bps in January', 'Fed'], ['Pro Football', 60, 0.34, '49ers win the 2027 championship', '49ers']]
  .map(([t, n, e, name, short, now]) => { const r = row(t); return { name, short, n, e, now: now ?? r.p, image: r.image }; });
const cash = 120, inPos = holds.reduce((a, h) => a + h.n * h.now, 0), gain = holds.reduce((a, h) => a + h.n * (h.now - h.e), 0);
const signed = (v) => `${v >= 0 ? '+' : '−'}${usd(Math.abs(v))}`, tone = (v) => v >= 0 ? 'up' : 'down';

const watch = [['Fed Decision in January', 'Fed hike, January'], ['What price will Bitcoin hit in December', 'Bitcoin at $50,000', mid], ['Which company has best AI', 'Best AI: OpenAI'], ['Will Tesla sell', 'Tesla Cybercab'], ['Pro Football', '49ers champions'], ['NBA: 2027', 'Spurs champions']];
const rail = (on, slim) => slim ? `<aside class="rail slim"><a class="brand">${mark(28)}</a><a class="ico">${ic('search', 21)}</a>${[['home', 'Home'], ['live', 'Live'], ['bag', 'Portfolio'], ['clock', 'Activity']].map(([i]) => `<a class="ico">${ic(i, 21)}</a>`).join('')}<div class="me"><img src="${pip('hello')}"></div></aside>` : `<aside class="rail">
  <a class="brand">${mark(28)}Pulse</a>
  <div class="find">${ic('search', 18)}<span>Search</span><kbd>/</kbd></div>
  <nav>${[['home', 'Home'], ['live', 'Live'], ['bag', 'Portfolio'], ['clock', 'Activity']].map(([i, n]) => `<a class="${n === on ? 'on' : ''}">${ic(i)}${n}</a>`).join('')}</nav>
  <p class="lab">Watchlist</p>
  <div class="watch">${watch.map(([t, n, p], i) => { const v = p ?? row(t).p; return `<a class="${on === 'market' && i === 1 ? 'on' : ''}">${mark(18, Math.min(86, Math.max(14, 100 - v * 100)))}<span>${n}</span><b>${pct(v)}</b></a>`; }).join('')}</div>
  <div class="me"><img src="${pip('hello')}"><div><b>alex</b><span>${usd(cash)} cash</span></div></div>
</aside>`;

/// The chart is the Pulse mark drawn through time: lilac under the price, the
/// other side above it, and a gap where the price was. Its right edge is now,
/// and the order book hangs off that edge at the same prices.
function axis({ limit, bought, side = 'yes', w = 774, h = 456 } = {}) {
  const book = 158, pad = 40, cw = w - book, base = h - 28, vals = hist.map((q) => q.p);
  const lo = Math.min(...vals, bid - 0.1) - 0.045, hi = Math.max(...vals, ask + 0.06) + 0.012, y = (p) => +((hi - p) / (hi - lo) * base).toFixed(1);
  const t0 = hist[0].t, x = (t) => pad + (t - t0) / (last - t0) * (cw - pad - 22);
  const line = [`${pad - 4},${y(vals[0])}`, ...hist.map((q) => `${x(q.t).toFixed(1)},${y(q.p)}`), `${cw - 22},${y(mid)}`, `${cw + 4},${y(mid)}`].join(' ');
  const levels = [...asks.map((b) => ({ ...b, k: 'ask' })), ...bids.map((b) => ({ ...b, k: 'bid' }))].filter((b) => b.p < hi - 0.004 && b.p > lo + 0.01);
  const max = Math.max(...levels.map((b) => b.s)), len = (n) => Math.max(4, Math.sqrt(n / max) * 92), step = base / ((hi - lo) * 100);
  const shown = []; for (const b of [...levels].sort((a, c) => c.s - a.s)) if (shown.length < 5 && b.s >= 1000 && shown.every((q) => Math.abs(y(q.p) - y(b.p)) >= 20)) shown.push(b);
  const hours = []; for (let d = Math.ceil(t0 / 14400) * 14400; d < last - 3000; d += 14400) hours.push(d);
  const grid = []; for (let c = Math.ceil(lo * 10) / 10; c < hi; c += 0.1) grid.push(c);
  const id = `a${++ids}`, yes = side === 'yes';
  return `<svg class="axis" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">
    <clipPath id="${id}"><rect x="${pad}" width="${cw - pad}" height="${base}" rx="22"/></clipPath>
    <g clip-path="url(#${id})"><polygon points="${pad - 4},-4 ${line} ${cw + 4},-4" fill="var(--${yes ? 'above' : 'ink'})"/><polygon points="${pad - 4},${h} ${line} ${cw + 4},${h}" fill="var(--${yes ? 'lilac' : 'above'})"/><polyline points="${line}" fill="none" stroke="var(--bg)" stroke-width="6" stroke-linejoin="round"/></g>
    ${grid.map((p) => `<text x="0" y="${Math.max(12, y(p) + 5)}" class="ax">${Math.round(p * 100)}¢</text>`).join('')}
    ${hours.map((d) => `<text x="${x(d)}" y="${h - 5}" text-anchor="middle" class="ax">${new Date(d * 1e3).toLocaleTimeString('en-US', { hour: 'numeric', timeZone: 'America/New_York' })}</text>`).join('')}
    ${levels.map((b) => `<rect x="${cw + 6}" y="${y(b.p) - step / 2 + 1}" width="${len(b.s)}" height="${step - 2}" rx="2.5" fill="var(--${b.k}bar)"/>${shown.includes(b) ? `<text x="${cw + 14 + len(b.s)}" y="${y(b.p) + 4.5}" class="bk">${(b.s / 1e3).toFixed(1)}K</text>` : ''}`).join('')}
    <text x="${cw + 8}" y="${base - 5}" class="ax">Order book</text>
    ${limit ? `<line x1="${pad}" x2="${cw}" y1="${y(limit)}" y2="${y(limit)}" stroke="var(--bg)" stroke-width="7"/><line x1="${pad}" x2="${cw}" y1="${y(limit)}" y2="${y(limit)}" stroke="var(--ink)" stroke-width="2.500"/>
      <g transform="translate(${cw},${y(limit)})"><rect x="-150" y="-23" width="174" height="46" rx="23" fill="var(--bg)"/><rect x="-146" y="-19" width="166" height="38" rx="19" fill="var(--ink)"/><text x="-126" y="5.500" class="pill">Buy at ${cents(limit)}</text><g transform="translate(-8,-11) scale(.92)" class="gr">${I.grip}</g></g>`
      : `<circle cx="${cw}" cy="${y(mid)}" r="9" fill="var(--bg)"/><circle cx="${cw}" cy="${y(mid)}" r="5.500" fill="var(--${yes ? 'ink' : 'lilac'})"/>`}
    ${bought ? `<g transform="translate(${cw - 100},${y(mid) + 42})"><rect x="-74" y="-19" width="148" height="38" rx="19" fill="var(--on)"/><text y="5.500" text-anchor="middle" class="pill inv">You bought at ${cents(ask)}</text></g>` : ''}
  </svg>`;
}
const strikes = row('What price will Bitcoin hit in December').outs.filter((o) => /↑/.test(o.l) && !/50,000/.test(o.l)).slice(0, 3).concat(row('What price will Bitcoin hit in December').outs.filter((o) => /↓/.test(o.l)).slice(0, 1));
const strikeName = (l) => l.replace('↑ ', 'Up to $').replace('↓ ', 'Down to $');
const market = (o = {}) => { const no = o.side === 'no', n = Math.round((no ? -1 : 1) * dayMove * 100); return `<main class="mk">
  <div class="mh"><img src="${H.image}"><div><h1>${H.q}</h1><p class="sub">${big(+H.vol)} traded, ends Dec 31</p></div><div class="tools">${ic('star', 22)}${ic('share', 22)}</div></div>
  <div class="fig"><strong>${pct(no ? 1 - mid - 0.0001 : mid)}</strong><div><span>chance of ${no ? 'No' : 'Yes'}</span><span class="${tone(n)}">${n >= 0 ? 'up' : 'down'} ${Math.abs(n)} points in a day</span></div>
  <div class="range">${['1H', '1D', '1W', '1M', 'All'].map((r) => `<a class="${r === '1D' ? 'on' : ''}">${r}</a>`).join('')}</div></div>
  ${axis(o)}
  <div class="under"><section><h3>Other prices this month</h3>${strikes.map((s) => `<div class="st"><span>${strikeName(s.l)}</span><b>${pct(s.p)}</b></div>`).join('')}</section>
  <section><h3>How it resolves</h3><p>Yes if any one-minute BTC/USDT candle on Binance has a high of $50,000 or more before the end of December.</p><a class="more">Read the full rules</a></section></div>
</main>`; };
/// The price explains itself: your money is the filled side of the cut, what you'd win is the rest.
const ticket = ({ limit, side = 'yes' } = {}) => {
  const no = side === 'no', S1 = no ? 'No' : 'Yes', spend = 25, p = limit ?? (no ? noAsk : ask), n = spend / p, fee = limit ? spend * 0.0024 : spend * 0.0025 + n * 0.01 * p * (1 - p);
  return `<aside class="tk"><div class="tabs"><a class="on">Buy</a><a>Sell</a><span></span><a class="${limit ? '' : 'on'}">Market</a><a class="${limit ? 'on' : ''}">Limit</a></div>
  <div class="seg"><a class="${no ? '' : 'on'}">Yes <b>${cents(ask)}</b><kbd>Y</kbd></a><a class="${no ? 'on nay' : ''}">No <b>${cents(noAsk)}</b><kbd>N</kbd></a></div>
  <div class="amt">$${spend}<i></i></div>
  <div class="chips">${[5, 10, 25, 100].map((c) => `<a class="${c === spend ? 'on' : ''}">$${c}</a>`).join('')}<a>Max</a></div>
  <p class="pl">Pays <b>${usd(n)}</b> if ${S1} is right</p>
  <div class="pay ${no ? 'nay' : ''}"><div style="flex:${p}"><span>You pay</span><b>$${spend}</b></div><div style="flex:${1 - p}"><span>You win</span><b>+${usd(n - spend)}</b></div></div>
  <dl><dt>${limit ? 'Your price' : 'Average price'}</dt><dd>${cents(p)}</dd><dt>Fees, about</dt><dd>${usd(fee)}</dd><dt>Most you can lose</dt><dd>${usd(spend + fee)}</dd></dl>
  <a class="hold">${limit ? `Hold to place at ${cents(limit)}` : `Hold to buy ${S1}`}<kbd>Enter</kbd></a>
  <p class="note">${limit ? 'Drag the line on the chart to change your price. The order waits until someone takes it.' : `${usd(cash)} available`}</p></aside>`;
};
const receipt = () => { const spend = 25, n = spend / ask, fee = spend * 0.0025 + n * 0.01 * ask * (1 - ask); return `<aside class="tk done"><div class="slot"></div><div class="paper"><div class="in">
  <header>${mark(22)}<b>Pulse</b><time>${at}</time></header>
  <div class="what"><img src="${H.image}"><div><strong>Order filled</strong><em>Yes, Bitcoin reaches $50,000 in December</em></div></div>
  <span class="q">Shares</span><div class="n">${n.toFixed(2)}</div>
  <dl><dt>Average price</dt><dd>${cents(ask)}</dd><dt>Cost</dt><dd>${usd(spend)}</dd><dt>Fees</dt><dd>${usd(fee)}</dd><dt>Pays if Yes is right</dt><dd>${usd(n)}</dd><dt>If it’s wrong</dt><dd>−${usd(spend + fee)}</dd></dl></div></div>
  <img class="cheer" src="${pip('celebrate')}"><div class="after"><a class="hold">Trade again</a><a class="ghost">Share</a></div></aside>`; };

const list = [['Fed Decision in January', 'Fed raises rates 25 bps in January'], ['Elon Musk # tweets December 18', 'Elon Musk: 380–399 posts, Dec 18–25'], ['Will Variational', 'Variational launches a token by Dec 31'], ['Pro Football', '49ers win the 2027 championship'], ['Which company has best AI', 'OpenAI ends 2026 with the best AI model']];
const games = ['Sam Olszakowski', 'Kylian Collignon', 'Artur Kukasian'].map((n) => D.games.find((g) => g.title.includes(n))).filter(Boolean);
/// One market leads, as the mark itself. Its words change colour where the price cuts them.
const lead = () => { const face = (k) => `<div class="face ${k}"><h2>${H.q}</h2><p>${Math.round(dayMove * 100) >= 0 ? 'Up' : 'Down'} ${Math.abs(Math.round(dayMove * 100))} points in a day, ${big(+H.vol)} traded</p><div class="big">${pct(mid)}</div><a class="yb">Yes ${cents(ask)}</a><a class="nb">No ${cents(noAsk)}</a></div>`; return `<div class="lead" style="--c:${mid * 100}%">${face('lit')}${face('dim2')}</div>`; };
const home = () => `<main class="hm"><div class="hh"><h1>Moving now</h1><div class="cats">${['All', 'Sports', 'Crypto', 'Economy', 'Tech', 'Culture'].map((c, i) => `<a class="${i ? '' : 'on'}">${c}</a>`).join('')}</div></div>
  ${lead()}
  <div class="games">${games.map((g) => { const a = Math.round(g.p[0] * 100), v = [a, 100 - a]; return `<a><p><i></i>Tennis, set ${g.period.replace('S', '')}<span>${g.score.split(', ').join('  ')}</span></p>${g.teams.map((t, i) => `<div class="${v[i] >= 50 ? '' : 'dim'}"><span>${t}</span><b>${v[i]}%</b></div>`).join('')}</a>`; }).join('')}</div>
  <div class="tb"><div class="th"><span>Trending</span><span>Week</span><span>Today</span><span>Traded today</span><span>Chance</span></div>
  ${list.map(([t, q], i) => { const r = row(t); return `<a class="tr ${i === 1 ? 'hov' : ''}"><img src="${r.image}"><span class="tq">${q}</span>${i === 1 ? `<span class="quick"><em>Yes ${cents(r.ask)}</em><em>No ${cents(1 - r.bid)}</em></span>` : `<span>${spark(r.hist, 112, 30)}</span><span>${move(r.move)}</span><span class="vol">${big(r.vol)}</span>`}<b>${pct(r.p)}</b></a>`; }).join('')}</div></main>
  <aside class="tk side"><h3>Your money</h3><div class="amt sm">${usd(cash + inPos)}</div><p class="${tone(gain)} g">${signed(gain)} on open positions</p>
  <div class="hl">${holds.map((h) => `<div><img src="${h.image}"><span>${h.short}</span><b>${usd(h.n * h.now)}</b><em class="${tone(h.now - h.e)}">${signed(h.n * (h.now - h.e))}</em></div>`).join('')}</div>
  <div class="callc"><img src="${pip('perch')}"><p>Today’s free call</p><strong>Will Ethereum hit $1,750 in 2026?</strong><div><a>Yes</a><a>No</a></div></div></aside>`;

const portfolio = () => `<main class="pf"><div class="pt"><div><p class="sub">Portfolio</p><div class="huge">${usd(cash + inPos)}</div><p class="${tone(gain)} g">${signed(gain)} on open positions</p></div><div class="btns"><a class="solid">Deposit</a><a class="ghost">Withdraw</a></div></div>
  <div class="split">${holds.map((h, i) => `<div style="flex:${h.n * h.now};background:var(--t${i})"><span>${h.short}</span><b>${usd(h.n * h.now)}</b></div>`).join('')}<div class="cash" style="flex:${cash}"><span>Cash</span><b>${usd(cash)}</b></div></div>
  <div class="tabs2"><a class="on">Positions</a><a>Open orders</a><a>History</a></div>
  <div class="ph"><span>Market</span><span>What you paid, and now</span><span>Value</span><span>Profit</span><span>Pays if right</span><span></span></div>
  ${holds.map((h, i) => { const g = h.n * (h.now - h.e), a = Math.min(h.e, h.now) * 100, b = Math.abs(h.now - h.e) * 100; return `<div class="pr"><img src="${h.image}"><div class="nm"><b>${h.name}</b><span>${h.n} shares of Yes</span></div><div class="gh"><div class="tr2"><i style="width:${a}%"></i><u class="${g < 0 ? 'loss' : ''}" style="left:${a}%;width:${b}%"></u></div><p><span>${cents(h.e)}</span><span class="${tone(g)}">${cents(h.now)}</span></p></div><b>${usd(h.n * h.now)}</b><b class="${tone(g)}">${signed(g)}</b><b>${usd(h.n)}</b><a class="sell">Sell</a></div>`; }).join('')}</main>`;

const found = [...row('What price will Bitcoin hit in December').outs.filter((o) => o.p > 0.05 && o.p < 0.95).slice(0, 4).map((o) => ({ q: `Bitcoin ${strikeName(o.l).toLowerCase()} in December`, p: /50,000/.test(o.l) ? mid : o.p })), ...row('What price will Bitcoin hit in 2026').outs.filter((o) => o.p > 0.03 && o.p < 0.97).slice(0, 2).map((o) => ({ q: `Bitcoin ${strikeName(o.l).toLowerCase()} in 2026`, p: o.p }))].sort((a, b) => Math.abs(a.p - 0.6) - Math.abs(b.p - 0.6));
const search = () => `<div class="veil"></div><div class="pal"><div class="pi">${ic('search', 24)}<span>bitcoin</span><i></i><kbd>Esc</kbd></div>
  ${found.map((f, i) => `<a class="${i ? '' : 'on'}"><img src="${H.image}"><span>${f.q}</span>${i ? '' : '<kbd>Enter to open</kbd>'}<b>${pct(f.p)}</b></a>`).join('')}
  <p>${ic('up', 16)}${ic('up', 16).replace('class="ic"', 'class="ic flip"')} to move <span><kbd>Y</kbd> or <kbd>N</kbd> to trade without leaving this page</span></p></div>`;

const google = '<svg width="20" height="20" viewBox="0 0 48 48"><path fill="#4285F4" d="M45.100 24.500c0-1.600-.1-3.100-.4-4.500H24v8.500h11.800a10 10 0 0 1-4.400 6.600v5.500h7.100c4.200-3.800 6.600-9.500 6.600-16.100z"/><path fill="#34A853" d="M24 46c5.900 0 10.900-2 14.500-5.300l-7.100-5.500c-2 1.300-4.500 2.100-7.400 2.100-5.700 0-10.500-3.900-12.300-9H4.400v5.700A22 22 0 0 0 24 46z"/><path fill="#FBBC05" d="M11.700 28.200a13 13 0 0 1 0-8.400v-5.700H4.400a22 22 0 0 0 0 19.800z"/><path fill="#EA4335" d="M24 10.800c3.200 0 6.100 1.100 8.400 3.300l6.300-6.300A22 22 0 0 0 4.400 14.100l7.300 5.700c1.800-5.200 6.600-9 12.300-9z"/></svg>';
const apple = '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><path d="M16.700 12.700c0-2.500 2-3.700 2.100-3.800-1.200-1.700-3-1.900-3.600-1.900-1.500-.2-3 .9-3.800.9s-2-.9-3.300-.9c-1.700 0-3.200 1-4.100 2.500-1.800 3-.5 7.500 1.200 10 .9 1.200 1.900 2.600 3.200 2.500 1.300-.1 1.800-.8 3.300-.8s2 .8 3.400.8c1.400 0 2.300-1.200 3.100-2.400 1-1.400 1.400-2.800 1.400-2.800-.1-.1-2.900-1.100-2.900-4.100zM14.300 5.400c.7-.8 1.100-2 1-3.100-1 0-2.200.7-2.900 1.500-.6.7-1.200 1.900-1 3 1.100.1 2.200-.6 2.900-1.400z"/></svg>';
const signin = () => `<div class="si" style="--c:${mid * 100}%"><div class="l"><a class="brand">${mark(30)}Pulse</a><h1>Trade what happens next.</h1><div class="qn"><strong>${pct(mid)}</strong><p>${H.q}<br><span>Live on Polymarket</span></p></div></div>
  <div class="r"><h2>Sign in</h2><a class="b dark">${apple}Continue with Apple</a><a class="b">${google}Continue with Google</a><a class="b">${ic('mail')}Continue with email</a>
  <p class="or">Already trade on Polymarket?</p><a class="b line">${ic('wallet')}Connect your wallet</a><p class="fine">Pulse can’t withdraw your money. Newer wallets approve trading once, older ones confirm each order.</p></div></div>`;

const css = `@font-face{font-family:Display;src:url(${file('AlloDisplay-SemiBold.woff2', 'font/woff2')})}@font-face{font-family:Text;src:url(${file('AlloText-Medium.woff2', 'font/woff2')})}
:root{--bg:#0b0b0d;--ink:#f4f4f6;--soft:#b9b9c4;--quiet:#8d8d99;--rule:rgba(244,244,246,.09);--fill:rgba(244,244,246,.07);--lilac:#a797ff;--line:#a797ff;--rest:#33333b;--above:#222228;--up:#4ade80;--down:#ff8a8d;--askbar:#46464f;--bidbar:#a797ff;--on:#0b0b0d;--t0:#a797ff;--t1:#bcb0ff;--t2:#d1c9ff;--t3:#e6e2ff}
.light{--bg:#f7f7f9;--ink:#0b0b0d;--soft:#4d4d57;--quiet:#6c6c78;--rule:rgba(11,11,13,.09);--fill:rgba(11,11,13,.055);--line:#6d4aff;--rest:#cfcfd8;--above:#e4e4ea;--up:#0c7a3d;--down:#c4282d;--askbar:#c2c2cd}
*{box-sizing:border-box;margin:0;font-weight:400;font-style:normal;text-decoration:none}body{height:100vh;overflow:hidden;background:var(--bg);color:var(--ink);font:15px/1.4 Text;display:flex;-webkit-font-smoothing:antialiased;font-variant-numeric:tabular-nums}
h1,h2,h3,.amt,.huge,.big,strong{font-family:Display;letter-spacing:-.03em;line-height:1.06}h3{font-size:18px;letter-spacing:-.015em}.ic{fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;flex:none}.up{color:var(--up)}.down{color:var(--down)}.flat{color:var(--quiet)}
kbd{font:12px/1 Text;color:var(--quiet);border:1px solid var(--rule);border-radius:6px;padding:4px 7px}
.rail{width:252px;padding:26px 14px 20px;display:flex;flex-direction:column;flex:none}.brand{display:flex;align-items:center;gap:10px;font:26px/1 Display;letter-spacing:-.03em;padding:0 12px}
.find{display:flex;align-items:center;gap:10px;height:44px;border-radius:22px;background:var(--fill);color:var(--quiet);padding:0 9px 0 14px;margin:26px 0 12px}.find kbd{margin-left:auto}
nav a{display:flex;gap:12px;align-items:center;height:44px;padding:0 13px;border-radius:22px;color:var(--quiet);font-size:16px}nav .on{color:var(--ink)}.lab{color:var(--quiet);font-size:14px;padding:28px 13px 8px}
.watch a{display:grid;grid-template-columns:18px minmax(0,1fr) auto;white-space:nowrap;gap:10px;align-items:center;height:38px;padding:0 13px;border-radius:19px;color:var(--soft)}.watch b{color:var(--ink)}.watch .on{background:var(--fill);color:var(--ink)}
.me{margin-top:auto;display:flex;gap:11px;align-items:center;padding:0 10px}.me img{width:44px;height:44px;border-radius:50%;background:var(--fill);object-fit:cover}.me b,.me span{display:block;line-height:1.3}.me span{color:var(--quiet);font-size:14px}
.slim{width:76px;align-items:center;gap:6px;padding-inline:0}.slim .brand{margin-bottom:22px;padding:0}.ico{width:48px;height:48px;border-radius:24px;display:grid;place-items:center;color:var(--quiet)}.slim .me{padding:0}
main{flex:1;min-width:0;padding:32px 36px 0 24px}
.mh{display:flex;gap:16px;align-items:center}.mh img{width:56px;height:56px;border-radius:15px}.mh h1{font-size:31px}.sub{color:var(--quiet);margin-top:4px}.tools{margin-left:auto;display:flex;gap:20px;color:var(--soft)}
.fig{display:flex;align-items:flex-end;gap:16px;margin:28px 0 22px}.fig strong{font-size:88px;line-height:.78;letter-spacing:-.045em}.fig div span{display:block;line-height:1.4}.fig>div:nth-child(2){font-size:16px;margin-bottom:-5px}.range{margin-left:auto;display:flex;gap:2px;margin-bottom:-6px}.range a{padding:7px 12px;border-radius:16px;color:var(--quiet);font-size:14px}.range .on{background:var(--fill);color:var(--ink)}
.axis{display:block}.ax{font:13px Text;fill:var(--quiet)}.bk{font:13px Text;fill:var(--soft)}.pill{font:15px Text;fill:var(--bg)}.inv{fill:#f4f4f6}.gr{fill:none;stroke:var(--bg);stroke-width:2.200;stroke-linecap:round;stroke-linejoin:round}
.under{display:grid;grid-template-columns:1fr 1.25fr;gap:56px;margin-top:26px;padding-left:40px}.under h3{margin-bottom:10px}.under p{color:var(--soft)}.st{display:flex;justify-content:space-between;line-height:28px;color:var(--soft)}.st b{color:var(--ink)}.more{display:inline-block;margin-top:8px;color:var(--ink);text-decoration:underline;text-decoration-color:var(--line);text-decoration-thickness:2px;text-underline-offset:5px}
.tk{width:344px;flex:none;margin:14px 14px 14px 0;border-radius:30px;background:var(--fill);padding:26px 24px;position:relative}.tabs{display:flex;gap:18px;font-size:16px;color:var(--quiet)}.tabs span{flex:1}.tabs .on{color:var(--ink)}
.seg{display:flex;background:var(--bg);border-radius:30px;padding:5px;margin-top:22px}.seg a{flex:1;height:50px;border-radius:25px;display:flex;align-items:center;justify-content:center;gap:7px;font-size:16px;color:var(--soft)}.seg .on{background:var(--lilac);color:#0b0b0d}.seg .nay{background:var(--ink);color:var(--bg)}.seg .on kbd{color:inherit;border-color:currentColor;opacity:.55}
.amt{font-size:100px;letter-spacing:-.045em;line-height:1;margin:30px 0 20px;display:flex;align-items:center}.amt i{width:3px;height:72px;background:var(--line);border-radius:2px;margin-left:8px}.amt.sm{font-size:50px;letter-spacing:-.035em;margin:6px 0}
.chips{display:flex;justify-content:space-between}.chips a{height:38px;padding:0 13px;border-radius:19px;display:grid;place-items:center;color:var(--quiet);font-size:15px}.chips .on{color:var(--ink);background:var(--fill)}
.pl{color:var(--soft);font-size:16px;margin:34px 0 12px}.pl b{color:var(--ink)}.pay{display:flex;gap:5px;height:84px;border-radius:22px;overflow:hidden}.pay div{background:var(--lilac);color:#0b0b0d;padding:14px 0 0 16px;min-width:92px;white-space:nowrap}.pay div+div{background:var(--rest);color:var(--ink)}.pay.nay div:first-child{background:var(--ink);color:var(--bg)}.pay span{display:block;font-size:14px;line-height:1.2}.pay b{font:25px/1.3 Display;letter-spacing:-.03em}
dl{display:grid;grid-template-columns:1fr auto;margin-top:18px;row-gap:9px}dt{color:var(--soft)}dd{text-align:right}
.hold{height:62px;border-radius:31px;background:var(--ink);color:var(--bg);display:flex;align-items:center;justify-content:center;gap:12px;font-size:17px;margin-top:26px}.hold kbd{color:inherit;border-color:currentColor;opacity:.55}.note{color:var(--quiet);font-size:14px;margin-top:14px;line-height:1.45;text-align:center}
.done{overflow:hidden}.slot{height:20px;border-radius:10px;background:var(--bg);position:relative;margin:0 -4px}.paper{margin:-10px 10px 0;position:relative;filter:drop-shadow(0 14px 16px rgba(0,0,0,.35))}.in{background:#fffefa;color:#0b0b0d;padding:30px 22px 34px;--ink:#0b0b0d;--soft:#56565f;--lilac:#a797ff;-webkit-mask:conic-gradient(from -45deg at bottom,#0000,#000 1deg 89deg,#0000 90deg) 50%/11px 100%}
.in header{display:flex;gap:8px;align-items:center;font:21px/1 Display;letter-spacing:-.03em}.in time{margin-left:auto;font:13px Text;color:#6b6b74;letter-spacing:0}.what{display:flex;gap:12px;align-items:center;margin:20px 0 18px;padding:18px 0;border-block:1.5px dashed #d9d7cf}.what img{width:48px;height:48px;border-radius:13px}.what strong{font-size:22px;display:block;letter-spacing:-.02em}.what em{display:block;color:#56565f;font-size:14px;line-height:1.35;margin-top:3px}.q{color:#6b6b74}.n{font:60px/1.02 Display;letter-spacing:-.045em}
.cheer{position:absolute;width:138px;left:50%;margin-left:-69px;bottom:74px}.after{position:absolute;z-index:1;left:24px;right:24px;bottom:24px;display:flex;gap:8px}.after a{flex:1 1 0;padding:0}.after .hold{margin:0;height:54px}.ghost{height:54px;border-radius:27px;display:grid;place-items:center;background:var(--fill);font-size:16px;padding:0 26px}
.hh{display:flex;align-items:center;justify-content:space-between}.hh h1{font-size:40px}.cats{display:flex}.cats a{padding:8px 13px;border-radius:18px;color:var(--quiet)}.cats .on{background:var(--fill);color:var(--ink)}
.lead{position:relative;height:292px;margin-top:22px}.face{position:absolute;inset:0;border-radius:30px;padding:28px 30px;background:var(--lilac);color:#0b0b0d;clip-path:inset(0 calc(100% - var(--c) + 3px) 0 0)}.face.dim2{background:var(--above);color:var(--ink);clip-path:inset(0 0 0 calc(var(--c) + 3px))}.lead h2{font-size:52px;max-width:680px;letter-spacing:-.035em;line-height:1.02}.lead .big{position:absolute;left:28px;bottom:24px;font-size:96px;line-height:.8;letter-spacing:-.045em}.lead p{font-size:16px;margin-top:12px}.yb,.nb{position:absolute;bottom:26px;height:52px;border-radius:26px;display:grid;place-items:center;padding:0 24px;font-size:16px}.yb{right:calc(100% - var(--c) + 26px);background:#0b0b0d;color:#f4f4f6}.nb{right:26px;background:var(--ink);color:var(--bg)}
.games{display:grid;grid-template-columns:repeat(3,1fr);gap:40px;margin:26px 0 28px}.games p{display:flex;align-items:center;gap:7px;color:var(--quiet);font-size:14px;margin-bottom:6px;white-space:pre}.games p i{width:7px;height:7px;border-radius:50%;background:var(--up)}.games p span{margin-left:auto}.games div{display:flex;justify-content:space-between;font-size:16px;line-height:1.65}.dim{color:var(--quiet)}
.th,.tr{display:grid;grid-template-columns:minmax(0,1fr) 112px 54px 92px 66px;gap:18px;align-items:center}.th{color:var(--quiet);font-size:14px;padding-bottom:6px}.th span:nth-child(n+3){text-align:right}.tr{grid-template-columns:38px minmax(0,1fr) 112px 54px 92px 66px;height:56px;margin:0 -12px;padding:0 12px;border-radius:18px}.tr.hov{background:var(--fill)}.tr img{width:38px;height:38px;border-radius:10px}.tq{font-size:16px;white-space:nowrap}.tr>span:nth-child(n+4){text-align:right}.vol{color:var(--quiet)}.tr>b{font:26px/1 Display;letter-spacing:-.03em;text-align:right}.quick{grid-column:3/6;display:flex;justify-content:flex-end;gap:6px}.quick em{height:38px;border-radius:19px;padding:0 16px;display:grid;place-items:center;background:var(--lilac);color:#0b0b0d}.quick em+em{background:var(--rest);color:var(--ink)}
.side h3{color:var(--quiet);font:15px Text;letter-spacing:0}.g{font-size:16px}.hl{margin-top:28px;display:grid;gap:20px}.hl div{display:grid;grid-template-columns:38px 1fr auto;column-gap:12px;align-items:center}.hl img{width:38px;height:38px;border-radius:10px;grid-row:1/3}.hl span{grid-row:1/3;font-size:16px}.hl b,.hl em{text-align:right;line-height:1.3}.hl em{font-size:14px}
.callc{position:absolute;left:24px;right:24px;bottom:24px;text-align:center}.callc>img{width:172px;display:block;margin:0 auto -50px}.callc p{color:var(--quiet)}.callc strong{display:block;font-size:23px;letter-spacing:-.02em;margin:4px 0 18px;line-height:1.15}.callc div{display:flex;gap:6px}.callc a{flex:1;height:50px;border-radius:25px;display:grid;place-items:center;font-size:16px;background:var(--lilac);color:#0b0b0d}.callc a+a{background:var(--rest);color:var(--ink)}
.pf{padding:40px 64px 0 40px}.pt{display:flex;justify-content:space-between;align-items:flex-end}.huge{font-size:104px;letter-spacing:-.045em;line-height:1;margin:0 0 6px -4px}.btns{display:flex;gap:8px}.solid{height:54px;border-radius:27px;background:var(--ink);color:var(--bg);display:grid;place-items:center;padding:0 30px;font-size:16px}
.split{display:flex;gap:5px;height:124px;margin-top:36px;border-radius:30px;overflow:hidden}.split div{color:#0b0b0d;padding:20px 0 0 20px;min-width:0;white-space:nowrap}.split div:nth-child(4){padding-left:15px}.split span{display:block;font-size:15px}.split b{font:23px/1.3 Display;letter-spacing:-.025em}.split .cash{background:var(--above);color:var(--ink)}
.tabs2{display:flex;gap:28px;font:24px/1 Display;letter-spacing:-.02em;color:var(--quiet);margin:44px 0 24px}.tabs2 .on{color:var(--ink)}.ph,.pr{display:grid;grid-template-columns:minmax(0,1fr) 220px 88px 88px 96px 76px;gap:28px;align-items:center}.ph{color:var(--quiet);font-size:14px;padding-bottom:4px}.ph span:nth-child(n+3),.pr>b{text-align:right}.pr{grid-template-columns:46px minmax(0,1fr) 220px 88px 88px 96px 76px;height:78px;font-size:16px}.pr .nm{margin-left:-12px}.pr img{width:46px;height:46px;border-radius:12px}.nm b,.nm span{display:block;line-height:1.35}.nm span{color:var(--quiet);font-size:14px}.tr2{position:relative;height:12px;border-radius:6px;overflow:hidden;background:var(--above)}.tr2 i,.tr2 u{position:absolute;inset:0 auto 0 0;background:var(--lilac);opacity:.42}.tr2 u{opacity:1;margin-left:2px}.tr2 .loss{background:var(--down)}.gh p{display:flex;justify-content:space-between;font-size:14px;color:var(--quiet);margin-top:6px}.sell{height:40px;border-radius:20px;background:var(--fill);display:grid;place-items:center;font-size:15px}
.veil{position:fixed;inset:0;background:rgba(11,11,13,.72)}.pal{position:fixed;left:50%;top:118px;width:680px;margin-left:-340px;background:#1a1a1f;border-radius:30px;padding:10px;box-shadow:0 40px 90px rgba(0,0,0,.6)}.pi{display:flex;align-items:center;gap:14px;height:70px;padding:0 16px;font:28px/1 Display;letter-spacing:-.02em}.pi i{width:3px;height:32px;background:var(--lilac);border-radius:2px;margin-left:-10px}.pi kbd{margin-left:auto}.pal a{display:flex;align-items:center;gap:14px;height:60px;padding:0 16px;border-radius:20px;font-size:17px}.pal a.on{background:var(--lilac);color:#0b0b0d}.pal a img{width:36px;height:36px;border-radius:10px}.pal a b{margin-left:auto;font:25px/1 Display;letter-spacing:-.025em}.pal a kbd{color:inherit;border-color:rgba(11,11,13,.3);margin-left:auto}.pal a kbd+b{margin-left:6px}.pal p{display:flex;align-items:center;gap:5px;color:var(--quiet);font-size:14px;padding:14px 16px 10px}.pal p span{margin-left:auto}.flip{rotate:180deg}
.si{position:relative;width:100%;height:100%;background:#0b0b0d;color:#0b0b0d;--lilac:#7d68f0}.si .l{position:absolute;inset:0 auto 0 0;width:calc(var(--c) - 6px);background:#f4f4f6;padding:38px 52px}.si .r{position:absolute;inset:0 0 0 auto;width:calc(100% - var(--c) - 6px);background:#a797ff;padding:0 68px;display:flex;flex-direction:column;justify-content:center}.si h1{font-size:132px;letter-spacing:-.05em;line-height:.9;margin:76px 0 0 -6px}.si .brand{padding:0;font-size:29px}.qn{position:absolute;left:52px;right:44px;bottom:46px;display:flex;justify-content:space-between;align-items:flex-end}.qn strong{order:2;font-size:112px;line-height:.78;letter-spacing:-.045em}.qn p{font-size:20px;line-height:1.4}.qn span{color:#5f5f6a;font-size:16px}.si h2{font-size:52px;margin-bottom:28px}.b{height:58px;border-radius:29px;background:#fff;display:flex;align-items:center;justify-content:center;gap:12px;font-size:17px;margin-bottom:10px}.b.dark{background:#0b0b0d;color:#fff}.b.line{background:none;box-shadow:inset 0 0 0 1.5px #0b0b0d;margin-bottom:0}.or{margin:30px 0 12px;font-size:16px}.fine{font-size:15px;line-height:1.45;margin-top:14px;color:#24203f}
.wide .rail{width:264px}.wide main{padding:44px 56px 0 40px}.wide .tk{width:392px;margin:18px;padding:34px 30px}.wide .under{margin-top:36px}`;
const trade = (o = {}, r) => rail('market', o.slim) + market(o) + (r ?? ticket(o));
const S = {
  signin: ['', signin], home: ['', () => rail('Home') + home()], market: ['', () => trade()], no: ['', () => trade({ side: 'no' })], limit: ['', () => trade({ limit: 0.58 })],
  filled: ['', () => trade({ bought: true }, receipt())], portfolio: ['', () => rail('Portfolio') + portfolio()], search: ['', () => rail('Home') + home() + search()], light: ['light', () => trade()],
  laptop: ['', () => trade({ slim: true, w: 686, h: 356 }), 1180, 800], monitor: ['wide', () => trade({ w: 1132, h: 610 }), 1920, 1080],
};
(async () => { const b = await chromium.launch(); const only = process.env.ONLY?.split(',');
  await Promise.all(Object.entries(S).filter(([n]) => !only || only.includes(n)).map(async ([n, [cls, fn, width = 1440, height = 900]]) => {
    const p = await b.newPage({ viewport: { width, height }, deviceScaleFactor: +(process.env.SCALE || 1) });
    await p.setContent(`<!doctype html><meta charset="utf-8"><style>${css}</style><body class="${cls}">${fn()}</body>`); await p.evaluate(() => document.fonts.ready); await p.waitForTimeout(150);
    const over = await p.evaluate(() => [...document.querySelectorAll('main,.tk,.rail,.tq,.nm b,.pay div,.split div,.axis')].filter((e) => e.scrollHeight > e.clientHeight + 1 && e.matches('main,.tk,.rail') || e.scrollWidth > e.clientWidth + 1 || e.getBoundingClientRect().right > innerWidth).map((e) => `${e.className.baseVal ?? e.className}|${e.textContent.trim().slice(0, 24)}|${e.scrollWidth - e.clientWidth}/${e.scrollHeight - e.clientHeight}`).join('; '));
    await p.screenshot({ path: `${OUT}/pulse-desktop-${n}.png` }); console.log(n, over || 'fits'); }));
  await b.close(); })();
