import json,numpy as np,cv2,math
from fit1 import load
if __name__=='__main__':
    R={i:r for i,p,r in json.load(open('fit1.json'))}
    for i,pl,P,L,S,t in sorted(load(),key=lambda a:max(R[a[0]].values())):
        if pl!='large' or max(R[i].values())>.95: continue
        r=cv2.minAreaRect(np.vstack([P,L,S]).astype(np.float32)); rp=cv2.minAreaRect(P.astype(np.float32))
        Y=np.array(t['line']['lap'])[:,1]; n=len(t['course']) if 'course' in t else 0
        print('%-46s fit %.2f  %d props  line box %3d x %3d  props box %3d x %3d  line y %.1f..%.1f  lap %d m'%(i[:46],max(R[i].values()),len(P),*sorted(r[1])[::-1],*sorted(rp[1])[::-1],Y.min(),Y.max(),np.linalg.norm(np.diff(np.array(t['line']['lap']),axis=0),axis=1).sum()))
