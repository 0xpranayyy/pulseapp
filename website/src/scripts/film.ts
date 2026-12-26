// The film: one press plays it with sound, and it stops when you scroll on.
const frame = document.querySelector<HTMLElement>(".frame")!;
const film = frame.querySelector("video")!, play = frame.querySelector("button")!;
let started = false;

/** Back to the still, with the button over it. */
function rest() {
  started = false;
  film.controls = false;
  film.load();
  play.hidden = false;
}
function begin() {
  if (started) return;
  started = true;
  play.hidden = true;
  film.controls = true;
  film.focus({ preventScroll: true });
  // Refused or unreachable: the browser's own controls stay, to try again.
  film.play().catch(() => {});
}
play.onclick = begin;
film.addEventListener("click", (e) => {
  if (started) return;
  e.preventDefault();
  begin();
});
film.addEventListener("ended", () => {
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  const held = film.matches(":focus");
  rest();
  if (held) play.focus({ preventScroll: true });
});
new IntersectionObserver(([seen]) => {
  const elsewhere = document.fullscreenElement === film || document.pictureInPictureElement === film;
  if (!seen.isIntersecting && !elsewhere) film.pause();
}, { threshold: 0.2 }).observe(frame);
film.controls = false;
play.hidden = false;
