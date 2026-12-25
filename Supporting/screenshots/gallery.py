#!/usr/bin/env python3
"""Builds docs/SCREENS.md, the README's picture and the website's app pictures from real screenshots.

  python3 Supporting/screenshots/gallery.py <folder of shots>   after an ONLY=gallery run
  python3 Supporting/screenshots/gallery.py --check             nothing missing, nothing left over

gallery.json is the only thing to edit: add a screen there, run the capture,
then run this. Needs Pillow (pip install pillow).
"""
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SHOTS = ROOT / "docs" / "screens"
PAGE = ROOT / "docs" / "SCREENS.md"
WIDTH = 480          # a screen in the gallery
LOOKS = ("dark", "light")

plan = json.loads((HERE / "gallery.json").read_text())
screens = [s for section in plan["sections"] for s in section["screens"]]


def corners(image, radius):
    from PIL import Image, ImageDraw

    mask = Image.new("L", (image.width * 4, image.height * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), radius * 4, fill=255)
    image.putalpha(mask.resize(image.size, Image.LANCZOS))
    return image


def rounded(image, radius, outline):
    """The screen with the phone's own corners, and a hairline so a light one shows on a light page."""
    from PIL import Image, ImageDraw

    scale = 4
    big = (image.width * scale, image.height * scale)
    edge = Image.new("L", big, 0)
    ImageDraw.Draw(edge).rounded_rectangle((0, 0, big[0] - 1, big[1] - 1), radius * scale, outline=255, width=scale * 3 // 2)
    out = image.convert("RGB")
    out.paste(Image.new("RGB", out.size, outline), mask=edge.resize(out.size, Image.LANCZOS))
    return corners(out, radius)


def load(folder, look, screen):
    from PIL import Image, ImageFilter

    path = folder / f"{look}-{screen['id']}.png"
    if not path.exists():
        sys.exit(f"No picture of {screen['id']} ({look}) in {folder}")
    image = Image.open(path).convert("RGB")
    for left, top, right, bottom in screen.get("blur", []):
        box = tuple(round(v * s) for v, s in zip((left, top, right, bottom), image.size * 2))
        image.paste(image.crop(box).filter(ImageFilter.GaussianBlur(image.width / 45)), box)
    return image


def tile(folder, look, screen):
    from PIL import Image

    shot = load(folder, look, screen)
    shot = shot.resize((WIDTH, round(WIDTH * shot.height / shot.width)), Image.LANCZOS)
    shot = rounded(shot, round(WIDTH * 0.137), "#2A2A30" if look == "dark" else "#D9D9DE")
    shot.save(SHOTS / f"{screen['id']}-{look}.webp", quality=84, method=4)


def hero(folder, look):
    """Five screens in a row, the middle one tallest, on the brand's lilac."""
    from PIL import Image

    width, height, gap = 2400, 1180, 44
    ground = Image.new("RGB", (width, height), "#A797FF")
    by_id = {s["id"]: s for s in screens}
    tall = [390, 420, 450, 420, 390]
    x = (width - sum(tall) - gap * (len(tall) - 1)) // 2
    for shown, w in zip(plan["hero"], tall):
        shot = load(folder, look, by_id[shown])
        shot = shot.resize((w, round(w * shot.height / shot.width)), Image.LANCZOS)
        shot = rounded(shot, round(w * 0.137), "#0B0B0D")
        ground.paste(shot, (x, (height - shot.height) // 2), shot)
        x += w + gap
    corners(ground, 44).save(SHOTS / f"hero-{look}.webp", quality=88, method=4)


def website(folder, name, shown):
    from PIL import Image

    shot = load(folder, "dark", next(s for s in screens if s["id"] == shown))
    shot.resize((804, round(804 * shot.height / shot.width)), Image.LANCZOS).save(
        ROOT / "website" / "public" / "app" / f"{name}.webp", quality=84, method=4)


def picture(name, alt, width, prefix=""):
    return (f'<picture><source media="(prefers-color-scheme: light)" srcset="{prefix}screens/{name}-light.webp">'
            f'<img src="{prefix}screens/{name}-dark.webp" width="{width}" alt="{alt}"></picture>')


def named(name):
    return [f"{name}-{look}.webp" for look in LOOKS]


def page():
    out = ["# Screens", "",
           "Every picture is the real app in a simulator, on a demo account with live markets. "
           "GitHub shows them dark or light to match your own setting.", ""]
    for section in plan["sections"]:
        out += [f"## {section['title']}", "", section["line"], "", "<table>"]
        # Full rows: threes when the section divides by three, otherwise fours.
        across = 3 if len(section["screens"]) % 3 == 0 else 4
        rows = [section["screens"][i:i + across] for i in range(0, len(section["screens"]), across)]
        for row in rows:
            cells = "".join(f'<td align="center" width="{100 // across}%">{picture(s["id"], section["title"] + ": " + s["name"], 260 if across == 3 else 200)}<br><sub>{s["name"]}</sub></td>\n' for s in row)
            out += [f"<tr>\n{cells}</tr>"]
        out += ["</table>", ""]
    out += ["---", "",
            "This page is built by [`gallery.py`](../Supporting/screenshots/gallery.py). To update it, see "
            "[keeping the pictures current](RELEASING.md#keeping-the-pictures-current).", ""]
    return "\n".join(out)


def check():
    wanted = {f for s in screens for f in named(s["id"])} | set(named("hero"))
    have = {p.name for p in SHOTS.glob("*.webp")}
    problems = [f"missing: docs/screens/{f}" for f in sorted(wanted - have)]
    problems += [f"not in gallery.json: docs/screens/{f}" for f in sorted(have - wanted)]
    if not PAGE.exists() or PAGE.read_text() != page():
        problems.append("docs/SCREENS.md is out of date: run gallery.py")
    print("\n".join(problems) or f"{len(screens)} screens, dark and light, all in place")
    return 1 if problems else 0


def build(folder):
    SHOTS.mkdir(exist_ok=True)
    for old in SHOTS.glob("*.webp"):
        old.unlink()
    with ProcessPoolExecutor() as pool:
        jobs = [pool.submit(tile, folder, look, screen) for look in LOOKS for screen in screens]
        jobs += [pool.submit(hero, folder, look) for look in LOOKS]
        jobs += [pool.submit(website, folder, *pair) for pair in plan["website"].items()]
        for job in jobs:
            job.result()
    PAGE.write_text(page())
    size = sum(p.stat().st_size for p in SHOTS.glob("*.webp"))
    print(f"{len(list(SHOTS.glob('*.webp')))} pictures, {size / 1e6:.1f} MB")
    return check()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(check() if sys.argv[1] == "--check" else build(Path(sys.argv[1])))
