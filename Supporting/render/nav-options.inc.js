// ---------- Tab bar options: Liquid Glass, dark and light ----------
const NI = {
  bag: (c, s = 22) => sv(c, '<rect x="3.5" y="7.5" width="17" height="12" rx="2.5"/><path d="M8.5 7.5V6a2 2 0 012-2h3a2 2 0 012 2v1.5M3.5 12.5h17"/>', s, 1.8),
  live: (c, s = 22) => sv(c, '<circle cx="12" cy="12" r="2"/><path d="M8.2 8.2a5.4 5.4 0 000 7.6M15.8 8.2a5.4 5.4 0 010 7.6M5.4 5.4a9.3 9.3 0 000 13.2M18.6 5.4a9.3 9.3 0 010 13.2"/>', s, 1.8),
  clock: (c, s = 22) => sv(c, '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>', s, 1.8),
  search: (c, s = 22) => sv(c, '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>', s, 1.9),
  back: (c, s = 22) => sv(c, '<path d="M15 5l-7 7 7 7"/>', s, 2.1),
};
const TABS = [['home', 'Home'], ['bag', 'Portfolio'], ['live', 'Live'], ['clock', 'Activity']];
const NT = {
  dark: { ink: '#F4F4F6', ink2: 'rgba(244,244,246,.62)', glass: 'lgd', lens: 'lensd', mark: () => mark(22, '#F4F4F6', '#A797FF') },
  light: { ink: '#111113', ink2: 'rgba(17,17,19,.55)', glass: 'lgl', lens: 'lensl', mark: () => mark(22, '#111113', '#8F7CF0') },
};
const tabIcon = (k, c, th, s = 22) => k === 'home' ? th.mark() : NI[k](c, s);

// A · Lens: one capsule; the chosen tab sits under a raised glass droplet.
const navA = (m) => { const th = NT[m]; return `<div class="nb"><div class="${th.glass} cap" style="flex:1;height:64px;padding:5px">
  ${TABS.map(([k, l], i) => `<div class="nt">${i === 0 ? `<div class="${th.lens}"></div>` : ''}<div class="ni">${tabIcon(k, i ? th.ink2 : th.ink, th)}</div><span style="color:${i ? th.ink2 : th.ink}">${l}</span></div>`).join('')}
  <div class="nt"><div class="ni">${NI.search(th.ink2)}</div><span style="color:${th.ink2}">Search</span></div></div></div>`; };

// B · Split: four tabs and a search orb, the system's own iOS 26 layout.
const navB = (m) => { const th = NT[m]; return `<div class="nb"><div class="${th.glass} cap" style="flex:1;height:64px;padding:5px">
  ${TABS.map(([k, l], i) => `<div class="nt">${i === 0 ? `<div class="${th.lens}"></div>` : ''}<div class="ni">${tabIcon(k, i ? th.ink2 : th.ink, th)}</div><span style="color:${i ? th.ink2 : th.ink}">${l}</span></div>`).join('')}</div>
  <div class="${th.glass} orb">${NI.search(th.ink, 24)}</div></div>`; };
// B, scrolled: the bar steps aside to a single orb, the page gets the room.
const navBmin = (m) => { const th = NT[m]; return `<div class="nb" style="justify-content:space-between"><div class="${th.glass} orb">${th.mark()}</div>
  <div class="${th.glass} cap acc" style="height:52px"><i class="rd2"></i><span style="color:${th.ink}">Hornets 129–114</span><span style="color:${th.ink2}">Final</span></div>
  <div class="${th.glass} orb">${NI.search(th.ink, 24)}</div></div>`; };

// C · Morph: icons only; the chosen tab opens into a lilac-tinted pill with its name.
const navC = (m) => { const th = NT[m]; return `<div class="nb" style="justify-content:center"><div class="${th.glass} cap" style="height:58px;padding:5px;gap:2px">
  <div class="pill ${m}"><div class="ni">${th.mark()}</div><span style="color:${th.ink}">Home</span></div>
  ${TABS.slice(1).map(([k]) => `<div class="ic">${tabIcon(k, th.ink2, th, 23)}</div>`).join('')}<div class="ic">${NI.search(th.ink2, 23)}</div></div></div>`; };

// D · Live accessory: what you're following rides above the tabs.
const navD = (m) => { const th = NT[m]; const fed = M.outcomes[0];
  return `<div class="nb col"><div class="${th.glass} cap accrow"><img src="${M.image}" class="accimg"/><div style="flex:1;min-width:0"><div class="acct" style="color:${th.ink}">Fed decision · 25 bps increase</div><div class="accs" style="color:${th.ink2}">You hold Yes · ${pct(fed.p)} now</div></div><div class="accv" style="color:${m === 'dark' ? '#4ADE80' : '#15803D'}">+$1.20</div></div>
  ${navB(m).replace('<div class="nb">', '<div class="nb" style="position:static;padding:0">')}</div>`; };

// E · Market morph: on a market page the tabs fold into a back orb and the
// same glass becomes the buy dock.
const navE = (m) => { const th = NT[m]; const fed = M.outcomes[0];
  const yes = m === 'dark' ? 'background:rgba(74,222,128,.16);color:#4ADE80' : 'background:rgba(21,128,61,.12);color:#15803D';
  const no = m === 'dark' ? 'background:rgba(255,107,111,.15);color:#FF6B6F' : 'background:rgba(190,42,48,.1);color:#BE2A30';
  return `<div class="nb"><div class="${th.glass} orb" style="width:64px;height:64px">${NI.back(th.ink, 22)}</div>
  <div class="${th.glass} cap" style="flex:1;height:64px;padding:6px;gap:6px"><div class="buy" style="${yes}">Buy Yes<b style="color:${th.ink}">${cents(fed.p)}</b></div><div class="buy" style="${no}">Buy No<b style="color:${th.ink}">${cents(1 - fed.p)}</b></div></div></div>`; };

// Scenes: the real Home in dark, and a light page full of pictures, so the
// glass has something to bend.
const listScene = (mode) => (bar) => {
  const dk = mode === 'dark', ink = dk ? '#F4F4F6' : '#111113', ink3 = dk ? '#8A8A94' : '#6B6B74', rule = dk ? 'rgba(255,255,255,.07)' : 'rgba(17,17,19,.07)';
  const rows = [...H, ...H].slice(0, 11).map((x, i) => `<div class="lrow" style="${i ? `border-top:1px solid ${rule}` : ''}"><img src="${x.image}"/><div style="flex:1;min-width:0"><div class="lt1" style="color:${ink}">${x.title.replace('...?', '?')}</div><div class="lt2" style="color:${ink3}">${x.n > 1 ? x.lead : ''}</div></div><div class="lt3" style="color:${ink}">${pct(x.p)}</div></div>`).join('');
  return `<div class="ph" style="background:${dk ? '#0B0B0D' : '#FFFFFF'}">${statusBar(ink)}<div class="m20 lhdr"><div style="display:flex;align-items:center;gap:10px">${mark(26, ink, dk ? '#A797FF' : '#8F7CF0')}<span class="brand" style="color:${ink}">Pulse</span></div></div>
    <div class="m20 lsec" style="color:${ink}">Trending</div><div class="m20">${rows}</div>${bar}<div class="hb" style="background:${ink}"></div></div>`;
};
const darkHome = listScene('dark'), lightHome = listScene('light');
const marketScene = (m, bar) => pageA('fed', m).replace(/<div class="modock"[\s\S]*?<\/b><\/div><\/div>/, '').replace(/(<div class="hb")/, `${bar}$1`);

for (const [k, fn] of [['a', navA], ['b', navB], ['bmin', navBmin], ['c', navC], ['d', navD]]) {
  S['nav_' + k + '_d'] = () => darkHome(fn('dark'));
  S['nav_' + k + '_l'] = () => lightHome(fn('light'));
}
S.nav_e_d = () => marketScene('dark', navE('dark'));
S.nav_e_l = () => marketScene('light', navE('light'));

S.__css += `
.nb{position:absolute;left:12px;right:12px;bottom:24px;display:flex;gap:10px;align-items:center;z-index:8}.nb.col{flex-direction:column;align-items:stretch;gap:10px}
.cap{position:relative;border-radius:999px;display:flex;align-items:center;overflow:hidden}
.orb{position:relative;width:64px;height:64px;border-radius:32px;display:flex;align-items:center;justify-content:center;flex:none;overflow:hidden}
.lgd{background:linear-gradient(180deg,rgba(255,255,255,.13),rgba(255,255,255,.04));backdrop-filter:blur(14px) saturate(2) brightness(1.08);-webkit-backdrop-filter:blur(14px) saturate(2) brightness(1.08);
  box-shadow:inset 0 1px 0 rgba(255,255,255,.38),inset 0 -1px 0 rgba(255,255,255,.08),inset 1px 0 0 rgba(255,255,255,.1),inset -1px 0 0 rgba(255,255,255,.1),inset 0 0 0 .5px rgba(255,255,255,.16),0 18px 40px rgba(0,0,0,.5),0 2px 6px rgba(0,0,0,.3)}
.lgl{background:linear-gradient(180deg,rgba(255,255,255,.7),rgba(255,255,255,.42));backdrop-filter:blur(14px) saturate(1.9) brightness(1.04);-webkit-backdrop-filter:blur(14px) saturate(1.9) brightness(1.04);
  box-shadow:inset 0 1px 0 rgba(255,255,255,1),inset 0 -1px 0 rgba(255,255,255,.5),inset 0 0 0 .5px rgba(255,255,255,.8),0 0 0 .5px rgba(17,17,19,.07),0 16px 36px rgba(17,17,19,.14),0 2px 6px rgba(17,17,19,.06)}
.lgd::before,.lgl::before{content:"";position:absolute;inset:0;border-radius:inherit;pointer-events:none;background:radial-gradient(120% 90% at 18% -10%,rgba(255,255,255,.28),transparent 46%),radial-gradient(90% 80% at 92% 120%,rgba(255,255,255,.12),transparent 50%)}
.lgl::before{background:radial-gradient(120% 90% at 18% -10%,rgba(255,255,255,.9),transparent 46%),radial-gradient(90% 80% at 92% 120%,rgba(255,255,255,.5),transparent 50%)}
.nt{position:relative;flex:1;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px}.nt span{position:relative;font:500 10px AT;letter-spacing:.01em}.ni{position:relative;height:24px;display:flex;align-items:center}
.lensd,.lensl{position:absolute;inset:0;border-radius:999px}
.lensd{background:linear-gradient(180deg,rgba(255,255,255,.2),rgba(255,255,255,.07));box-shadow:inset 0 1px 0 rgba(255,255,255,.5),inset 0 0 0 .5px rgba(255,255,255,.22),0 4px 14px rgba(0,0,0,.35),0 0 22px rgba(167,151,255,.22)}
.lensl{background:linear-gradient(180deg,rgba(255,255,255,1),rgba(255,255,255,.75));box-shadow:inset 0 1px 0 #fff,0 0 0 .5px rgba(17,17,19,.06),0 4px 12px rgba(17,17,19,.12),0 0 20px rgba(143,124,240,.2)}
.pill{position:relative;height:48px;border-radius:24px;padding:0 18px 0 14px;display:flex;align-items:center;gap:8px}.pill span{font:500 15px AT}
.pill.dark{background:linear-gradient(180deg,rgba(167,151,255,.32),rgba(167,151,255,.16));box-shadow:inset 0 1px 0 rgba(255,255,255,.4),inset 0 0 0 .5px rgba(201,190,255,.5),0 6px 18px rgba(167,151,255,.25)}
.pill.light{background:linear-gradient(180deg,rgba(143,124,240,.22),rgba(143,124,240,.12));box-shadow:inset 0 1px 0 rgba(255,255,255,.9),inset 0 0 0 .5px rgba(109,74,255,.25),0 6px 16px rgba(109,74,255,.16)}
.ic{position:relative;width:52px;height:48px;display:flex;align-items:center;justify-content:center}
.acc{padding:0 18px;gap:8px;font:500 14px AT}.rd2{position:relative;width:7px;height:7px;border-radius:4px;background:#FF6B6F;box-shadow:0 0 0 3px rgba(255,107,111,.22)}.acc span{position:relative}
.accrow{height:56px;padding:0 16px 0 8px;gap:12px}.accimg{position:relative;width:40px;height:40px;border-radius:20px;object-fit:cover}.acct{position:relative;font:500 14px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.accs{position:relative;font:400 12px AT;margin-top:1px}.accv{position:relative;font:600 16px AD}
.buy{position:relative;flex:1;height:100%;border-radius:999px;display:flex;align-items:center;justify-content:space-between;padding:0 20px;font:500 16px AT}.buy b{font:600 19px AD}
.lhdr{margin-top:14px;height:44px;display:flex;align-items:center}.lsec{font:600 22px AD;margin-top:14px}
.lrow{display:flex;align-items:center;gap:14px;height:64px}.lrow img{width:44px;height:44px;border-radius:12px;object-fit:cover}.lt1{font:500 15px AT;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.lt2{font:400 13px AT;margin-top:2px}.lt3{font:600 18px AD}
`;

// ---------- Scrolling: how the bar answers going down and coming back ----------
// A list scene that can start scrolled: the header goes, rows move up.
const scrolledScene = (mode, offset, bar, opts = {}) => {
  const dk = mode === 'dark', ink = dk ? '#F4F4F6' : '#111113', ink3 = dk ? '#8A8A94' : '#6B6B74', rule = dk ? 'rgba(255,255,255,.07)' : 'rgba(17,17,19,.07)';
  const rows = [...H, ...H, ...H].slice(offset, offset + 13).map((x, i) => `<div class="lrow" style="${i ? `border-top:1px solid ${rule}` : ''}"><img src="${x.image}"/><div style="flex:1;min-width:0"><div class="lt1" style="color:${ink}">${x.title.replace('...?', '?')}</div><div class="lt2" style="color:${ink3}">${x.n > 1 ? x.lead : ''}</div></div><div class="lt3" style="color:${ink}">${pct(x.p)}</div></div>`).join('');
  const head = offset ? `<div class="m20 chead" style="color:${ink}">${opts.compact || 'Trending'}</div>`
    : `<div class="m20 lhdr"><div style="display:flex;align-items:center;gap:10px">${mark(26, ink, dk ? '#A797FF' : '#8F7CF0')}<span class="brand" style="color:${ink}">Pulse</span></div></div><div class="m20 lsec" style="color:${ink}">Trending</div>`;
  return `<div class="ph" style="background:${dk ? '#0B0B0D' : '#FFFFFF'}">${statusBar(ink)}${head}<div class="m20" style="${offset ? 'margin-top:4px' : ''}">${rows}</div>${opts.edge ? `<div class="sedge ${mode}"></div>` : ''}${bar}<div class="hb" style="background:${ink}"></div></div>`;
};
const fed = () => M.outcomes[0];
const strip = (th, m, inline) => inline
  ? `<div class="${th.glass} cap" style="flex:1;height:52px;padding:0 14px 0 6px;gap:10px"><img src="${M.image}" class="accimg" style="width:34px;height:34px"/><span class="acct" style="flex:1;color:${th.ink}">Fed decision</span><span class="accv" style="font-size:15px;color:${m === 'dark' ? '#4ADE80' : '#15803D'}">+$1.20</span></div>`
  : `<div class="${th.glass} cap accrow"><img src="${M.image}" class="accimg"/><div style="flex:1;min-width:0"><div class="acct" style="color:${th.ink}">Fed decision · 25 bps increase</div><div class="accs" style="color:${th.ink2}">You hold Yes · ${pct(fed().p)} now</div></div><div class="accv" style="color:${m === 'dark' ? '#4ADE80' : '#15803D'}">+$1.20</div></div>`;
const tabsRow = (th, opts = {}) => `<div class="nb" style="position:static;padding:0"><div class="${th.glass} cap" style="flex:1;height:64px;padding:5px">
  ${TABS.map(([k, l], i) => `<div class="nt">${i === 0 ? `<div class="${th.lens}"></div>` : ''}<div class="ni">${tabIcon(k, i ? th.ink2 : th.ink, th)}</div>${opts.noLabels ? '' : `<span style="color:${i ? th.ink2 : th.ink}">${l}</span>`}</div>`).join('')}</div>
  <div class="${th.glass} orb">${NI.search(th.ink, 24)}</div></div>`;
// At rest: strip above, tabs and orb below.
const restBar = (m) => { const th = NT[m]; return `<div class="nb col">${strip(th, m)}${tabsRow(th)}</div>`; };
// Scrolling down: the tabs fold to the current tab's orb; the strip slides
// between the two orbs as one line; the page gets 76pt back.
const downBar = (m) => { const th = NT[m]; return `<div class="nb"><div class="${th.glass} orb" style="width:52px;height:52px">${th.mark()}</div>${strip(th, m, true)}<div class="${th.glass} orb" style="width:52px;height:52px">${NI.search(th.ink, 22)}</div></div>`; };
// Coming back up: everything opens again, from the orb out.
const upBar = (m) => restBar(m).replace('class="nb col"', 'class="nb col" style="opacity:.98"');
// Reduce Motion: no fold; the bar stays, the strip simply fades.
const rmBar = (m) => { const th = NT[m]; return `<div class="nb col">${tabsRow(th)}</div>`; };
// Largest text: labels drop, icons grow, the strip keeps one line.
const bigBar = (m) => { const th = NT[m]; return `<div class="nb col"><div class="${th.glass} cap accrow"><img src="${M.image}" class="accimg"/><div class="acct" style="flex:1;font-size:19px;color:${th.ink}">Fed decision…</div><div class="accv" style="font-size:19px;color:#4ADE80">+$1.20</div></div>
  <div class="nb" style="position:static;padding:0"><div class="${th.glass} cap" style="flex:1;height:64px;padding:5px">${TABS.map(([k], i) => `<div class="nt">${i === 0 ? `<div class="${th.lens}"></div>` : ''}<div class="ni" style="transform:scale(1.25)">${tabIcon(k, i ? th.ink2 : th.ink, th)}</div></div>`).join('')}</div><div class="${th.glass} orb">${NI.search(th.ink, 28)}</div></div></div>`; };
// Reduce Transparency: the same shapes, frosted solid.
const rtBar = (m) => restBar(m).replaceAll('lgd', 'lgsolid');

S.sc_rest = () => scrolledScene('dark', 0, restBar('dark'));
S.sc_down = () => scrolledScene('dark', 4, downBar('dark'), { compact: 'Trending', edge: true });
S.sc_up = () => scrolledScene('dark', 2, upBar('dark'), { compact: 'Trending' });
S.sc_market = () => marketScene('dark', navE('dark'));
S.sc_rest_l = () => scrolledScene('light', 0, restBar('light'));
S.sc_down_l = () => scrolledScene('light', 4, downBar('light'), { compact: 'Trending', edge: true });
S.sc_rm = () => scrolledScene('dark', 4, rmBar('dark'), { compact: 'Trending' });
S.sc_big = () => scrolledScene('dark', 0, bigBar('dark'));
S.sc_rt = () => scrolledScene('dark', 0, rtBar('dark'));

S.__css += `
.chead{font:600 17px AT;height:44px;display:flex;align-items:center;justify-content:center;margin-top:2px}
.sedge{position:absolute;left:0;right:0;top:0;height:104px;z-index:1;pointer-events:none}
.ph .sb{z-index:3}.chead{position:relative;z-index:3}
.sedge.dark{background:linear-gradient(180deg,rgba(11,11,13,.92) 40%,rgba(11,11,13,0))}.sedge.light{background:linear-gradient(180deg,rgba(255,255,255,.94) 40%,rgba(255,255,255,0))}
.lgsolid{background:#1C1C20;box-shadow:inset 0 0 0 .5px rgba(255,255,255,.14),0 12px 30px rgba(0,0,0,.5)}
`;
