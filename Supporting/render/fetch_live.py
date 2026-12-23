# Reads live Polymarket data for app-boards.js: python3 fetch_live.py <dir> (needs <dir>/trending.json and <dir>/nba.json from gamma-api events).
import json, sys, base64, urllib.request, urllib.parse, os, time
D = sys.argv[1]
def get(url):
    req = urllib.request.Request(url, headers={"Accept-Encoding": "identity", "User-Agent": "pulse-render"})
    with urllib.request.urlopen(req, timeout=30) as r: return r.read()
def js(url): return json.loads(get(url))
def img(url):
    if not url: return None
    try:
        b = get(url); ext = "png" if url.lower().endswith("png") else "jpeg"
        if url.lower().endswith("webp"): ext = "webp"
        return f"data:image/{ext};base64," + base64.b64encode(b).decode()
    except Exception as e:
        print("img fail", url[:60], e, file=sys.stderr); return None
def prices(m):
    try: return [float(x) for x in json.loads(m.get("outcomePrices") or "[]")]
    except: return []
def tokens(m):
    try: return json.loads(m.get("clobTokenIds") or "[]")
    except: return []
def history(token, interval="1w", fid=180):
    try:
        h = js(f"https://data-api.polymarket.com/v2/prices-history?token_id={token}&interval={interval}&bucket_seconds=3600")["data"]
        return [round(p["price"], 4) for p in h]
    except Exception as e:
        print("hist fail", e, file=sys.stderr); return []
ev = json.load(open(os.path.join(D, "trending.json")))
by = {e["title"]: e for e in ev}
def live_markets(e): return [m for m in (e.get("markets") or []) if m.get("active") and not m.get("closed") and prices(m)]
def leader(e):
    ms = live_markets(e); ms.sort(key=lambda m: -prices(m)[0]); return ms
out = {"fetchedAt": time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime())}
home = []
for t in ["Fed Decision in January?", "US-Iran effective ceasefire continues through...?", "Democratic Presidential Nominee 2028",
          "Which company has best AI model end of 2026?", "Boxing: Jake Paul vs. Cédric Doumbé", "Highest grossing movie in 2026?",
          "Putin out as President of Russia by...?", "What price will Bitcoin hit in 2026?"]:
    e = by.get(t)
    if not e: continue
    ms = leader(e); m = ms[0]
    home.append({"title": e["title"], "image": img(e.get("image") or e.get("icon")), "vol24": e.get("volume24hr") or 0, "volume": e.get("volume") or 0,
                 "lead": m.get("groupItemTitle") or "Yes", "p": prices(m)[0], "d": m.get("oneDayPriceChange") or 0,
                 "tags": [x.get("label") for x in (e.get("tags") or [])][:3], "n": len(ms)})
out["home"] = home
# binary: the ceasefire market nearest 50%
e = by["US-Iran effective ceasefire continues through...?"]
ms = live_markets(e); m = min(ms, key=lambda m: abs(prices(m)[0] - .5))
out["binary"] = {"title": m.get("question"), "event": e["title"], "image": img(e.get("image")), "p": prices(m)[0], "d": m.get("oneDayPriceChange") or 0,
                 "bid": m.get("bestBid"), "ask": m.get("bestAsk"), "volume": m.get("volumeNum") or float(m.get("volume") or 0), "end": m.get("endDate"),
                 "rules": (m.get("description") or "")[:220], "hist": history(tokens(m)[0])}
# multi: Fed decision
e = by["Fed Decision in January?"]; ms = leader(e)
out["multi"] = {"title": e["title"], "image": img(e.get("image")), "volume": e.get("volume") or 0, "end": e.get("endDate"),
                "outcomes": [{"label": m.get("groupItemTitle"), "p": prices(m)[0], "d": m.get("oneDayPriceChange") or 0,
                              "hist": history(tokens(m)[0]) if i < 3 else []} for i, m in enumerate(ms[:5])]}
# live game: first live soccer event in trending
g = next((x for x in ev if x.get("live") and "Soccer" in [t.get("label") for t in (x.get("tags") or [])]), None)
if g:
    slug = g["slug"].replace("-more-markets", "")
    found = js("https://gamma-api.polymarket.com/events?slug=" + urllib.parse.quote(slug))
    full = found[0] if found else js("https://gamma-api.polymarket.com/events?slug=" + urllib.parse.quote(g["slug"]))[0]
    mls = [m for m in full.get("markets") or [] if m.get("sportsMarketType") == "moneyline"]
    print("game slug", slug, "found", bool(found), "markets", len(full.get("markets") or []), [m.get("sportsMarketType") for m in (full.get("markets") or [])][:6], file=sys.stderr)
    out["game"] = {"title": full["title"].replace(" - More Markets", ""), "score": full.get("score"), "period": full.get("period"), "elapsed": full.get("elapsed"),
                   "image": img(full.get("image")), "volume": full.get("volume") or 0,
                   "lines": [{"label": m.get("groupItemTitle") or m.get("question"), "p": prices(m)[0]} for m in mls]}
# tonight's NBA games
nba = json.load(open(os.path.join(D, "nba.json")))
games = []
for e2 in nba:
    if " vs. " not in e2["title"] or "-" in e2["title"]: continue
    ml = [m for m in e2.get("markets") or [] if m.get("sportsMarketType") == "moneyline"]
    if not ml: continue
    m = ml[0]; o = json.loads(m.get("outcomes") or "[]"); p = prices(m)
    games.append({"title": e2["title"], "start": e2.get("startTime"), "outcomes": o, "p": p, "image": img(e2.get("image")), "volume": e2.get("volume") or 0})
out["nba"] = games[:4]
json.dump(out, open(os.path.join(D, "data.json"), "w"))
print("home", len(home), "| binary", out["binary"]["title"], out["binary"]["p"], len(out["binary"]["hist"]),
      "| multi", [(o["label"], o["p"]) for o in out["multi"]["outcomes"]], "| game", out.get("game", {}).get("title"), out.get("game", {}).get("score"), out.get("game", {}).get("elapsed"),
      [ (l["label"], l["p"]) for l in out.get("game", {}).get("lines", [])], "| nba", [(g["title"], g["p"]) for g in games[:4]])

# Every live event in the trending list, with its score and main odds.
live = []
for e2 in ev:
    if not e2.get("live"): continue
    ms = live_markets(e2)
    ml = [m for m in ms if m.get("sportsMarketType") == "moneyline"] or ms
    if not ml: continue
    m = ml[0]
    try: outs = json.loads(m.get("outcomes") or "[]")
    except Exception: outs = []
    tags = [t.get("label") for t in (e2.get("tags") or [])]
    live.append({"title": e2["title"].replace(" - More Markets", ""), "score": e2.get("score"), "period": e2.get("period"), "elapsed": e2.get("elapsed"),
                 "image": img(e2.get("image")), "sport": next((t for t in tags if t not in ("Sports", "Games")), tags[0] if tags else ""),
                 "outcomes": outs, "p": prices(m), "vol24": e2.get("volume24hr") or 0})
out["live"] = live[:5]
json.dump(out, open(os.path.join(D, "data.json"), "w"))
print("live", [(x["title"][:40], x["score"], x["sport"], x["outcomes"][:2], x["p"][:2]) for x in live[:5]])
