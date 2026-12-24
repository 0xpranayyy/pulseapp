"""Live Polymarket data for the Home layout previews. usage: home_fetch.py out.json"""
import base64, datetime as dt, gzip, io, json, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

G = "https://gamma-api.polymarket.com/events?active=true&closed=false&"
NOW = dt.datetime.now(dt.timezone.utc)

def get(u, raw=False):
    u = u.replace(" ", "%20")
    r = urllib.request.Request(u, headers={"User-Agent": "curl/8.5.0", "Accept": "*/*", "Accept-Encoding": "gzip"})
    b = urllib.request.urlopen(r, timeout=20).read()
    if b[:2] == b"\x1f\x8b": b = gzip.decompress(b)
    return b if raw else json.loads(b)

def pic(u, s=240):
    if not u: return None
    try:
        im = Image.open(io.BytesIO(get(u, True))).convert("RGBA"); im.thumbnail((s, s))
        o = io.BytesIO(); im.save(o, "PNG"); return "data:image/png;base64," + base64.b64encode(o.getvalue()).decode()
    except Exception as e:
        print("no picture", u[:80], e); return None

def black(src):
    """A logo that vanishes on dark: the app's own rule, roughly (LogoContrast)."""
    if not src: return False
    im = Image.open(io.BytesIO(base64.b64decode(src.split(",")[1]))).convert("RGBA").resize((64, 64))
    px = [q for q in im.getdata() if q[3] > 128]
    if not px or len(px) > 3900: return False
    return sum((.3 * r + .59 * g + .11 * b) / 255 < .28 for r, g, b, a in px) / len(px) > .72

def when(s):
    if not s: return None
    try: d = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except ValueError: return None
    return d if d.tzinfo else d.replace(tzinfo=dt.timezone.utc)

J = lambda v: json.loads(v) if isinstance(v, str) else (v or [])
def yes(m):
    b, a = m.get("bestBid"), m.get("bestAsk")
    p = J(m.get("outcomePrices")); p = float(p[0]) if p else 0
    return (b + a) / 2 if b and a and a - b < .1 else p
tags = lambda e: [t["label"] for t in e.get("tags") or []]

def game(e):
    T = e.get("teams") or []
    if len(T) < 2: return None
    ms = e.get("markets") or []; odds = draw = None
    for m in ms:
        o = J(m.get("outcomes"))
        if m.get("sportsMarketType") == "moneyline" and len(o) == 2 and o[0] not in ("Yes", "No"):
            y = yes(m); odds = [y, 1 - y]; names = o; break
    if odds is None:
        w = [m for m in ms if m.get("sportsMarketType") == "moneyline"]
        d = [m for m in w if (m.get("groupItemTitle") or "").startswith("Draw")]
        w = [m for m in w if m not in d]
        if len(w) != 2: return None
        odds = [yes(m) for m in w]; names = [m["groupItemTitle"] for m in w]; draw = yes(d[0]) if d else None
    by = {t["name"]: t for t in T}
    sides = [by.get(n, T[i]) for i, n in enumerate(names)]
    return dict(id=e["id"], title=e["title"], live=bool(e.get("live")) and not e.get("ended"), score=e.get("score"), period=e.get("period"),
        elapsed=e.get("elapsed"), start=e.get("startTime"), v24=e.get("volume24hr") or 0, vol=e.get("volume") or 0, tags=tags(e), draw=draw, image=e.get("image"),
        sides=[dict(name=n, p=p, color=t.get("color"), logo=t.get("logo"), abbr=t.get("abbreviation")) for n, p, t in zip(names, odds, sides)])

def market(e):
    ms = [m for m in e.get("markets") or [] if m.get("active") and not m.get("closed")]
    if not ms: return None
    r = sorted(({"label": m.get("groupItemTitle") or J(m.get("outcomes"))[0], "p": yes(m), "d": m.get("oneDayPriceChange") or 0, "v": m.get("volume24hr") or 0} for m in ms), key=lambda x: -x["p"])
    return dict(id=e["id"], title=e["title"], v24=e.get("volume24hr") or 0, vol=e.get("volume") or 0, tags=tags(e), image=e.get("image") or e.get("icon") or ms[0].get("image"), rows=r, n=len(ms), icon=e.get("icon") or ms[0].get("image") or ms[0].get("icon"),
                start=e.get("startDate"), created=e.get("createdAt"), end=e.get("endDate"))

with ThreadPoolExecutor(8) as X:
    urls = [G + "order=volume24hr&ascending=false&limit=100&offset=%d" % o for o in (0, 100, 200)]
    urls += [G + "live=true&order=volume24hr&ascending=false&limit=60"]
    urls += [G + "order=startDate&ascending=false&limit=100&tag_slug=%s" % s for s in ("politics", "pop-culture", "tech", "world", "economy", "business")]
    urls += [G + "order=endDate&ascending=true&limit=100&tag_slug=up-or-down&end_date_min=" + NOW.strftime("%Y-%m-%dT%H:%M:%SZ")]
    urls += [G + "order=volume24hr&ascending=false&limit=60&tag_slug=" + s for s in ("crypto", "nba", "nfl", "soccer")]
    def safe(u):
        try: return get(u)
        except Exception as e: print("skipped", u[44:], e); return []
    res = list(X.map(safe, urls))
seen, ev = set(), []
for e in sum(res[:3], []) + res[3] + sum(res[4:10], []) + sum(res[11:], []):
    if e["id"] not in seen: seen.add(e["id"]); ev.append(e)
side = lambda e: " - More Markets" in e["title"] or " - Exact Score" in e["title"] or "Halftime Result" in e["title"] or " - " in e["title"] and "Player Props" in e["title"]
games = [g for g in (game(e) for e in ev if "Games" in tags(e) and not side(e)) if g]
live = sorted((g for g in games if g["live"]), key=lambda g: -g["v24"])
soon = sorted((g for g in games if not g["live"] and g["start"] and NOW < when(g["start"]) < NOW + dt.timedelta(hours=36)), key=lambda g: -g["v24"])
plain = [e for e in ev if "Games" not in tags(e)]
alive = lambda e: (when(e.get("endDate")) or NOW + dt.timedelta(1)) > NOW
pop = [m for m in (market(e) for e in sorted(plain, key=lambda e: -(e.get("volume24hr") or 0)) if alive(e)) if m]
new = [m for m in (market(e) for e in plain if "Hide From New" not in tags(e) and "Recurring" not in tags(e) and alive(e) and (when(e.get("startDate")) or NOW - dt.timedelta(99)) > NOW - dt.timedelta(hours=72)) if m]
new.sort(key=lambda m: -m["vol"])
ud = [m for m in (market(e) for e in res[10]) if m and m["title"].startswith(("Bitcoin", "Ethereum", "Solana"))]
cry = [m for m in pop if "Crypto" in m["tags"] or "Bitcoin" in m["tags"] or "Ethereum" in m["tags"]]
D = dict(at=NOW.isoformat(), live=live[:14], soon=soon[:16], popular=pop[:24], new=new[:14], crypto=cry[:16], updown=ud[:12])
want = {s["logo"] for g in D["live"] + D["soon"] for s in g["sides"]} | {m["image"] for k in ("popular", "new", "crypto") for m in D[k]} | {g["image"] for g in D["live"][:4] + D["soon"][:4]}
want = [w for w in want if w]
with ThreadPoolExecutor(16) as X: P = dict(zip(want, X.map(pic, want)))
for g in D["live"] + D["soon"]:
    for s in g["sides"]: s["logo"] = P.get(s["logo"]); s["black"] = black(s["logo"])
    g["image"] = P.get(g["image"])
for k in ("popular", "new", "crypto"):
    for m in D[k]: m["image"] = P.get(m["image"])
json.dump(D, open(sys.argv[1], "w"))
for k in ("live", "soon"):
    print("==", k)
    for g in D[k]: print(round(g["v24"]), g["title"][:58], "|", g["score"], g["period"], (g["start"] or "")[11:16], [(s["name"][:14], round(s["p"], 2), s["color"], bool(s["logo"])) for s in g["sides"]], g["draw"] and round(g["draw"], 2))
for k in ("popular", "new", "crypto", "updown"):
    print("==", k)
    for m in D[k]: print(round(m["v24"]), round(m["vol"]), m["title"][:60], (m["start"] or "")[5:16], m["n"], [(r["label"][:16], round(r["p"], 2), round(r["d"], 2)) for r in m["rows"][:3]], bool(m["image"]) if "image" in m else "")
