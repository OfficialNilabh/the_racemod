import urllib.request,urllib.parse,json,os,sys,re,time
UA={'User-Agent':'reference-fetch/1.0 (generic client)'}; H=os.path.dirname(os.path.abspath(__file__))+'/refs/'
def api(q): return _j(urllib.request.urlopen(urllib.request.Request('https://commons.wikimedia.org/w/api.php?'+urllib.parse.urlencode(dict(action='query',format='json',generator='search',gsrsearch=q,gsrnamespace=6,gsrlimit=14,prop='imageinfo',iiprop='url|extmetadata|size',iiurlwidth=640)),headers=UA),timeout=30))
def _j(f):
    d=json.load(f); print(str(d)[:300]) if 'query' not in d else None; return d
seen=set(); L=[]
for q in sys.argv[1:]:
    for p in (api(q).get('query') or {}).get('pages',{}).values():
        i=p['imageinfo'][0]; t=p['title']
        if t in seen or not i.get('thumburl') or not re.search(r'\.(jpe?g|png)$',t,re.I): continue
        seen.add(t); n='%02d_'%len(seen)+re.sub(r'[^A-Za-z0-9]+','_',t[5:])[:50]+'.jpg'
        try: open(H+n,'wb').write(urllib.request.urlopen(urllib.request.Request(i['thumburl'].split('?')[0].replace('thumb.wikimedia.org/','upload.wikimedia.org/'),headers=UA),timeout=30).read()); L.append((n,t,i['extmetadata'].get('LicenseShortName',{}).get('value')))
        except Exception as e: print(n,e)
        time.sleep(.4)
json.dump(L,open(H+'list.json','w'),indent=1); print(len(L))
from PIL import Image,ImageDraw
W=6; S=Image.new('RGB',(W*300,((len(L)+W-1)//W)*240)); d=ImageDraw.Draw(S)
for k,(n,t,l) in enumerate(L):
    try: im=Image.open(H+n).convert('RGB'); im.thumbnail((296,236)); S.paste(im,(k%W*300,k//W*240)); d.text((k%W*300+4,k//W*240+4),str(k+1),fill='yellow')
    except Exception as e: print(n,e)
S.save(H+'sheet.jpg')
