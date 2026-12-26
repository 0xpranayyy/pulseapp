// The two colours a match is painted in. Each team keeps its own colour, and
// the words on it turn dark or white, whichever reads. A pair that looks alike
// gets a neutral on one side.
export type Tone = { bg: string; ink: string };
type Lab = [l: number, a: number, b: number];
const INK = "#0b0b0d", WHITE = "#ffffff";
const HOUSE = lab("#5b3fe0")!, SLATE = lab("#3a3a44")!, PAPER = lab("#f4f4f6")!;

function lab(hex?: string | null): Lab | null {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex ?? "");
  if (!m) return null;
  const [r, g, b] = [0, 2, 4].map((i) => parseInt(m[1].slice(i, i + 2), 16) / 255).map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  const x = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const y = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const z = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [0.2104542553 * x + 0.793617785 * y - 0.0040720468 * z, 1.9779984951 * x - 2.428592205 * y + 0.4505937099 * z, 0.0259040371 * x + 0.7827717662 * y - 0.808675766 * z];
}
function rgb([l, a, b]: Lab) {
  const x = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3, y = (l - 0.1055613458 * a - 0.0638541728 * b) ** 3, z = (l - 0.0894841775 * a - 1.291485548 * b) ** 3;
  return [4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z, -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z, -0.0041960863 * x - 0.7034186147 * y + 1.707614701 * z].map((v) => Math.min(1, Math.max(0, v)));
}
const light = (c: Lab) => { const [r, g, b] = rgb(c); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const far = (x: Lab, y: Lab) => Math.hypot(x[0] - y[0], x[1] - y[1], x[2] - y[2]);

/** A team's colour, as close to its own as words on it allow. */
function own(hex?: string | null): Lab | null {
  const c = lab(hex);
  if (!c) return null;
  const strength = Math.hypot(c[1], c[2]);
  if (strength < 0.03) return c[0] > 0.72 ? PAPER : SLATE;
  // Near-black navies and maroons lift enough to be seen on a dark page.
  let [l, a, b] = c;
  if (l < 0.4) { const k = Math.min(1.35, 0.4 / l); l = 0.4; a *= k; b *= k; }
  // A middling colour takes white with a small step down; a bright one takes ink.
  if (l < 0.68) while (light([l, a, b]) > 0.179) l -= 0.005;
  return [l, a, b];
}
const tone = (c: Lab): Tone => ({
  bg: "#" + rgb(c).map((v) => Math.round((v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055) * 255).toString(16).padStart(2, "0")).join(""),
  ink: light(c) > 0.183 ? INK : WHITE,
});

export function tones(first?: string | null, second?: string | null): [Tone, Tone] {
  let a = own(first), b = own(second);
  if (!a && !b) [a, b] = [HOUSE, SLATE];
  a ??= far(b!, SLATE) > 0.16 ? SLATE : PAPER;
  b ??= far(a, SLATE) > 0.16 ? SLATE : PAPER;
  if (far(a, b) < 0.16) b = far(a, SLATE) > 0.16 ? SLATE : PAPER;
  return [tone(a), tone(b)];
}
