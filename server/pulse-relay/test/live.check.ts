// Run by hand (not in CI): checks the lookup against the live sources.
import { findPlays } from '../src/plays';
const get = async (u: string) => { const r = await fetch(u); if (!r.ok) throw new Error(`${r.status} ${u}`); return r.json(); };
const cases: [any, any, any, string][] = [
  ['nhl', { abbreviation: 'NYR', name: 'New York Rangers' }, { abbreviation: 'NJD', name: 'New Jersey Devils' }, '2026-12-23T00:00:00Z'],
  ['nba', { abbreviation: 'OKC', name: 'Oklahoma City Thunder' }, { abbreviation: 'DET', name: 'Detroit Pistons' }, '2026-12-23T01:00:00Z'],
  ['nfl', { abbreviation: 'KC', name: 'Kansas City Chiefs' }, { abbreviation: 'NE', name: 'New England Patriots' }, '2026-12-22T01:15:00Z'],
  ['nba', { abbreviation: 'SAS', name: 'San Antonio Spurs' }, { abbreviation: 'BKN', name: 'Brooklyn Nets' }, '2026-12-23T23:30:00Z'],
];
async function main() {
  for (const [league, home, away, start] of cases) {
    const out = await findPlays(league, home, away, new Date(start), get);
    if (!out) { console.log(league, home.abbreviation, away.abbreviation, '-> not found'); continue; }
    const last = out.plays.at(-1);
    console.log(league, out.gameId, out.state, `${out.plays.length} plays, ${out.scoring.length} scores`, '| last:', last?.kind, last?.side, last?.x, last?.y, '|', (last?.text ?? '').slice(0, 50), out.field ? `| field ${JSON.stringify(out.field)}` : '');
  }
}
main();
