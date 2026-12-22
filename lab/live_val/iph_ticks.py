"""Tick/line crossing points of the 8', 7', 6' ticks in the iPhone empty-mat picture (method of
lab/iphone_check/ticks_pu2.py; boxes read off lab/out/live_val/zoom_*.jpg). The 7' near line is fitted on its right
side only (the tripod pole hides the left)."""
import cv2, numpy as np
med = np.load("lab/out/live_val/iph_med.npy")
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
T = {
 "8' near": ((436, 484, 669, 703), (280, 640, 680, 693, (431, 489))),
 "8' far":  ((504, 546, 621, 649), (380, 660, 629, 642, (499, 551))),
 "7' near": ((900, 922, 667, 700), (900, 1060, 677, 690, (898, 926))),
 "7' far":  ((913, 932, 619, 648), (898, 1000, 627, 640, (909, 937))),
 "6' near": ((1347, 1387, 667, 703), (1200, 1560, 679, 692, (1342, 1393))),
 "6' far":  ((1303, 1335, 619, 649), (1200, 1560, 627, 640, (1298, 1341))),
}
out = {}
for k, (tb, lb) in T.items():
    tk = fitline(*tb); ln = fitline(*lb[:4], excl=lb[4])
    p = inter(tk, ln); out[k] = p
    print(f"{k}: ({p[0]:7.1f}, {p[1]:6.1f})  tick px {tk[2]}, line px {ln[2]}")
np.save("lab/out/live_val/iph_ticks.npy", out, allow_pickle=True)
vis = med.copy()
for k, p in out.items(): cv2.circle(vis, (int(round(p[0])), int(round(p[1]))), 6, (0, 0, 255), 2)
cv2.imwrite("lab/out/live_val/iph_ticks.jpg", vis[560:760, 300:1500])
