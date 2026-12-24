import gzip,json,sys,base64,io,time,urllib.request,urllib.parse
from concurrent.futures import ThreadPoolExecutor
out=sys.argv[1]; H={'User-Agent':'Mozilla/5.0','Accept':'*/*','Accept-Encoding':'gzip'}
def raw(u):
    for k in range(3):
        try:
            b=urllib.request.urlopen(urllib.request.Request(u,headers=H),timeout=20).read(); return gzip.decompress(b) if b[:2]==b'\x1f\x8b' else b
        except Exception as e: err=e; time.sleep(1)
    print('fail',u[:110],err,file=sys.stderr); return None
def get(u):
    r=raw(u); return json.loads(r) if r else None
def J(x): return json.loads(x) if isinstance(x,str) else (x or [])
ev=get('https://gamma-api.polymarket.com/events?active=true&closed=false&order=volume24hr&ascending=false&limit=60') or []
live=get('https://gamma-api.polymarket.com/events?active=true&closed=false&live=true&order=volume24hr&ascending=false&limit=12') or []
def lead(e):
    ms=[m for m in e.get('markets',[]) if m.get('active') and not m.get('closed') and J(m.get('outcomePrices'))]
    if not ms: return None
    ms.sort(key=lambda m:-float(J(m['outcomePrices'])[0])); m=ms[0]
    return dict(id=e['id'],title=e['title'],image=m.get('image') or e.get('image'),label=m.get('groupItemTitle') or '',p=float(J(m['outcomePrices'])[0]),bid=m.get('bestBid'),ask=m.get('bestAsk'),move=float(m.get('oneDayPriceChange') or 0),vol=float(e.get('volume24hr') or 0),total=float(e.get('volume') or 0),end=e.get('endDate'),token=J(m.get('clobTokenIds')),n=len(ms),tags=[t['label'] for t in e.get('tags') or []],rules=(m.get('description') or '')[:600],q=m.get('question'),
      outs=[dict(l=x.get('groupItemTitle') or x['question'],p=float(J(x['outcomePrices'])[0]),t=J(x.get('clobTokenIds'))[:1]) for x in ms[:6]])
rows=[r for r in map(lead,ev) if r]
games=[]
for e in live:
    m=next((m for m in e.get('markets',[]) if len(J(m.get('outcomes')))==2 and J(m.get('outcomes'))[0] not in('Yes','Over') and not m.get('closed')),None)
    if m: games.append(dict(title=e['title'],score=e.get('score'),period=e.get('period'),elapsed=e.get('elapsed'),teams=J(m['outcomes']),p=[float(x) for x in J(m['outcomePrices'])],tags=[t['label'] for t in e.get('tags') or []],vol=float(e.get('volume24hr') or 0)))
btc=get('https://gamma-api.polymarket.com/public-search?q='+urllib.parse.quote('What price will Bitcoin hit in December')+'&limit_per_type=4&events_status=active') or {}
hero=None
for e in btc.get('events',[]):
    for m in e.get('markets',[]):
        pr=J(m.get('outcomePrices'))
        if pr and not m.get('closed') and .3<float(pr[0])<.75: hero=(e,m) if not hero or float(m.get('volume') or 0)>float(hero[1].get('volume') or 0) else hero
res=dict(at=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),rows=rows[:40],games=games)
def hist(t,iv='1w'): return (get(f'https://data-api.polymarket.com/v2/prices-history?token_id={t}&interval={iv}&bucket_seconds=3600') or {}).get('data')
if hero:
    e,m=hero; t=J(m['clobTokenIds']); 
    res['hero']=dict(q=m['question'],event=e['title'],image=m.get('image') or e.get('image'),label=m.get('groupItemTitle'),vol=m.get('volume'),end=m.get('endDate'),rules=m.get('description'),book=get('https://clob.polymarket.com/book?token_id='+t[0]),day=(get(f'https://data-api.polymarket.com/v2/prices-history?token_id={t[0]}&interval=1d&bucket_seconds=600') or {}).get('data'),hist=hist(t[0]))
def img(u):
    if not u: return None
    b=raw(u)
    if not b: return None
    from PIL import Image
    im=Image.open(io.BytesIO(b)).convert('RGB'); s=min(im.size); im=im.crop(((im.width-s)//2,(im.height-s)//2,(im.width+s)//2,(im.height+s)//2)).resize((160,160)); o=io.BytesIO(); im.save(o,'JPEG',quality=88); return 'data:image/jpeg;base64,'+base64.b64encode(o.getvalue()).decode()
with ThreadPoolExecutor(8) as x:
    for r,h in zip(res['rows'],x.map(lambda r:hist(r['token'][0]) if r['token'] else None,res['rows'])): r['hist']=h
    for r,i in zip(res['rows'],x.map(lambda r:img(r['image']),res['rows'])): r['image']=i
if hero: res['hero']['image']=img(res['hero']['image'])
json.dump(res,open(out,'w'))
for r in rows[:40]: print(round(r['p'],3),round(r['move'],3),int(r['vol']),r['n'],'|',r['title'][:60],'|',r['label'][:26],'|',r['tags'][:3],'|',bool(r['image']))
print('GAMES',[(g['title'],g['score'],g['period'],g['elapsed'],g['p']) for g in games])
if hero:
    h=res['hero']; b=h['book']; print('HERO',h['q'],h['label'],h['vol'],h['end']); print('bids',b['bids'][-6:],'asks',b['asks'][-6:]); print('hist',str(h['hist'])[:200])
