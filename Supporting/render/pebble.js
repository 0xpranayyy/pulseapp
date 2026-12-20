// The Pulse mark — a pebble with a small smile — as SVG geometry on a
// 24-unit grid. Mirrors `PebbleShape` / `PebbleSmile` in
// Pulse/DesignSystem/Components/BrandStage.swift; change both together.
//
// The smile is a cut-out, not white paint, so the mark keeps working when
// it is tinted (tab bar template images, tinted home-screen icons). SVG in
// an asset catalog can't use masks, so the stroke is expanded here into a
// closed outline and punched out with the even-odd rule.

const BODY = 'M12 3.6 C17 3.6 20.9 8.3 20.9 13.2 C20.9 17.9 17.1 20.6 12 20.6 C6.9 20.6 3.1 17.9 3.1 13.2 C3.1 8.3 7 3.6 12 3.6 Z';

// Centre line of the smile: a quadratic from (9.4, 15.1) through a control
// 2.2 below, to (14.6, 15.1), stroked 1.7 wide with round caps.
function smileOutline(width = 1.7, steps = 24) {
  const P0 = [9.4, 15.1], C = [12, 17.3], P1 = [14.6, 15.1], r = width / 2;
  const at = t => [
    (1 - t) ** 2 * P0[0] + 2 * (1 - t) * t * C[0] + t ** 2 * P1[0],
    (1 - t) ** 2 * P0[1] + 2 * (1 - t) * t * C[1] + t ** 2 * P1[1]];
  const tangent = t => {
    const dx = 2 * (1 - t) * (C[0] - P0[0]) + 2 * t * (P1[0] - C[0]);
    const dy = 2 * (1 - t) * (C[1] - P0[1]) + 2 * t * (P1[1] - C[1]);
    const l = Math.hypot(dx, dy); return [dx / l, dy / l];
  };
  const upper = [], lower = [];
  for (let i = 0; i <= steps; i++) {
    const t = i / steps, [x, y] = at(t), [tx, ty] = tangent(t);
    upper.push([x + ty * r, y - tx * r]);   // the side towards the top
    lower.push([x - ty * r, y + tx * r]);
  }
  const f = n => n.toFixed(3);
  const pt = p => `${f(p[0])} ${f(p[1])}`;
  // Counter-clockwise relative to the body, so it is a hole under either
  // fill rule.
  let d = `M${pt(upper[0])}`;
  d += upper.slice(1).map(p => ` L${pt(p)}`).join('');
  d += ` A${f(r)} ${f(r)} 0 0 1 ${pt(lower[steps])}`;
  d += lower.slice(0, steps).reverse().map(p => ` L${pt(p)}`).join('');
  d += ` A${f(r)} ${f(r)} 0 0 1 ${pt(upper[0])} Z`;
  return d;
}

const MARK = `${BODY} ${smileOutline()}`;

module.exports = { BODY, SMILE: smileOutline(), MARK };
