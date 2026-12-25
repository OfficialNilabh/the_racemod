import json,glob,numpy as np,cv2
f=np.load('field.npz'); g=np.load('ground.npz')['g']; occ=f['occ'].copy(); lo=f['lo']; H=float(f['h'])
from objects import all_
import re
# sports nets out
NET=re.compile(r'^(Youth goal|Corner flag|Volleyball net|Referee stand|Beach volleyball net|Padel net|Badminton net|Umpire chair)')
for i,m,T in all_():
    if NET.match(i['name']) or 'webbing' in i['name']:
        a=((T.min((0,1))-lo)/H-1).astype(int); b=((T.max((0,1))-lo)/H+2).astype(int); y0=int((T.min((0,1))[1]+.12-lo[1])/H)+1
        occ[a[0]:b[0],max(a[1],y0):b[1],a[2]:b[2]]=0
np.savez_compressed('field_nonets.npz',occ=occ,lo=lo,h=H)
I,J=np.indices(g.shape); yi=np.round((np.nan_to_num(g)-lo[1])/H).astype(int)
low=np.zeros(g.shape,bool)
for d in range(2,14): low|=occ[I,np.clip(yi+d,0,occ.shape[1]-1),J]>0
AREAS={'field':(11.3,(-1,-10)),'basketball':(21.7,(60,0)),'volley':(4.3,(-75,0)),'plaza':(21.7,(46,-25)),'tt':(13.4,(-5,39)),'climb':(12.3,(-30,75)),'hall':(8.2,(-66,72))}
out={}
for k,(h,(x,z)) in AREAS.items():
    free=(np.abs(g-h)<.35)&~low; d=cv2.distanceTransform(free.astype(np.uint8),cv2.DIST_L2,5)*H
    ok=(d>.6).astype(np.uint8); n,L=cv2.connectedComponents(ok); a,b=int((x-lo[0])/H),int((z-lo[2])/H); w=L==L[a,b]
    q=np.argwhere(w)*H+lo[[0,2]]; print(k,'area',round(w.sum()*H*H),'m2',q.min(0).round(1),q.max(0).round(1), 'component',L[a,b]); out[k]=w
np.savez_compressed('areas.npz',**out)
