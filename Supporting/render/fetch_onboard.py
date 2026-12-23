# Adds time-aware onboarding data (ending today, biggest movers, category counts) to data.json: python3 fetch_onboard.py <dir>, after fetch_live.py.
import json, sys, os, base64, urllib.request, time, datetime as dt
D = sys.argv[1]
def get(url):
    req = urllib.request.Request(url, headers={"Accept-Encoding": "identity", "User-Agent": "pulse-render"})
    with urllib.request.urlopen(req, timeout=30) as r: return r.read()
def img(url):
    try: return "data:image/jpeg;base64," + base64.b64encode(get(url)).decode() if url else None
    except Exception: return None
def prices(m):
    try: return [float(x) for x in json.loads(m.get("outcomePrices") or "[]")]
    except Exception: return []
out = json.load(open(os.path.join(D, "data.json")))
ev = json.load(open(os.path.join(D, "trending.json")))
now = dt.datetime.now(dt.timezone.utc)
def parse(s):
    try: return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except Exception: return None
def lead(e):
    ms = [m for m in e.get("markets") or [] if m.get("active") and not m.get("closed") and prices(m)]
    if not ms: return None, 0
    if len(ms) == 1: return ms[0], 1
    return min(ms, key=lambda m: abs(prices(m)[0] - .5)), len(ms)
tags = lambda e: [t.get("label") for t in (e.get("tags") or [])]
ending = []
for e in ev:
    end = parse(e.get("endDate") or "")
    if not end or e.get("live") or "Games" in tags(e) or not (now < end <= now + dt.timedelta(hours=30)): continue
    m, n = lead(e)
    if not m: continue
    ending.append({"title": e["title"], "lead": m.get("groupItemTitle") or "Yes", "p": prices(m)[0], "n": n, "end": e["endDate"],
                   "vol24": e.get("volume24hr") or 0, "image": img(e.get("image") or e.get("icon"))})
    if len(ending) == 3: break
movers = []
for e in ev:
    if (e.get("volume24hr") or 0) < 50000 or "Games" in tags(e): continue
    for m in e.get("markets") or []:
        d = m.get("oneDayPriceChange") or 0; p = prices(m)
        if m.get("active") and not m.get("closed") and p and .04 < p[0] < .96 and abs(d) >= .04:
            movers.append({"title": e["title"], "lead": m.get("groupItemTitle") or "Yes", "p": p[0], "d": d, "image": e.get("image") or e.get("icon")})
movers.sort(key=lambda x: -abs(x["d"]))
seen, top = set(), []
for x in movers:
    if x["title"] in seen: continue
    seen.add(x["title"]); x["image"] = img(x["image"]); top.append(x)
    if len(top) == 3: break
cats = {}
for k, labels in {"Politics": ["Politics", "Elections"], "Sports": ["Sports"], "Crypto": ["Crypto"], "Geopolitics": ["Geopolitics"],
                  "Tech": ["Tech", "AI"], "Economy": ["Economy", "Finance", "Fed"], "Culture": ["Culture", "Pop Culture", "Movies"]}.items():
    cats[k] = sum(1 for e in ev if set(labels) & set(tags(e)))
out.update({"ending": ending, "movers": top, "cats": cats})
prev = os.path.join(D, "data-prev.json")
if "search" not in out and os.path.exists(prev): out["search"] = json.load(open(prev)).get("search", [])
json.dump(out, open(os.path.join(D, "data.json"), "w"))
print(out["fetchedAt"], "| ending", [(x["title"][:40], x["lead"][:20], x["p"], x["end"]) for x in ending])
print("movers", [(x["title"][:40], x["lead"][:20], x["p"], x["d"]) for x in top]); print("cats", cats)
print("live", [(x["title"][:30], x["score"]) for x in out.get("live", [])]); print("nba", [(g["title"], g["start"], g["p"]) for g in out["nba"]])
print("game", out["game"]["score"], out["game"]["elapsed"], [round(l["p"], 3) for l in out["game"]["lines"]])
