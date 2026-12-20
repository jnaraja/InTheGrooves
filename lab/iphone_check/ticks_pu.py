import cv2, numpy as np
med = np.load("lab/out/iphone_check/pu_med.npy")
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
 "8' near": ((395, 450, 783, 825), (300, 600, 794, 808, (390, 455))),
 "8' far":  ((468, 512, 718, 752), (300, 620, 727, 741, (462, 518))),
 "7' near": ((930, 948, 782, 822), (820, 985, 794, 808, (924, 956))),
 "7' far":  ((930, 948, 730, 752), (820, 1080, 728, 742, (924, 1000))),
 "6' near": ((1416, 1476, 785, 830), (1250, 1600, 800, 813, (1408, 1482))),
 "6' far":  ((1350, 1396, 722, 756), (1250, 1600, 733, 747, (1345, 1402))),
}
out = {}
for k, (tb, lb) in T.items():
    tk = fitline(*tb); ln = fitline(*lb[:4], excl=lb[4])
    p = inter(tk, ln); out[k] = p
    print(f"{k}: ({p[0]:7.1f}, {p[1]:6.1f})  tick px {tk[2]}, line px {ln[2]}")
np.save("lab/out/iphone_check/ticks_pu.npy", out, allow_pickle=True)
