import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { sportsPlays } from '../src/index';
import { espnHockeyPlays, findPlays, MAX_PLAYS, nbaPlays, nbaSpot, nflPlays, nflSpot, nhlPlays, nhlSpot, parseQuery, sameTeam } from '../src/plays';

// Real payloads from the sources, trimmed to the fields the parser reads.
const fixture = (name: string) =>
  JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), 'fixtures', name), 'utf8'));

describe('team matching', () => {
  it('matches by abbreviation, alias or nickname', () => {
    expect(sameTeam({ abbreviation: 'NYR', name: 'Rangers' }, 'NYR', ['Rangers'])).toBe(true);
    expect(sameTeam({ abbreviation: 'SAS', name: 'San Antonio Spurs' }, 'SA', ['San Antonio Spurs', 'Spurs'])).toBe(true);
    expect(sameTeam({ abbreviation: '', name: 'Thunder' }, 'OKC', ['Oklahoma City Thunder', 'Thunder'])).toBe(true);
  });

  it("doesn't match on short fragments or other teams", () => {
    expect(sameTeam({ abbreviation: 'LAL', name: 'Lakers' }, 'LAC', ['LA Clippers', 'Clippers'])).toBe(false);
    expect(sameTeam({ abbreviation: '', name: 'LA' }, 'LAC', ['LA', 'Clippers'])).toBe(false);
  });
});

describe('coordinates', () => {
  it('puts the first team attacking x = 1 in every sport', () => {
    // A shot near the right-hand net while the venue's home team defends the left.
    expect(nhlSpot(89, 0, 'left', false).x).toBeGreaterThan(0.9);
    // The same play, with the market's teams in the venue's opposite order.
    expect(nhlSpot(89, 0, 'left', true).x).toBeLessThan(0.1);
    // A dunk by each side lands at its own hoop.
    expect(nbaSpot(25, 0, 'home').x).toBeCloseTo(1 - 5.25 / 94, 3);
    expect(nbaSpot(25, 0, 'away').x).toBeCloseTo(5.25 / 94, 3);
    // Own 25, first team: 35 yards into a 120-yard field.
    expect(nflSpot(75, 'home')).toBeCloseTo(35 / 120, 3);
    expect(nflSpot(75, 'away')).toBeCloseTo(85 / 120, 3);
  });
});

describe('NHL play-by-play', () => {
  const feed = fixture('nhl-pbp.json');

  it('reads every play with a spot, by side, and names the scorer', () => {
    const out = nhlPlays(feed, false);
    expect(out.source).toBe('NHL');
    expect(out.state).toBe('final');
    expect(out.plays.length).toBe(MAX_PLAYS);
    const goals = nhlPlays({ ...feed, plays: feed.plays.filter((p: any) => p.typeDescKey === 'goal') }, false).plays;
    expect(goals.length).toBe(5);
    // NYR (venue home, the market's first team here) scored 3 of 5.
    expect(goals.filter((g) => g.side === 'home').length).toBe(3);
    // Every goal is in the attacking third of the side that scored.
    for (const goal of goals) {
      if (goal.side === 'home') expect(goal.x).toBeGreaterThan(0.6);
      else expect(goal.x).toBeLessThan(0.4);
      expect(goal.text.startsWith('Goal · ')).toBe(true);
    }
  });

  it('keeps every goal for the game flow, beyond the newest plays', () => {
    const out = nhlPlays(feed, false);
    expect(out.scoring.length).toBe(5);
    expect(out.scoring.reduce((n, s) => n + (s.side === 'home' ? 1 : 0), 0)).toBe(3);
  });

  it('turns everything round when the market lists the teams the other way', () => {
    const goals = nhlPlays({ ...feed, plays: feed.plays.filter((p: any) => p.typeDescKey === 'goal') }, true).plays;
    expect(goals.filter((g) => g.side === 'away').length).toBe(3);
    for (const goal of goals) {
      if (goal.side === 'home') expect(goal.x).toBeGreaterThan(0.6);
      else expect(goal.x).toBeLessThan(0.4);
    }
  });
});

describe('hockey from ESPN', () => {
  const summary = fixture('espn-nhl-summary.json');
  const nhlFeed = fixture('nhl-pbp.json');

  it('puts every goal where the NHL feed does', () => {
    // The second period's attempts: four goals, under the newest-plays cap.
    const espnP2 = { ...summary, plays: summary.plays.filter((p: any) =>
      p.period?.number === 2 && ['Shot', 'Missed', 'Goal'].includes(p.type?.text)) };
    const nhlP2 = { ...nhlFeed, plays: nhlFeed.plays.filter((p: any) =>
      p.periodDescriptor?.number === 2 && ['shot-on-goal', 'missed-shot', 'goal'].includes(p.typeDescKey)) };
    const espnGoals = espnHockeyPlays(espnP2, false).plays.filter((p) => p.kind === 'goal');
    const nhlGoals = nhlPlays(nhlP2, false).plays.filter((p) => p.kind === 'goal');
    expect(espnGoals.length).toBe(4);
    expect(espnHockeyPlays(summary, false).scoring.length).toBe(5);
    expect(espnGoals.map((g) => [g.side, g.x, g.y])).toEqual(nhlGoals.map((g) => [g.side, g.x, g.y]));
    // The clock counts down, as the NHL's does.
    expect(espnGoals.map((g) => g.clock)).toEqual(nhlGoals.map((g) => g.clock));
    expect(espnGoals[0].text).toBe('Goal · Tarasenko');
  });

  it('turns round with the market', () => {
    const a = espnHockeyPlays(summary, false).plays[0];
    const b = espnHockeyPlays(summary, true).plays[0];
    expect(b.side).not.toBe(a.side);
    expect(b.x).toBeCloseTo(1 - a.x, 3);
  });

  it('falls back to ESPN when the NHL refuses', async () => {
    const get = async (url: string) => {
      if (url.includes('nhle.com')) throw new Error('403');
      if (url.includes('/scoreboard')) {
        return { events: [{ id: '401892985', competitions: [{ competitors: [
          { homeAway: 'home', team: { abbreviation: 'NYR', displayName: 'New York Rangers' } },
          { homeAway: 'away', team: { abbreviation: 'NJ', displayName: 'New Jersey Devils' } },
        ] }] }] };
      }
      return summary;
    };
    const out = await findPlays('nhl', { abbreviation: 'NYR', name: 'New York Rangers' },
      { abbreviation: 'NJD', name: 'New Jersey Devils' }, new Date('2026-12-23T00:00:00Z'), get);
    expect(out?.source).toBe('ESPN');
    expect(out?.scoring.length).toBe(5);
  });
});

describe('NBA play-by-play', () => {
  const summary = fixture('nba-summary.json');

  it('reads shots at their real spots, at their own hoop', () => {
    const out = nbaPlays({ ...summary, plays: summary.plays }, false);
    expect(out.source).toBe('ESPN');
    const all = nbaPlays({ ...summary }, false);
    expect(all.plays.length).toBeLessThanOrEqual(MAX_PLAYS);
    // Dunks and layups sit right by each side's hoop.
    const close = nbaPlays({ ...summary, plays: summary.plays.filter((p: any) => /dunk|layup/i.test(p.text)) }, false).plays;
    expect(close.length).toBeGreaterThan(5);
    for (const shot of close) {
      expect(shot.side === 'home' ? shot.x > 0.85 : shot.x < 0.15).toBe(true);
      expect(Math.abs(shot.y - 0.5)).toBeLessThan(0.15);
    }
  });

  it("adds up the whole game's scoring to the final score", () => {
    const out = nbaPlays(summary, false);
    const competitors = summary.header.competitions[0].competitors;
    const home = competitors.find((c: any) => c.homeAway === 'home');
    const away = competitors.find((c: any) => c.homeAway === 'away');
    const total = (side: string) => out.scoring.filter((s) => s.side === side).reduce((n, s) => n + s.points, 0);
    expect(total('home')).toBe(Number(home.score));
    expect(total('away')).toBe(Number(away.score));
  });

  it('puts free throws on the line, not at the placeholder spot', () => {
    const fts = nbaPlays(summary, false).plays.filter((p) => p.kind === 'free-throw');
    for (const ft of fts) {
      expect(ft.y).toBeCloseTo(0.5, 2);
      expect(ft.side === 'home' ? ft.x : 1 - ft.x).toBeCloseTo(1 - 19 / 94, 2);
    }
  });
});

describe('NFL drives', () => {
  const summary = fixture('nfl-summary.json');

  it('follows the ball on every play and ends at the last spot', () => {
    const out = nflPlays(summary, false);
    expect(out.plays.length).toBeGreaterThan(20);
    for (const play of out.plays) {
      expect(play.x).toBeGreaterThanOrEqual(0);
      expect(play.x).toBeLessThanOrEqual(1);
    }
    expect(out.field).toBeDefined();
    // No clock events among the plays.
    expect(out.plays.some((p) => /end of game|timeout/i.test(p.text))).toBe(false);
    // The scoring adds up to the final score.
    const competitors = summary.header.competitions[0].competitors;
    const total = (side: string) => out.scoring.filter((s) => s.side === side).reduce((n, s) => n + s.points, 0);
    expect(total('home')).toBe(Number(competitors.find((c: any) => c.homeAway === 'home').score));
    expect(total('away')).toBe(Number(competitors.find((c: any) => c.homeAway === 'away').score));
    // After NE's kickoff, KC (venue home) snapped at its own 40: 50 of 120 along.
    const firstDrive = nflPlays({ ...summary, drives: { previous: [summary.drives.previous[0]] } }, false);
    const snap = firstDrive.plays[1];
    expect(snap.side).toBe('home');
    expect(snap.x).toBeCloseTo(50 / 120, 2);
    expect(snap.toX).toBeCloseTo(47 / 120, 2);
    // The drive start is the offence's first snap, never the kickoff.
    expect(firstDrive.field?.driveStart).toBeCloseTo(50 / 120, 2);
  });
});

describe('route', () => {
  it('parses and bounds the query', () => {
    const ok = parseQuery(new URL('https://r/sports/plays?league=nhl&home=NYR|Rangers&away=NJD|Devils&start=2026-12-22T23:00:00Z'));
    expect(typeof ok).toBe('object');
    expect(parseQuery(new URL('https://r/sports/plays?league=mlb&home=a&away=b'))).toBe('unsupported league');
    expect(parseQuery(new URL('https://r/sports/plays?league=nba&home=a'))).toBe('home and away are required');
    expect(parseQuery(new URL(`https://r/sports/plays?league=nba&home=${'x'.repeat(200)}&away=b`))).toBe('home and away are required');
  });

  it('finds the game on the scoreboard and reads its plays', async () => {
    const urls: string[] = [];
    const get = async (url: string) => {
      urls.push(url);
      if (url.includes('/score/')) {
        return { games: [{ id: 2026020592, homeTeam: { abbrev: 'NYR', name: { default: 'Rangers' } }, awayTeam: { abbrev: 'NJD', name: { default: 'Devils' } } }] };
      }
      return fixture('nhl-pbp.json');
    };
    const out = await findPlays('nhl', { abbreviation: 'NJD', name: 'New Jersey Devils' }, { abbreviation: 'NYR', name: 'New York Rangers' },
      new Date('2026-12-23T00:30:00Z'), get);
    expect(out?.gameId).toBe('2026020592');
    expect(urls[1]).toContain('/gamecenter/2026020592/play-by-play');
  });

  it('only answers GET', async () => {
    const res = await sportsPlays(new Request('https://r/sports/plays?league=nhl', { method: 'POST' }), {} as never, undefined);
    expect(res.status).toBe(405);
  });

  it('serves a cached game without counting it, and never counts against wallets', async () => {
    const url = 'https://r/sports/plays?league=nhl&home=NYR&homeName=Rangers&away=NJD&awayName=Devils&start=2026-12-23T00:30:00Z';
    const asked: string[] = [];
    const env = {
      PLAYS: { limit: async () => { asked.push('plays'); return { success: false }; } },
      CALLERS: { limit: async () => { asked.push('callers'); return { success: false }; } },
    } as never;
    const cached = { match: async () => new Response('{"plays":[]}'), put: async () => undefined } as never;
    expect((await sportsPlays(new Request(url), env, cached)).status).toBe(200);
    expect(asked).toEqual([]);

    const empty = { match: async () => undefined, put: async () => undefined } as never;
    expect((await sportsPlays(new Request(url), env, empty)).status).toBe(429);
    expect(asked).toEqual(['plays']);
  });
});
