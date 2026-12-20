import cv2, numpy as np
med = np.load("lab/out/iphone_check/pu2_med.npy")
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
 "8' near": ((373, 428, 707, 749), (278, 578, 718, 732, (368, 433))),
 "8' far":  ((446, 490, 642, 676), (278, 598, 651, 665, (440, 496))),
 "7' near": ((908, 926, 706, 746), (798, 963, 718, 732, (902, 934))),
 "7' far":  ((908, 926, 654, 676), (798, 1058, 652, 666, (902, 978))),
 "6' near": ((1394, 1454, 709, 754), (1228, 1578, 724, 737, (1386, 1460))),
 "6' far":  ((1328, 1374, 646, 680), (1228, 1578, 657, 671, (1323, 1380))),
}
out = {}
for k, (tb, lb) in T.items():
    tk = fitline(*tb); ln = fitline(*lb[:4], excl=lb[4])
    p = inter(tk, ln); out[k] = p
    print(f"{k}: ({p[0]:7.1f}, {p[1]:6.1f})  tick px {tk[2]}, line px {ln[2]}")
np.save("lab/out/iphone_check/ticks_pu2.npy", out, allow_pickle=True)
