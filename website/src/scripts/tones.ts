// The two colours a match is painted in, the same rule the app uses: each team
// keeps its hue, brought to one depth that white text reads on, and a pair that
// looks alike gets slate on one side.
const HOUSE = "#5B3FE0", SLATE = "#33333C";
type Lch = { l: number; c: number; h: number };

function lch(hex?: string | null): Lch | null {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex ?? "");
  if (!m) return null;
  const [r, g, b] = [0, 2, 4].map((i) => parseInt(m[1].slice(i, i + 2), 16) / 255).map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  const x = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const y = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const z = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  const a = 1.9779984951 * x - 2.428592205 * y + 0.4505937099 * z, bb = 0.0259040371 * x + 0.7827717662 * y - 0.808675766 * z;
  return { l: 0.2104542553 * x + 0.793617785 * y - 0.0040720468 * z, c: Math.hypot(a, bb), h: Math.atan2(bb, a) };
}
const hue = (x: Lch | null) => !!x && x.c >= 0.03;
const deep = ({ l, c, h }: Lch) =>
  `oklch(${Math.min(0.5, Math.max(0.4, l)).toFixed(3)} ${Math.min(0.17, Math.max(0.09, c)).toFixed(3)} ${((h * 180) / Math.PI).toFixed(1)})`;

export function tones(first?: string | null, second?: string | null): [string, string] {
  const a = lch(first), b = lch(second);
  if (!hue(a) && !hue(b)) return a && !b ? [SLATE, HOUSE] : [HOUSE, SLATE];
  if (hue(a) && hue(b) && Math.abs(Math.atan2(Math.sin(a!.h - b!.h), Math.cos(a!.h - b!.h))) < 0.6) return [deep(a!), SLATE];
  return [hue(a) ? deep(a!) : SLATE, hue(b) ? deep(b!) : SLATE];
}
