import cv2, numpy as np
med = np.load("lab/out/iphone_check/iph2_med.npy")
g = cv2.cvtColor(med, cv2.COLOR_BGR2GRAY)
th = cv2.subtract(g, cv2.morphologyEx(g, cv2.MORPH_OPEN, np.ones((15, 15), np.uint8)))
def fitline(x0, x1, y0, y1, excl=None):
    sub = th[y0:y1, x0:x1].astype(float)
    t = np.percentile(sub, 85)
    ys, xs = np.nonzero(sub > max(t, 25))
    xs = xs + x0; ys = ys + y0; w = th[ys, xs].astype(float)
    if excl is not None:
        k = (xs < excl[0]) | (xs > excl[1]); xs, ys, w = xs[k], ys[k], w[k]
    m = np.array([np.average(xs, weights=w), np.average(ys, weights=w)])
    C = np.cov(np.c_[xs - m[0], ys - m[1]].T, aweights=w)
    d = np.linalg.eigh(C)[1][:, -1]
    return m, d, len(xs)
def inter(a, b):
    (p, u), (q, v) = a[:2], b[:2]
    s = np.linalg.solve(np.c_[u, -v], q - p)
    return p + s[0] * u
# (tick box), (line band with exclusion) per tick, near (lower) and far (upper)
T = {
 "6' near": ((428, 484, 664, 692), (360, 640, 668, 692, (420, 490))),
 "6' far":  ((515, 560, 628, 652), (400, 680, 630, 650, (505, 565))),
 "7' near": ((978, 996, 680, 706), (880, 1100, 684, 702, (970, 1004))),
 "7' far":  ((982, 1000, 640, 666), (880, 1100, 646, 662, (975, 1006))),
 "8' near": ((1505, 1560, 702, 730), (1400, 1650, 704, 722, (1495, 1570))),
 "8' far":  ((1435, 1480, 658, 684), (1360, 1640, 662, 678, (1425, 1490))),
}
out = {}
for k, (tb, lb) in T.items():
    tk = fitline(*tb); ln = fitline(*lb[:4], excl=lb[4])
    p = inter(tk, ln); out[k] = p
    print(f"{k}: ({p[0]:7.1f}, {p[1]:6.1f})  tick px {tk[2]}, line px {ln[2]}")
np.save("lab/out/iphone_check/ticks2.npy", out, allow_pickle=True)
