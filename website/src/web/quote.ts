// What an order would really do, worked out against the live book. The same
// rules as the iPhone app (PulseCore/Trading/QuoteEngine.swift).
import type { Book, Level, Market, Rates } from "./api";

export type Quote = {
  shares: number;
  cash: number; // spent on a buy, received on a sell, before fees
  average: number;
  worst: number;
  full: boolean; // the book can take all of it
};
const NONE: Quote = { shares: 0, cash: 0, average: 0, worst: 0, full: true };

function walk(rows: Level[], want: number, inCash: boolean): Quote {
  if (!(want > 0) || !rows.length) return { ...NONE, full: !(want > 0) };
  let left = want, shares = 0, cash = 0, worst = 0;
  for (const { p, s } of rows) {
    if (left <= 1e-9) break;
    const take = Math.min(s, inCash ? left / p : left);
    shares += take;
    cash += take * p;
    left -= inCash ? take * p : take;
    worst = p;
  }
  return { shares, cash, average: shares ? cash / shares : 0, worst, full: left <= 1e-6 };
}
export const buy = (cash: number, book: Book) => walk(book.asks, cash, true);
export const sell = (shares: number, book: Book) => walk(book.bids, shares, false);

/** Polymarket's fee and Pulse's, for display before you confirm. */
export function fees(cash: number, average: number, market: Market, rates: Rates | null, takes: boolean): number | null {
  if (!rates) return null;
  if (!(cash > 0) || !(average > 0)) return 0;
  const shares = cash / average;
  const platform = takes ? shares * market.fee.rate * (average * (1 - average)) ** market.fee.exponent : 0;
  return platform + cash * (takes ? rates.taker : rates.maker);
}

/** The most dollars a buy can be so that it and its fees fit in `cash`. */
export function fits(cash: number, average: number, market: Market, rates: Rates | null): number {
  if (!(average > 0) || !rates) return cash;
  const each = market.fee.rate * (average * (1 - average)) ** market.fee.exponent;
  return cash / (1 + each / average + rates.taker);
}

/** A typed price, brought onto the market's own steps. */
export const onTick = (p: number, tick: number) => {
  const steps = Math.round(p / tick), top = Math.round(1 / tick) - 1;
  return +(Math.min(top, Math.max(1, steps)) * tick).toFixed(6);
};
/** Whole hundredths, never rounded up to more than there is. */
export const down = (n: number, places = 2) => Math.floor(n * 10 ** places + 1e-7) / 10 ** places;
