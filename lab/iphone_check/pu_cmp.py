import json, pickle, sys
sys.path.insert(0, "lab")
import numpy as np, cv2
from frametiming import load_pts, steady_times
S = "lab/out/iphone_check/"
CLIP = "data/clips/2026-12-20T043522Z_putts-iphone"
ov = json.load(open(S + "pu_cross.json")); L = json.load(open(S + "pu_lines.json"))
lines = [np.array(l) for l in L["lines"]]          # 9', 8', 7', 6', 5': [top(near), bottom(far)] mm
tk = np.load(S + "ticks_pu.npy", allow_pickle=True).item()
obj, img = [], []
for k, nm in [(1, "8'"), (2, "7'"), (3, "6'")]:
    for j, side in [(1, "near"), (0, "far")]:  # phone on the carpet side: bottom ticks are near
        obj.append([*lines[k][j], 0.0]); img.append(tk[f"{nm} {side}"])
obj = np.array(obj, float); img = np.array(img, float)
R_MM = 42.67 / 2
rows = pickle.load(open(S + "pu_track.pkl", "rb"))
times, _, _ = steady_times(load_pts(CLIP + ".frames.csv")); t0 = times[0]
fr = np.array([r[0] for r in rows]); P = np.array([[r[1], r[2]] for r in rows])
a = np.load(S + "pu_ball.npy"); it = a[:, 1]; icx = a[:, 2] + a[:, 4] / 2; icy = a[:, 3] + a[:, 5] / 2
# rests: overhead median contact in each rest window from the ball finder log; iPhone median centre
ov_rest_win = [(8.45, 11.52), (19.97, 22.60), (31.59, 33.42), (41.84, 43.67), (50.00, 51.30), (73.06, 74.46),
               (81.50, 83.00), (90.72, 92.11)]
ov_rest = [np.median(P[(times[fr] - t0 > lo + 0.1) & (times[fr] - t0 < hi - 0.1)], 0) for lo, hi in ov_rest_win]
def project(f, rv, tv, pts3):
    K = np.array([[f, 0, 960], [0, f, 540], [0, 0, 1.0]])
    return cv2.projectPoints(np.array(pts3, float), rv, tv, K, None)[0].reshape(-1, 2)
def pose(f):
    K = np.array([[f, 0, 960], [0, f, 540], [0, 0, 1.0]])
    ok, rv, tv = cv2.solvePnP(obj, img, K, None, flags=cv2.SOLVEPNP_IPPE)
    ok, rv, tv = cv2.solvePnP(obj, img, K, None, rv, tv, True, cv2.SOLVEPNP_ITERATIVE)
    e = project(f, rv, tv, obj) - img
    R = cv2.Rodrigues(rv)[0]; C = -R.T @ tv.ravel()
    up = np.sign(C[2])  # +z or -z toward the camera
    return rv, tv, e, C, up
print("iPhone rest windows: find by stillness")
# iPhone rests: runs of >0.5 s where centre moves < 1 px
still = np.r_[False, np.abs(np.diff(icx)) < 0.6]
iph_rest = []; cur = []
for k in range(len(it)):
    if still[k] and (not cur or it[k] - it[cur[-1]] < 0.05): cur.append(k)
    else:
        if cur and it[cur[-1]] - it[cur[0]] > 0.5: iph_rest.append((it[cur[0]], it[cur[-1]], np.median(icx[cur]), np.median(icy[cur])))
        cur = [k] if still[k] else []
for r in iph_rest: print(f"  {r[0]:6.2f}-{r[1]:6.2f}  ({r[2]:.1f}, {r[3]:.1f})")

OFF = 13.3  # iPhone clock minus overhead clock, from the putt starts (20.2 vs 7.0 ... 112.0 vs 98.7)
iph_r = []
for lo, hi in ov_rest_win:
    s = (it > lo + OFF + 0.3) & (it < hi + OFF - 0.3)
    iph_r.append((np.median(icx[s]), np.median(icy[s]), s.sum(), np.ptp(icx[s]) if s.sum() else 0))
print("iPhone at overhead rest times (x, y, n, x spread):", [tuple(np.round(r, 1)) for r in iph_r])
for f in (1300, 1400, 1460, 1550, 1650):
    rv, tv, e, C, up = pose(f)
    cen3 = [[*p, up * R_MM] for p in ov_rest]
    pr = project(f, rv, tv, cen3)
    dx = pr[:, 0] - np.array([r[0] for r in iph_r])
    print(f"f {f}: tick resid px {np.round(np.abs(e).max(), 2)}, camera at {np.round(C, 0)} mm, "
          f"rest x resid {np.round(dx, 1)}")

print()
NAMES = {1: "8'", 2: "7'", 3: "6'"}
def iph_cross(t_lo, t_hi, xq):
    s = (it > t_lo) & (it < t_hi); T, X = it[s], icx[s]
    j = np.nonzero((X[:-1] < xq) & (X[1:] >= xq))[0]
    if not len(j): return None
    j = j[0]; w = slice(max(0, j - 6), j + 8)
    c = np.polyfit(T[w], X[w], 2); r = np.roots(c - [0, 0, xq]); r = r[np.isreal(r)].real
    return float(r[np.argmin(abs(r - T[j]))])
results = {}
for f in (1400, 1460, 1550):
    rv, tv, e, C, up = pose(f)
    for n, o in enumerate(ov):
        cr = {int(k): v for k, v in o["cr"].items() if int(k) in NAMES}
        ts = o["start"] + OFF
        ic = {k: iph_cross(ts - 1.0, ts + 4.0, float(project(f, rv, tv, [[*v[2], up * R_MM]])[0, 0])) for k, v in cr.items()}
        for a_, b_ in [(1, 2), (2, 3), (1, 3)]:
            if a_ in cr and b_ in cr and ic.get(a_) and ic.get(b_):
                dov = cr[b_][0] - cr[a_][0]; dip = ic[b_] - ic[a_]
                results.setdefault((n + 1, f"{NAMES[a_]}->{NAMES[b_]}"), {})[f] = (dov, dip, (dov - dip) / dip * 100)
for (n, iv), d in sorted(results.items()):
    dov, dip, _ = d[1460]
    print(f"roll {n}  {iv:7s} overhead {dov:.4f} s  iPhone {dip:.4f} s  diff " +
          "  ".join(f"f{f}: {d[f][2]:+5.2f}%" for f in sorted(d)))

print()
rv, tv, e, C, up = pose(1460)
P7o, P7i = [], []
for o in ov:
    v = {int(k): q for k, q in o["cr"].items()}.get(2)
    if v:
        xi = iph_cross(o["start"] + OFF - 1.0, o["start"] + OFF + 4.0, float(project(1460, rv, tv, [[*v[2], up * R_MM]])[0, 0]))
        P7o.append(v[0]); P7i.append(xi)
P7o, P7i = np.array(P7o), np.array(P7i); c = np.polyfit(P7o, P7i, 1)
print(f"7' crossings over {P7o[-1]-P7o[0]:.1f} s: slope {c[0]:.5f}, residuals ms {np.round((P7i - np.polyval(c, P7o))*1000, 1)}")
# roll 7 overhead gap near 8'
s = (times[fr] - t0 > 51.3) & (times[fr] - t0 < 51.9)
print("roll 7 overhead tracked frames 51.3-51.9 s:", list(zip(fr[s], np.round(P[s][:, 1]))))
print("8' line along-mat mm (near/far):", np.round(lines[1][:, 1]))
