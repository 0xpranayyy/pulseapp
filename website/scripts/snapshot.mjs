// Refreshes src/data/markets.json, the prices shown before live ones arrive.
// Run with `npm run snapshot` before a deploy (Node 24 runs the .ts import).
import { writeFileSync, readFileSync, existsSync } from "node:fs";
const file = new URL("../src/data/markets.json", import.meta.url);
if (!existsSync(file)) writeFileSync(file, '{"at":"2026-01-01T00:00:00Z","markets":[]}');
const source = readFileSync(new URL("../src/scripts/markets.ts", import.meta.url), "utf8");
const { stripTypeScriptTypes } = await import("node:module");
const body = stripTypeScriptTypes(source).replace(/^import .*$/m, 'const snapshot = { at: 0, markets: [] };');
const { pick } = await import("data:text/javascript," + encodeURIComponent(body));
const url = "https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false&limit=100";
const markets = pick(await (await fetch(url)).json());
if (markets.length < 5) throw new Error("Too few questions to snapshot");
// A week of each market's prices, for the chart before live ones arrive.
for (const m of markets) {
  const { data } = await (await fetch(`https://data-api.polymarket.com/v2/prices-history?token_id=${m.token}&interval=1w&bucket_seconds=3600&limit=1000`)).json();
  m.history = (data ?? []).map((d) => [d.timestamp, d.price]);
}
writeFileSync(file, JSON.stringify({ at: new Date().toISOString(), markets }).replace(/,\{"id"/g, ',\n{"id"') + "\n");
console.log(markets.map((m) => `${Math.round(m.price * 100)}%  ${m.question}`).join("\n"));
