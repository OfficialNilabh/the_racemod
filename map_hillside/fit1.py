import json,glob,numpy as np,cv2,collections
from scipy.signal import fftconvolve
import concurrent.futures as cf
A=np.load('areas.npz'); lo=np.array([-125.,-125.]); H=.2; C=.4
def coarse(w): n=(w.shape[0]//2)*2; return w[:n,:n].reshape(n//2,2,n//2,2).all((1,3))
AR={k:coarse(A[k]) for k in A}
def load():
    T=[]
    for f in glob.glob('D:/ClaudeProjects/zone-mod-loader/out/mods/*/tracks/*.json'):
        t=json.load(open(f,encoding='utf8')); P=np.array([p['pos'] for p in t['props']])[:,[0,2]]; L=np.array(t['line']['lap'] or [p['pos'] for p in t['props']])[:,[0,2]]; S=np.array([t['spawn']['pos']])[:,[0,2]]
        d=np.r_[0,np.cumsum(np.linalg.norm(np.diff(L,axis=0),axis=1))]; n=max(int(d[-1]/.3),2); u=np.linspace(0,d[-1],n); L=np.c_[np.interp(u,d,L[:,0]),np.interp(u,d,L[:,1])]
        T.append((t['id'],t['place'],P,L,S,t))
    return T
def best(a):
    id_,pl,P,L,S=a; X=np.vstack([P,L,S]); r={}
    for k,w in AR.items():
        if k=='hall' and pl!='small': continue
        ij=np.argwhere(w); i0,j0=ij.min(0); i1,j1=ij.max(0)+1; B=(~np.pad(w[i0:i1,j0:j1],1)).astype(np.float32); b=(0,)
        for s in np.arange(1.,.34,-.05):
            for th in range(0,180,5):
                c,q=np.cos(np.radians(th)),np.sin(np.radians(th)); Y=((X-X.mean(0))*s)@np.array([[c,-q],[q,c]]); Z=np.round((Y-Y.min(0))/C).astype(int); sh=Z.max(0)+1
                if sh[0]>B.shape[0] or sh[1]>B.shape[1]: continue
                M=np.zeros(sh,np.float32); M[Z[:,0],Z[:,1]]=1
                if fftconvolve(B,M[::-1,::-1],'valid').min()<.5: b=(round(float(s),2),th); break
            if b[0]: break
        r[k]=b[0]
    return id_,pl,r
if __name__=='__main__':
    T=load()
    with cf.ProcessPoolExecutor(14) as ex: R=list(ex.map(best,[t[:5] for t in T],chunksize=2))
    json.dump(R,open('fit1.json','w'))
    for pl in('large','medium','small'):
        Q=[(max(r.values()),r,i) for i,p,r in R if p==pl]; Q.sort(key=lambda q:q[0]); print(pl,collections.Counter(q[0] for q in Q))
        if pl!='small': [print(q[0],q[2],q[1]) for q in Q if q[0]<1]
