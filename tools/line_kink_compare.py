import json,glob,os,sys
import numpy as np
def kink(L,h):
    p=np.array(L); d=np.linalg.norm(np.diff(p,axis=0),axis=1); s=np.r_[0,np.cumsum(d)]
    step=max(0.08*h,.05); q=np.arange(0,s[-1],step); r=np.c_[[np.interp(q,s,p[:,k]) for k in range(3)]].T
    t=np.diff(r,axis=0); t/=np.linalg.norm(t,axis=1,keepdims=True)+1e-9
    return np.degrees(np.arccos(np.clip((t[1:]*t[:-1]).sum(1),-1,1))),r
dirs=sys.argv[1:]; tot=[0]*len(dirs); hard=[0]*len(dirs); out=[]
for f in sorted(glob.glob(dirs[-1]+'/*.json')):
    v=[]
    for i,d in enumerate(dirs):
        p=d+'/'+os.path.basename(f)
        if not os.path.exists(p): break
        J=json.load(open(p,encoding='utf8'))
        if not J.get('line'): break
        k,r=kink(J['line'],J.get('hint',3)); m=int(k.argmax())
        v.append((k.max(),int((k>18).sum()),min((x['near'] for x in J.get('flags',[])),default=9),r[m+1].round(1).tolist()))
        tot[i]+=v[-1][1]; hard[i]+=int((k>30).sum())
    if len(v)==len(dirs): out.append((os.path.basename(f)[8:-5],v))
print('>18:',tot,'>30:',hard)
out.sort(key=lambda o:-(o[1][-1][0]-o[1][0][0]))
for n,v in out[:10]: print(n,' | '.join('max %.0f n %d near %.2f'%a[:3] for a in v), v[-1][3])
