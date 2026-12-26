export const pct = (p: number) => (p >= 0.995 ? ">99%" : p < 0.005 ? "<1%" : `${Math.round(p * 100)}%`);
export const cents = (p: number) => `${Number((p * 100).toFixed(1))}¢`;
export const usd = (n: number) => n.toLocaleString("en-US", { style: "currency", currency: "USD" });
export const signed = (n: number) => `${n < 0 ? "−" : "+"}${usd(Math.abs(n))}`;
export const big = (n: number) => "$" + Intl.NumberFormat("en-US", { notation: "compact", maximumFractionDigits: 1 }).format(n);
export const count = (n: number) => n.toLocaleString("en-US", { maximumFractionDigits: 2 });
/** Two sides are one price, so what's shown always adds to 100. */
export const pair = (p: number): [string, string] => {
  if (p < 0.005 || p >= 0.995) return p < 0.5 ? ["<1%", ">99%"] : [">99%", "<1%"];
  const a = Math.round(p * 100);
  return [`${a}%`, `${100 - a}%`];
};
export const day = (iso: string) => {
  const d = new Date(iso);
  if (isNaN(+d)) return "";
  return d.toLocaleDateString("en-US", { month: "short", day: "numeric", ...(d.getFullYear() !== new Date().getFullYear() && { year: "numeric" }) });
};
export const clock = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
export function when(ms: number) {
  const d = new Date(ms), days = Math.round((new Date(ms).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 864e5);
  return days <= 0 ? "Today" : days === 1 ? "Tomorrow" : d.toLocaleDateString([], { weekday: "long" });
}
export function ago(ms: number) {
  const m = Math.max(0, Math.round((Date.now() - ms) / 6e4));
  return m < 1 ? "Just now" : m < 60 ? `${m} min ago` : m < 1440 ? `${Math.round(m / 60)} h ago` : day(new Date(ms).toISOString());
}
