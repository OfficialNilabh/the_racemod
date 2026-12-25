import areas, pickle, numpy as np, json, concurrent.futures as cf
import place
def mk():
    O = areas.OCC; a, b = int((-11.9 + 125) / .2), int((-10.3 + 125) / .2); c, d = int((-83.1 + 125) / .2), int((-44.2 + 125) / .2); y = int(21.9 / .2); O[a:b, y:y + 24, c:d] = 0
    areas.A.clear(); areas.A['upper'] = (21.71, (20, -70), (-80, 54, -86, -36), 4.0); return areas.build()
if __name__ == '__main__':
    R = mk(); A = pickle.load(open('areas3.pkl', 'rb')); A.update(R); pickle.dump(A, open('areas3u.pkl', 'wb'))
def go(i):
    place.AR.update({'upper': pickle.load(open('areas3u.pkl', 'rb'))['upper']}) if 'upper' not in place.AR else 0; place.TURNS['upper'] = 0
    return place.run(i, ['upper'])
if __name__ == '__main__':
    F = json.load(open('fits.json')); B = {r[0]: max((v['s'] if v else 0) for v in r[3].values()) for r in F}; ids = [i for i in B if B[i] < .95]
    with cf.ProcessPoolExecutor(14) as ex:
        for i, c, z, o in ex.map(go, ids): print('%-44s best court %.2f  upper %s' % (i[8:], B[i], o['upper'] and (o['upper']['s'], o['upper']['clear'])))
