/**
 * Live plays for Pulse's game scenes.
 *
 * Polymarket's sports feed has the score and clock but not where anything
 * happens. For three leagues, free public play-by-play does: the NHL's own
 * API (x/y of every shot, hit and faceoff) and ESPN's (x/y of every NBA shot,
 * the ball's spot on every NFL play). This route finds the game a market is
 * about, reads its plays once for everyone (cached a few seconds at the
 * edge, so a busy game costs the source one request per cache window), and
 * returns them in one shape, in the scene's own coordinates:
 *
 * - `x` runs 0…1 along the playing surface, `y` 0…1 across it.
 * - The app's first team (`home` in the request) always attacks towards
 *   x = 1, the second towards x = 0, whatever end the real teams use.
 * - `side` is `home` or `away` in the request's terms, not the venue's.
 *
 * It's read-only and holds nothing about the caller.
 */

export type League = 'nhl' | 'nba' | 'nfl';
export type Side = 'home' | 'away';

export interface Play {
  id: string;
  side: Side;
  /** shot, miss, block, goal, hit, faceoff, giveaway, takeaway, penalty (NHL);
   *  shot, miss, free-throw (NBA); run, pass, kick, punt, score, turnover, other (NFL). */
  kind: string;
  x: number;
  y: number;
  /** NFL: where the play ended, on the same axis as `x`. */
  toX?: number;
  period: number;
  clock?: string;
  text: string;
  points?: number;
  made?: boolean;
}

export interface FieldSpot {
  /** Who has the ball. */
  side: Side;
  /** The ball's spot and the line to gain, 0…1 along the field. */
  ball: number;
  firstDown?: number;
  /** Where this drive began. */
  driveStart?: number;
  down?: number;
  distance?: number;
  text?: string;
}

/** One score, for the game's flow: every one, not only the newest plays. */
export interface Score {
  side: Side;
  points: number;
  period: number;
  /** Time left in the period, "MM:SS". */
  clock?: string;
}

export interface PlaysResponse {
  league: League;
  source: 'NHL' | 'ESPN';
  gameId: string;
  state: 'pre' | 'live' | 'final';
  period?: number;
  plays: Play[];
  /** Every score of the game, oldest first. */
  scoring: Score[];
  field?: FieldSpot;
}

function scoring(plays: Play[]): Score[] {
  return plays
    .filter((p) => p.made && (p.points ?? 0) > 0)
    .map((p) => ({ side: p.side, points: p.points ?? 0, period: p.period, ...(p.clock ? { clock: p.clock } : {}) }));
}

export interface TeamQuery {
  abbreviation: string;
  name: string;
}

type Fetcher = (url: string) => Promise<unknown>;

const NHL = 'https://api-web.nhle.com/v1';
const ESPN = 'https://site.api.espn.com/apis/site/v2/sports';
const ESPN_PATH: Record<League, string> = {
  nhl: 'hockey/nhl',
  nba: 'basketball/nba',
  nfl: 'football/nfl',
};

/** The most plays one response carries: the newest, which is what's drawn. */
export const MAX_PLAYS = 60;

// MARK: Matching a market's teams to a game

/** Lower-case letters and digits only. */
function squash(text: string): string {
  return text.toLowerCase().normalize('NFKD').replace(/[^a-z0-9]/g, '');
}

/** Abbreviations the sources spell differently from Polymarket. */
const ALIASES: Record<string, string[]> = {
  sas: ['sa'], sa: ['sas'],
  nyk: ['ny'], ny: ['nyk'],
  gsw: ['gs'], gs: ['gsw'],
  nop: ['no'], no: ['nop'],
  uta: ['utah', 'utk'], utah: ['uta'],
  was: ['wsh'], wsh: ['was'],
  pho: ['phx'], phx: ['pho'],
  bkn: ['bk', 'bkn'],
  lar: ['la'], lac: ['lac'],
  jax: ['jac'], jac: ['jax'],
  tbl: ['tb'], tb: ['tbl'],
  njd: ['nj'], nj: ['njd'],
  lak: ['la'], sjs: ['sj'], sj: ['sjs'],
};

/** Whether a team the market names is this team of the source's. */
export function sameTeam(query: TeamQuery, abbreviation: string, names: string[]): boolean {
  const a = squash(query.abbreviation);
  const b = squash(abbreviation);
  if (a && b && (a === b || (ALIASES[a] ?? []).includes(b))) return true;
  const wanted = squash(query.name);
  if (!wanted) return false;
  return names.some((name) => {
    const n = squash(name);
    // "Spurs" is in "San Antonio Spurs" and the reverse, but "LA" must not
    // match every team with an L and an A in it.
    return n.length >= 4 && (n === wanted || wanted.endsWith(n) || n.endsWith(wanted));
  });
}

/** A source game's two teams, and which of them is the market's first team. */
function orient(
  home: TeamQuery,
  away: TeamQuery,
  sourceHome: { abbreviation: string; names: string[] },
  sourceAway: { abbreviation: string; names: string[] },
): 'same' | 'swapped' | undefined {
  if (sameTeam(home, sourceHome.abbreviation, sourceHome.names) && sameTeam(away, sourceAway.abbreviation, sourceAway.names)) {
    return 'same';
  }
  if (sameTeam(home, sourceAway.abbreviation, sourceAway.names) && sameTeam(away, sourceHome.abbreviation, sourceHome.names)) {
    return 'swapped';
  }
  return undefined;
}

/** `YYYY-MM-DD` and the day before, since US evening games are next-day UTC. */
function dates(start: Date): string[] {
  const day = (d: Date) => d.toISOString().slice(0, 10);
  return [day(start), day(new Date(start.getTime() - 86_400_000))];
}

// MARK: Coordinates

const clamp = (v: number) => Math.min(1, Math.max(0, v));
const round = (v: number) => Math.round(clamp(v) * 1000) / 1000;

/**
 * NHL: feet from centre ice, x −100…100 along the rink, y −42.5…42.5. A play
 * says which end the venue's home team defends; turn the rink so the
 * market's first team attacks x = 1.
 */
export function nhlSpot(x: number, y: number, venueHomeDefends: string | undefined, swapped: boolean): { x: number; y: number } {
  let nx = (x + 100) / 200;
  let ny = (42.5 - y) / 85;
  // The venue's home team attacks +x when it defends the left end.
  const venueHomeAttacksRight = venueHomeDefends !== 'right';
  const firstAttacksRight = swapped ? !venueHomeAttacksRight : venueHomeAttacksRight;
  if (!firstAttacksRight) {
    nx = 1 - nx;
    ny = 1 - ny;
  }
  return { x: round(nx), y: round(ny) };
}

/**
 * NBA (ESPN): a shot's x is 0…50 ft across the court, y its feet out from
 * the hoop it's aimed at, which sits 5.25 ft in from the baseline of a
 * 94 ft court. Each side shoots at its own end.
 */
export function nbaSpot(x: number, y: number, side: Side): { x: number; y: number } {
  const fromBaseline = (5.25 + y) / 94;
  const across = x / 50;
  return side === 'home'
    ? { x: round(1 - fromBaseline), y: round(across) }
    : { x: round(fromBaseline), y: round(1 - across) };
}

/**
 * NFL (ESPN): yards to the end zone the offence attacks, on a 120-yard
 * field (two 10-yard end zones). The first team attacks x = 1.
 */
export function nflSpot(yardsToEndzone: number, side: Side): number {
  const gained = 100 - yardsToEndzone;
  const yards = side === 'home' ? 10 + gained : 110 - gained;
  return round(yards / 120);
}

// MARK: NHL

const NHL_KINDS: Record<string, string> = {
  'shot-on-goal': 'shot',
  'missed-shot': 'miss',
  'blocked-shot': 'block',
  goal: 'goal',
  hit: 'hit',
  faceoff: 'faceoff',
  giveaway: 'giveaway',
  takeaway: 'takeaway',
  penalty: 'penalty',
};

const NHL_WORDS: Record<string, string> = {
  shot: 'Shot', miss: 'Missed shot', block: 'Blocked shot', goal: 'Goal', hit: 'Hit',
  faceoff: 'Faceoff won', giveaway: 'Giveaway', takeaway: 'Takeaway', penalty: 'Penalty',
};

const NHL_ACTOR: Record<string, string> = {
  shot: 'shootingPlayerId', miss: 'shootingPlayerId', block: 'shootingPlayerId', goal: 'scoringPlayerId',
  hit: 'hittingPlayerId', faceoff: 'winningPlayerId', giveaway: 'playerId', takeaway: 'playerId',
  penalty: 'committedByPlayerId',
};

async function nhl(home: TeamQuery, away: TeamQuery, start: Date, get: Fetcher): Promise<PlaysResponse | undefined> {
  for (const date of dates(start)) {
    const board = (await get(`${NHL}/score/${date}`)) as { games?: any[] };
    for (const game of board.games ?? []) {
      const h = { abbreviation: game.homeTeam?.abbrev ?? '', names: [game.homeTeam?.name?.default ?? ''] };
      const a = { abbreviation: game.awayTeam?.abbrev ?? '', names: [game.awayTeam?.name?.default ?? ''] };
      const way = orient(home, away, h, a);
      if (!way) continue;
      const feed = (await get(`${NHL}/gamecenter/${game.id}/play-by-play`)) as any;
      return nhlPlays(feed, way === 'swapped');
    }
  }
  return undefined;
}

export function nhlPlays(feed: any, swapped: boolean): PlaysResponse {
  const venueHome = feed.homeTeam?.id;
  const names = new Map<number, string>();
  for (const spot of feed.rosterSpots ?? []) names.set(spot.playerId, spot.lastName?.default ?? '');
  const plays: Play[] = [];
  for (const play of feed.plays ?? []) {
    const kind = NHL_KINDS[play.typeDescKey];
    const d = play.details ?? {};
    if (!kind || typeof d.xCoord !== 'number' || typeof d.yCoord !== 'number') continue;
    const venueSide: Side = d.eventOwnerTeamId === venueHome ? 'home' : 'away';
    const side: Side = swapped ? (venueSide === 'home' ? 'away' : 'home') : venueSide;
    const spot = nhlSpot(d.xCoord, d.yCoord, play.homeTeamDefendingSide, swapped);
    const who = names.get(d[NHL_ACTOR[kind]]);
    plays.push({
      id: String(play.eventId),
      side,
      kind,
      ...spot,
      period: play.periodDescriptor?.number ?? 0,
      clock: play.timeRemaining,
      text: who ? `${NHL_WORDS[kind]} · ${who}` : NHL_WORDS[kind],
      ...(kind === 'goal' ? { points: 1, made: true } : {}),
    });
  }
  const state = feed.gameState === 'LIVE' || feed.gameState === 'CRIT' ? 'live'
    : feed.gameState === 'OFF' || feed.gameState === 'FINAL' ? 'final' : 'pre';
  return {
    league: 'nhl',
    source: 'NHL',
    gameId: String(feed.id),
    state,
    period: feed.periodDescriptor?.number,
    plays: plays.slice(-MAX_PLAYS),
    scoring: scoring(plays),
  };
}

// MARK: ESPN (NBA, NFL)

async function espn(league: League, home: TeamQuery, away: TeamQuery, start: Date, get: Fetcher): Promise<PlaysResponse | undefined> {
  for (const date of dates(start)) {
    const board = (await get(`${ESPN}/${ESPN_PATH[league]}/scoreboard?dates=${date.replace(/-/g, '')}`)) as { events?: any[] };
    for (const event of board.events ?? []) {
      const teams = event.competitions?.[0]?.competitors ?? [];
      const pick = (where: string) => {
        const team = teams.find((c: any) => c.homeAway === where)?.team ?? {};
        return { abbreviation: team.abbreviation ?? '', names: [team.displayName, team.shortDisplayName, team.name].filter(Boolean) };
      };
      const way = orient(home, away, pick('home'), pick('away'));
      if (!way) continue;
      const summary = await get(`${ESPN}/${ESPN_PATH[league]}/summary?event=${event.id}`);
      const swapped = way === 'swapped';
      return league === 'nba' ? nbaPlays(summary, swapped)
        : league === 'nfl' ? nflPlays(summary, swapped) : espnHockeyPlays(summary, swapped);
    }
  }
  return undefined;
}

/** The source's two team ids, by the market's sides. */
function espnSides(summary: any, swapped: boolean): Map<string, Side> {
  const sides = new Map<string, Side>();
  for (const c of summary.header?.competitions?.[0]?.competitors ?? []) {
    const venueSide: Side = c.homeAway === 'home' ? 'home' : 'away';
    sides.set(String(c.team?.id ?? c.id), swapped ? (venueSide === 'home' ? 'away' : 'home') : venueSide);
  }
  return sides;
}

function espnState(summary: any): PlaysResponse['state'] {
  const state = summary.header?.competitions?.[0]?.status?.type?.state;
  return state === 'in' ? 'live' : state === 'post' ? 'final' : 'pre';
}

const ESPN_HOCKEY_KINDS: Record<string, string> = {
  Shot: 'shot', Missed: 'miss', Blocked: 'block', Goal: 'goal', Hit: 'hit',
  'Face Off': 'faceoff', Giveaway: 'giveaway', Takeaway: 'takeaway',
};

/** Words that end the player's name in ESPN's hockey text. */
const HOCKEY_NAME_END = /^(goal|wrist|snap|slap|backhand|tip|deflect|wrap|shot|bat|poke|between|cradle|faceoff|hit)/i;

function hockeyName(kind: string, text: string): string | undefined {
  if (kind === 'giveaway' || kind === 'takeaway') return text.split(' by ')[1]?.trim().split(' ').at(-1);
  const name: string[] = [];
  for (const word of text.split(' ')) {
    if (HOCKEY_NAME_END.test(word) || !/^[A-Z]/.test(word)) break;
    name.push(word);
  }
  return name.length >= 2 ? name.at(-1) : undefined;
}

/**
 * ESPN's NHL play-by-play: the same rink coordinates as the NHL's own,
 * but without which end each team defends, and with the clock counting
 * up. The end comes from where each team shoots in each period.
 */
export function espnHockeyPlays(summary: any, swapped: boolean): PlaysResponse {
  const sides = espnSides(summary, swapped);
  // The first team's attacking direction per period: + for right.
  const pull = new Map<number, number>();
  for (const play of summary.plays ?? []) {
    const kind = ESPN_HOCKEY_KINDS[play.type?.text];
    const x = play.coordinate?.x;
    if (!['shot', 'miss', 'goal'].includes(kind) || typeof x !== 'number') continue;
    const side = sides.get(String(play.team?.id));
    if (!side) continue;
    const period = play.period?.number ?? 0;
    pull.set(period, (pull.get(period) ?? 0) + (side === 'home' ? x : -x));
  }
  const plays: Play[] = [];
  for (const play of summary.plays ?? []) {
    const kind = ESPN_HOCKEY_KINDS[play.type?.text];
    const c = play.coordinate;
    if (!kind || typeof c?.x !== 'number' || typeof c?.y !== 'number') continue;
    const side = sides.get(String(play.team?.id));
    if (!side) continue;
    const period = play.period?.number ?? 0;
    const firstAttacksRight = (pull.get(period) ?? 1) >= 0;
    let nx = (c.x + 100) / 200;
    let ny = (42.5 - c.y) / 85;
    if (!firstAttacksRight) {
      nx = 1 - nx;
      ny = 1 - ny;
    }
    const who = hockeyName(kind, String(play.text ?? ''));
    const elapsed = clockSeconds(play.clock?.displayValue);
    plays.push({
      id: String(play.id),
      side,
      kind,
      x: round(nx),
      y: round(ny),
      period,
      ...(elapsed !== undefined ? { clock: mmss(Math.max(0, (period > 3 ? 5 : 20) * 60 - elapsed)) } : {}),
      text: who ? `${NHL_WORDS[kind]} · ${who}` : NHL_WORDS[kind],
      ...(kind === 'goal' ? { points: 1, made: true } : {}),
    });
  }
  return {
    league: 'nhl',
    source: 'ESPN',
    gameId: String(summary.header?.id ?? ''),
    state: espnState(summary),
    period: plays.at(-1)?.period,
    plays: plays.slice(-MAX_PLAYS),
    scoring: scoring(plays),
  };
}

function clockSeconds(text: unknown): number | undefined {
  const parts = String(text ?? '').split(':').map(Number);
  if (parts.length !== 2 || parts.some((n) => !Number.isFinite(n))) return undefined;
  return parts[0] * 60 + parts[1];
}

function mmss(seconds: number): string {
  const s = Math.round(seconds);
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
}

export function nbaPlays(summary: any, swapped: boolean): PlaysResponse {
  const sides = espnSides(summary, swapped);
  const plays: Play[] = [];
  for (const play of summary.plays ?? []) {
    if (!play.shootingPlay) continue;
    const side = sides.get(String(play.team?.id));
    if (!side) continue;
    const c = play.coordinate ?? {};
    // Free throws carry a placeholder spot: put them on the line.
    const freeThrow = typeof c.x !== 'number' || Math.abs(c.x) > 1000 || /free throw/i.test(play.text ?? '');
    const spot = freeThrow ? nbaSpot(25, 13.75, side) : nbaSpot(c.x, c.y, side);
    const made = Boolean(play.scoringPlay);
    plays.push({
      id: String(play.id),
      side,
      kind: freeThrow ? 'free-throw' : made ? 'shot' : 'miss',
      ...spot,
      period: play.period?.number ?? 0,
      clock: play.clock?.displayValue,
      text: play.text ?? '',
      points: made ? Number(play.scoreValue ?? 0) : 0,
      made,
    });
  }
  const competition = summary.header?.competitions?.[0];
  return {
    league: 'nba',
    source: 'ESPN',
    gameId: String(summary.header?.id ?? competition?.id ?? ''),
    state: espnState(summary),
    period: competition?.status?.period,
    plays: plays.slice(-MAX_PLAYS),
    scoring: scoring(plays),
  };
}

function nflKind(play: any): string {
  const type = String(play.type?.text ?? '').toLowerCase();
  if (play.scoringPlay) return 'score';
  if (/interception|fumble/.test(type)) return 'turnover';
  if (/punt/.test(type)) return 'punt';
  if (/field goal|kickoff|extra point/.test(type)) return 'kick';
  if (/pass/.test(type)) return 'pass';
  if (/rush/.test(type)) return 'run';
  return 'other';
}

/** Clock events, not plays: nothing moves. */
const NFL_PAUSES = /timeout|end period|end of (half|game|quarter)|two-minute warning/i;

export function nflPlays(summary: any, swapped: boolean): PlaysResponse {
  const sides = espnSides(summary, swapped);
  const drives: any[] = [...(summary.drives?.previous ?? [])];
  if (summary.drives?.current) drives.push(summary.drives.current);
  const plays: Play[] = [];
  const scores: Score[] = [];
  // ESPN gives the running score, not each score's points: take the change.
  let venue = { home: 0, away: 0 };
  let field: FieldSpot | undefined;
  for (const drive of drives) {
    const side = sides.get(String(drive.team?.id));
    if (!side) continue;
    for (const play of drive.plays ?? []) {
      if (typeof play.homeScore === 'number' && typeof play.awayScore === 'number') {
        const gained = { home: play.homeScore - venue.home, away: play.awayScore - venue.away };
        for (const venueSide of ['home', 'away'] as const) {
          if (gained[venueSide] <= 0) continue;
          const scorer: Side = swapped ? (venueSide === 'home' ? 'away' : 'home') : venueSide;
          scores.push({ side: scorer, points: gained[venueSide], period: play.period?.number ?? 0,
            ...(play.clock?.displayValue ? { clock: play.clock.displayValue } : {}) });
        }
        venue = { home: play.homeScore, away: play.awayScore };
      }
      if (NFL_PAUSES.test(String(play.type?.text ?? ''))) continue;
      const from = play.start?.yardsToEndzone;
      const to = play.end?.yardsToEndzone;
      // Each spot is measured for the team with the ball at that moment.
      const startSide = sides.get(String(play.start?.team?.id)) ?? side;
      const endSide = sides.get(String(play.end?.team?.id)) ?? side;
      if (typeof from !== 'number') continue;
      plays.push({
        id: String(play.id),
        side: startSide,
        kind: nflKind(play),
        x: nflSpot(from, startSide),
        ...(typeof to === 'number' ? { toX: nflSpot(to, endSide) } : {}),
        y: 0.5,
        period: play.period?.number ?? 0,
        clock: play.clock?.displayValue,
        text: play.text ?? '',
        ...(play.scoringPlay ? { points: Number(play.scoreValue ?? 0), made: true } : {}),
      });
    }
    // The spot after the drive's latest play.
    const last = (drive.plays ?? []).at(-1);
    const end = last?.end;
    if (end && typeof end.yardsToEndzone === 'number') {
      const holder = sides.get(String(end.team?.id)) ?? side;
      const ball = nflSpot(end.yardsToEndzone, holder);
      const toGain = typeof end.distance === 'number' && end.distance > 0 ? Math.max(0, end.yardsToEndzone - end.distance) : undefined;
      // The drive's first snap by its own offence (a kickoff before it is the other team's).
      const firstSnap = (drive.plays ?? []).find((p: any) =>
        sides.get(String(p.start?.team?.id)) === side && typeof p.start?.yardsToEndzone === 'number' && nflKind(p) !== 'kick');
      const start = firstSnap ? nflSpot(firstSnap.start.yardsToEndzone, side) : undefined;
      field = {
        side: holder,
        ball,
        ...(toGain !== undefined ? { firstDown: nflSpot(toGain, holder) } : {}),
        ...(start !== undefined ? { driveStart: start } : {}),
        ...(typeof end.down === 'number' && end.down > 0 ? { down: end.down } : {}),
        ...(typeof end.distance === 'number' ? { distance: end.distance } : {}),
        ...(end.downDistanceText ? { text: end.downDistanceText } : {}),
      };
    }
  }
  const competition = summary.header?.competitions?.[0];
  return {
    league: 'nfl',
    source: 'ESPN',
    gameId: String(summary.header?.id ?? competition?.id ?? ''),
    state: espnState(summary),
    period: competition?.status?.period,
    plays: plays.slice(-MAX_PLAYS),
    scoring: scores,
    ...(field ? { field } : {}),
  };
}

// MARK: Route

/** `?league=nhl&home=NYR|New York Rangers&away=NJD|New Jersey Devils&start=2026-12-22T23:00:00Z` */
export function parseQuery(url: URL): { league: League; home: TeamQuery; away: TeamQuery; start: Date } | string {
  const league = url.searchParams.get('league');
  if (league !== 'nhl' && league !== 'nba' && league !== 'nfl') return 'unsupported league';
  const team = (key: string): TeamQuery | undefined => {
    const raw = url.searchParams.get(key);
    if (!raw || raw.length > 80) return undefined;
    const [abbreviation, name] = raw.split('|');
    return { abbreviation: (abbreviation ?? '').slice(0, 8), name: (name ?? '').slice(0, 60) };
  };
  const home = team('home');
  const away = team('away');
  if (!home || !away) return 'home and away are required';
  const start = new Date(url.searchParams.get('start') ?? Date.now());
  if (Number.isNaN(start.getTime())) return 'bad start';
  return { league, home, away, start };
}

export async function findPlays(
  league: League, home: TeamQuery, away: TeamQuery, start: Date, get: Fetcher,
): Promise<PlaysResponse | undefined> {
  if (league !== 'nhl') return espn(league, home, away, start, get);
  // The NHL's own feed first; it can refuse cloud servers, so ESPN's
  // (the same coordinates) stands in.
  try {
    const own = await nhl(home, away, start, get);
    if (own) return own;
  } catch {
    // fall through to ESPN
  }
  return espn('nhl', home, away, start, get);
}
