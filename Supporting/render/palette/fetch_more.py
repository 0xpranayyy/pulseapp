import json, sys, urllib.request, urllib.parse, base64
D = sys.argv[1]
def get(u):
    r = urllib.request.Request(u, headers={"User-Agent": "pulse-mock"})
    return json.load(urllib.request.urlopen(r, timeout=30))
def img(u):
    r = urllib.request.Request(u, headers={"User-Agent": "pulse-mock"})
    b = urllib.request.urlopen(r, timeout=30).read()
    kind = "png" if b[:4] == b"\x89PNG" else "jpeg"
    return f"data:image/{kind};base64," + base64.b64encode(b).decode()
out = {}
for key, slug_q, pick in [("btc", "what price will bitcoin hit in 2026", "↓ 40,000"), ("ai", "which company has best ai model end of 2026", "OpenAI"), ("box", "jake paul vs cedric doumbe", None)]:
    s = get("https://gamma-api.polymarket.com/public-search?" + urllib.parse.urlencode({"q": slug_q, "limit_per_type": 3, "events_status": "active"}))
    ev = s["events"][0]
    e = get("https://gamma-api.polymarket.com/events?slug=" + ev["slug"])[0]
    ms = [m for m in e["markets"] if not m.get("closed")]
    if pick:
        m = next((m for m in ms if (m.get("groupItemTitle") or "") == pick), ms[0])
    else:
        m = next((m for m in ms if m.get("sportsMarketType") == "moneyline"), ms[0])
    tok = json.loads(m["clobTokenIds"])[0]
    h = get(f"https://data-api.polymarket.com/v2/prices-history?token_id={tok}&interval=1w&bucket_seconds=3600")["data"]
    book = get(f"https://clob.polymarket.com/book?token_id={tok}")
    bid = max([float(x["price"]) for x in book.get("bids", [])] or [0]); ask = min([float(x["price"]) for x in book.get("asks", [])] or [1])
    out[key] = {"event": e["title"], "q": m["question"], "label": m.get("groupItemTitle"), "outcomes": json.loads(m["outcomes"]), "p": float(json.loads(m["outcomePrices"])[0]),
                "bid": bid, "ask": ask, "volume": float(e.get("volume") or 0), "end": m.get("endDate") or e.get("endDate"), "hist": [round(x["price"], 4) for x in h],
                "image": img(e.get("image") or m.get("image")), "tags": [t["label"] for t in e.get("tags", [])][:3]}
    print(key, out[key]["q"], out[key]["p"], bid, ask, len(out[key]["hist"]), out[key]["tags"])
json.dump(out, open(D + "/more.json", "w"))
