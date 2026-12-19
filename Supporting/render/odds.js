// The Pulse mark's geometry: one circle, cut by a vertical line at its odds.
//
// Shared by make_icon.js (app icon, watch icon, tab image, launch screen)
// and matched by `OddsSide` in Pulse/DesignSystem/Components/BrandStage.swift.
// Change them together.
//
// A split of 0.62 means 62% of the diameter sits on the left (ink) side.
// The gap between the sides is GAP of the diameter.
const RESTING = 0.62;
const GAP = 0.042;

const f = (n) => +n.toFixed(3);

// The two sides as SVG path data, for a circle centred at (cx, cy), radius r.
function sides(cx, cy, r, split = RESTING, gap = GAP) {
  const cut = cx - r + 2 * r * split;
  const half = r * gap; // gap is a share of the diameter: (2r * gap) / 2
  const piece = (x, left) => {
    const dx = x - cx;
    const dy = Math.sqrt(Math.max(0, r * r - dx * dx));
    // Left piece runs anticlockwise from top to bottom through the far
    // left; it is the larger arc when the cut is right of centre.
    const large = left ? (dx > 0 ? 1 : 0) : (dx < 0 ? 1 : 0);
    const sweep = left ? 0 : 1;
    return `M${f(x)} ${f(cy - dy)} A${f(r)} ${f(r)} 0 ${large} ${sweep} ${f(x)} ${f(cy + dy)} Z`;
  };
  return { left: piece(cut - half, true), right: piece(cut + half, false) };
}

// The mark as SVG elements.
function mark(cx, cy, r, leftFill, rightFill, split = RESTING, gap = GAP) {
  const s = sides(cx, cy, r, split, gap);
  return `<path d="${s.left}" fill="${leftFill}"/><path d="${s.right}" fill="${rightFill}"/>`;
}

module.exports = { RESTING, GAP, sides, mark };
