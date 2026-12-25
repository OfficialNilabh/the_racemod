import json, pickle, numpy as np, collections, concurrent.futures as cf
import place
KA = None
def go(i):
    global KA
    if KA is None: KA = pickle.load(open('kowloon.pkl', 'rb')); place.AR.clear(); place.AR.update(KA); place.TURNS.update({k: 0 for k in KA}); place.MID.clear()
    return place.run(i, list(KA), np.arange(1, .59, -.05))
if __name__ == '__main__':
    ids = [i for i, t in place.T.items() if t['zone'] == 'large']
    with cf.ProcessPoolExecutor(14) as ex: R = list(ex.map(go, ids))
    json.dump(R, open('kfits.json', 'w')); C = collections.Counter(); N = collections.Counter()
    for i, c, z, o in R:
        b = max((v['s'] if v else 0) for v in o.values()); C[b] += 1; N.update(k for k, v in o.items() if v and v['s'] == 1)
        if b < 1: print(i, {k: v and (v['s'], v['clear']) for k, v in o.items()})
    print('best size of the 82 large tracks:', dict(C)); print('full size on:', dict(N))
