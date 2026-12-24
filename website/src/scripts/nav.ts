// The header: clear at the top, solid while you read, out of the way on the
// way down and back the moment you turn. It takes the colour of what's under it.
const nav = document.querySelector<HTMLElement>("#nav")!;
const menu = document.querySelector<HTMLElement>("#menu")!;
const grounds = [...document.querySelectorAll<HTMLElement>("[data-ground]")];
let last = scrollY, turn = scrollY;

export function ground() {
  const under = grounds.find((el) => {
    const r = el.getBoundingClientRect();
    return r.top < 38 && r.bottom >= 38;
  });
  if (under) nav.dataset.on = under.dataset.ground;
}
function move() {
  const y = Math.max(0, scrollY);
  if (y > last !== last > turn) turn = last;
  nav.classList.toggle("solid", y > 60);
  if (y < 200 || turn - y > 24) nav.classList.remove("away");
  else if (y - turn > 24) nav.classList.add("away");
  last = y;
  ground();
}
addEventListener("scroll", move, { passive: true });
nav.addEventListener("focusin", () => nav.classList.remove("away"));
menu.addEventListener("click", (e) => { if ((e.target as Element).closest("a")) menu.hidePopover(); });
move();
