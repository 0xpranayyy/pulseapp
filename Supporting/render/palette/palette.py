# Picture -> palette: the market's own colours, where they sit in the picture,
# toned for dark and light pages. Same maths the app will use.
import json, sys, base64, io
import numpy as np
from PIL import Image
D = sys.argv[1]
live = json.load(open(D + "/data.json")); more = json.load(open(D + "/more.json"))
srcs = {"cease": live["binary"]["image"], "fed": live["multi"]["image"], "btc": more["btc"]["image"], "ai": more["ai"]["image"], "box": more["box"]["image"]}
def lin(c): c = c / 255.0; return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def unlin(c): c = np.clip(c, 0, 1); return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055) * 255
M1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929], [0.2119034982, 0.6806995451, 0.1073969566], [0.0883024619, 0.2817188376, 0.6299787005]])
M2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468], [1.9779984951, -2.4285922050, 0.4505937099], [0.0259040371, 0.7827717662, -0.8086757660]])
def to_oklab(rgb):
    lms = lin(rgb) @ M1.T; return np.cbrt(lms) @ M2.T
def to_rgb(lab):
    lms = lab @ np.linalg.inv(M2).T; return unlin((lms ** 3) @ np.linalg.inv(M1).T)
def hexs(lab): r = to_rgb(np.array(lab)).round().astype(int); return "#%02X%02X%02X" % tuple(r)
def oklch(L, C, h): return [L, C * np.cos(h), C * np.sin(h)]
def kmeans(X, k, it=25, seed=3):
    rng = np.random.default_rng(seed); c = X[rng.choice(len(X), k, replace=False)]
    for _ in range(it):
        a = ((X[:, None] - c[None]) ** 2).sum(-1).argmin(1)
        c = np.array([X[a == j].mean(0) if (a == j).any() else c[j] for j in range(k)])
    return c, a
out = {}
for key, uri in srcs.items():
    im = Image.open(io.BytesIO(base64.b64decode(uri.split(",", 1)[1]))).convert("RGBA").resize((40, 40), Image.LANCZOS)
    arr = np.asarray(im).astype(float); alpha = arr[..., 3].reshape(-1) > 128
    ys, xs = np.mgrid[0:40, 0:40]; xs = xs.reshape(-1)[alpha] / 39; ys = ys.reshape(-1)[alpha] / 39
    lab = to_oklab(arr[..., :3].reshape(-1, 3)[alpha])
    cents, a = kmeans(lab, 9)
    cl = []
    for j, c in enumerate(cents):
        w = (a == j).mean(); C = float(np.hypot(c[1], c[2]))
        cl.append({"lab": c, "w": float(w), "C": C, "h": float(np.arctan2(c[2], c[1])), "L": float(c[0]), "x": float(xs[a == j].mean()) if w else .5, "y": float(ys[a == j].mean()) if w else .5})
    # Colour that people see: weight, but chroma counts; near-white and near-black count less.
    for c in cl: c["score"] = c["w"] * (0.25 + c["C"] * 6) * (0.4 if c["L"] > .93 or c["L"] < .12 else 1)
    cl.sort(key=lambda c: -c["score"])
    pick = []
    for c in cl:
        if c["w"] < .03: continue
        def far(p):
            d = np.linalg.norm(c["lab"] - p["lab"]); dh = abs((c["h"] - p["h"] + np.pi) % (2 * np.pi) - np.pi)
            return d > .08 and (dh > .45 or min(c["C"], p["C"]) < .03 or d > .16)
        if all(far(p) for p in pick): pick.append(c)
        if len(pick) == 3: break
    neutral = max(p["C"] for p in pick) < .035
    def tone(c, mode):
        C, h = c["C"], c["h"]
        if neutral: C, h = .045, np.arctan2(-0.13, 0.03)  # no colour in the picture: a quiet lilac
        elif C < .03:  # a grey in a colourful picture stays grey
            return hexs(oklch(.3, .008, h)) if mode == "dark" else hexs(oklch(.955, .006, h))
        if mode == "dark": return hexs(oklch(np.clip(.42 + c["L"] * .14, .4, .54), min(max(C * 1.1, .05), .16), h))
        return hexs(oklch(np.clip(.9 + c["L"] * .04, .9, .94), min(max(C * .55, .03), .075), h))
    out[key] = {"neutral": bool(neutral), "swatches": [{"hex": hexs(p["lab"]), "w": round(p["w"], 3), "x": round(p["x"], 2), "y": round(p["y"], 2),
                 "dark": tone(p, "dark"), "light": tone(p, "light")} for p in pick]}
    print(key, "neutral" if neutral else "", [(s["hex"], s["w"], s["dark"], s["light"], s["x"], s["y"]) for s in out[key]["swatches"]])
json.dump(out, open(D + "/palette.json", "w"), indent=1)
