// Tonight's matches, live from Polymarket: one card at full size, the rest as
// lines. Each is split between the teams' colours exactly at the odds. With no
// games to show, the section stays out of the page.
import { json, percent } from "./markets";
import { tones, type Tone } from "./tones";

type Side = { name: string; p: number };
type Game = { id: string; sport: string; live: boolean; a: Side; b: Side; draw?: number; colors: [Tone, Tone]; head: string; note: string; volume: number; start: number };

const BASE = "https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false";
const SPORTS: [RegExp, string][] = [
  [/^nfl$/, "NFL"], [/^(cfb|ncaaf|college-football)$/, "College football"], [/^nba$/, "NBA"], [/^wnba$/, "WNBA"],
  [/^(cbb|ncaab|ncaa-basketball|college-basketball)$/, "College basketball"], [/^nhl$/, "NHL"], [/^mlb$/, "MLB"], [/^ufc$/, "UFC"],
  [/^boxing$/, "Boxing"], [/^tennis$/, "Tennis"], [/^cricket$/, "Cricket"], [/^(counter-strike.*|cs2)$/, "Counter-Strike"], [/^dota-?2$/, "Dota 2"],
  [/^league-of-legends$/, "League of Legends"], [/^valorant$/, "Valorant"], [/^basketball$/, "Basketball"], [/^hockey$/, "Hockey"], [/^soccer$/, "Soccer"], [/^esports$/, "Esports"],
];

function when(start: number) {
  const d = new Date(start), now = new Date();
  const days = Math.round((new Date(d).setHours(0, 0, 0, 0) - new Date(now).setHours(0, 0, 0, 0)) / 864e5);
  return {
    head: d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }),
    note: days <= 0 ? (d.getHours() >= 18 ? "Tonight" : "Today") : days === 1 ? "Tomorrow" : d.toLocaleDateString([], { weekday: "long" }),
  };
}

export function read(e: any): Game | null {
  const teams = (e.teams ?? []).slice(0, 2);
  const lines = (e.markets ?? []).filter((m: any) => m.sportsMarketType === "moneyline" && !m.closed);
  if (teams.length < 2 || !lines.length) return null;
  const same = (x: string, y: string) => !!x && !!y && (x.toLowerCase().includes(y.toLowerCase()) || y.toLowerCase().includes(x.toLowerCase()));
  const label = (t: any) => String(t.alias || t.name);
  let a: Side, b: Side, draw: number | undefined;
  if (lines.length === 1) {
    const names: string[] = JSON.parse(lines[0].outcomes), prices = JSON.parse(lines[0].outcomePrices).map(Number);
    if (names[0] === "Yes" || names.length !== 2) return null;
    const flip = same(names[0], teams[1].name) && !same(names[0], teams[0].name);
    a = { name: label(teams[0]), p: prices[flip ? 1 : 0] };
    b = { name: label(teams[1]), p: prices[flip ? 0 : 1] };
  } else {
    const yes = (m: any) => Number(JSON.parse(m.outcomePrices)[0]);
    const tie = lines.find((m: any) => /^draw/i.test(m.groupItemTitle ?? ""));
    const of = (t: any) => lines.find((m: any) => m !== tie && same(m.groupItemTitle ?? "", t.name));
    const [ma, mb] = [of(teams[0]), of(teams[1])];
    if (!ma || !mb || ma === mb) return null;
    a = { name: label(teams[0]), p: yes(ma) }; b = { name: label(teams[1]), p: yes(mb) };
    draw = tie && yes(tie);
  }
  if (!(a.p <= 0.95 && b.p <= 0.95 && a.p + b.p > 0.2)) return null;
  const tags: string[] = (e.tags ?? []).map((t: any) => String(t.slug));
  const sport = SPORTS.find(([re]) => tags.some((t) => re.test(t)))?.[1] ?? "Sports";
  const start = Date.parse(e.startTime ?? "") || 0;
  let { head, note } = when(start);
  if (e.live) {
    const score = String(e.score ?? ""), period = String(e.period ?? ""), clock = String(e.elapsed ?? "");
    const part = score.includes("|") ? score.split("|")[1] : score.split(",").pop()!.trim();
    head = /^\d+-\d+$/.test(part) ? part.replace("-", "–") : "Live";
    const map = period.match(/^(\d)\/(\d)$/), set = period.match(/^S(\d)$/);
    note = map ? `Map ${map[1]} of ${map[2]}` : set ? `Set ${set[1]}` : period === "HT" ? "Half time" : sport === "Soccer" && clock ? `${clock}′` : [period, clock].filter(Boolean).join(" · ") || "In play";
  }
  return { id: String(e.id), sport, live: !!e.live, a, b, draw, colors: tones(teams[0].color, teams[1].color), head, note, volume: Number(e.volume24hr ?? 0), start };
}

const section = document.querySelector<HTMLElement>("#games")!;
const stage = section.querySelector<HTMLElement>(".match")!, list = section.querySelector<HTMLElement>(".lines")!;
let games: Game[] = [], chosen = "";

const odds = (g: Game) => {
  // Two sides are one price, so they always add to 100.
  if (g.draw === undefined) { const a = Math.round(g.a.p * 100); return [`${a}%`, `${100 - a}%`]; }
  return [percent(g.a.p), percent(g.b.p)];
};
/** One copy of a match for each colour in it, and one on top for the score, which is never cut. */
const coats = (inside: string) => ["a", "b", "d", "top"].map((k) => `<span class="tone tone-${k}" aria-hidden="true">${inside}</span>`).join("");
stage.innerHTML = coats(stage.innerHTML);
function paint(el: HTMLElement, g: Game) {
  const total = g.a.p + g.b.p + (g.draw ?? 0), [oa, ob] = odds(g);
  g.colors.forEach((c, i) => { el.style.setProperty(i ? "--b" : "--a", c.bg); el.style.setProperty(i ? "--bi" : "--ai", c.ink); });
  el.style.setProperty("--pa", `${(g.a.p / total) * 100}%`);
  el.style.setProperty("--pb", `${(g.b.p / total) * 100}%`);
  el.classList.toggle("level", g.draw !== undefined);
  const put = (s: string, t: string) => { el.querySelectorAll(s).forEach((n) => { if (n.textContent !== t) n.textContent = t; }); };
  put(".g-a", g.a.name); put(".g-b", g.b.name); put(".g-pa", oa); put(".g-pb", ob);
  put(".g-head", g.head); put(".g-note", g.note); put(".g-sport", g.sport); put(".g-live", g.live ? "Live" : "Up next");
  put(".g-draw b", g.draw === undefined ? "" : percent(g.draw));
  el.classList.toggle("is-live", g.live);
  el.setAttribute("aria-label", `${g.a.name} ${oa}, ${g.b.name} ${ob}${g.draw === undefined ? "" : `, draw ${percent(g.draw)}`}. ${g.live ? `Live, ${g.head}, ${g.note}` : `${g.note}, ${g.head}`}. ${g.sport}`);
}
function draw() {
  if (games.length < 3) return;
  section.hidden = false;
  const lead = games.find((g) => g.id === chosen) ?? games[0];
  paint(stage, lead);
  const rest = games.slice(0, 6);
  if (list.dataset.ids !== rest.map((g) => g.id).join()) {
    list.dataset.ids = rest.map((g) => g.id).join();
    list.replaceChildren(...rest.map((g) => {
      const li = document.createElement("li"), b = document.createElement("button");
      b.type = "button"; b.className = "line";
      b.innerHTML = coats('<span class="g-side"><span class="g-a"></span><b class="g-pa"></b></span><span class="g-win"><b class="g-head"></b><span class="g-note"></span></span><span class="g-side"><span class="g-b"></span><b class="g-pb"></b></span>');
      b.onclick = () => { chosen = g.id; draw(); };
      li.append(b);
      return li;
    }));
  }
  rest.forEach((g, i) => {
    const b = list.children[i].firstElementChild as HTMLElement;
    paint(b, g);
    b.setAttribute("aria-pressed", String(g.id === lead.id));
  });
}

async function load() {
  const stamp = (ms: number) => new Date(Math.floor(ms / 3e5) * 3e5).toISOString().slice(0, 19) + "Z";
  const [live, next] = await Promise.allSettled([
    json(`${BASE}&live=true&limit=30`),
    json(`${BASE}&tag_slug=games&limit=16&start_time_min=${stamp(Date.now())}&start_time_max=${stamp(Date.now() + 36 * 36e5)}`),
  ]);
  const rows = (r: PromiseSettledResult<any>, isLive: boolean) => (r.status === "fulfilled" ? r.value : [])
    .map(read).filter((g: Game | null): g is Game => !!g && g.live === isLive)
    .sort((x: Game, y: Game) => y.volume - x.volume);
  const on = rows(live, true), soon = rows(next, false).filter((g: Game) => g.start > Date.now());
  if (on.length + soon.length < 3) return;
  const take = Math.min(on.length, Math.max(3, 6 - soon.length));
  const fresh = [...on.slice(0, take), ...soon.slice(0, 6 - take)];
  // The same games keep their places, so nothing moves under a pointer.
  const kept = games.map((g) => fresh.find((f) => f.id === g.id)).filter(Boolean) as Game[];
  games = kept.length === fresh.length ? kept : fresh;
  draw();
}
load().catch(() => {});
setInterval(() => { if (!document.hidden) load().catch(() => {}); }, 30000);
