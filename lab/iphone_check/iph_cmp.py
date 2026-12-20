import json, pickle, sys
sys.path.insert(0, "lab")
import numpy as np
from frametiming import load_pts, steady_times
S = "lab/out/iphone_check/"
ov = json.load(open(S + "ov_cross.json")); L = json.load(open(S + "ov_lines.json"))
near = np.array(L["near"])[:3]          # 8', 7', 6' top tick centres (mm), near long line
rows = pickle.load(open(S + "ov_track.pkl", "rb"))
times, _, _ = steady_times(load_pts("data/clips/2026-12-20T002414Z_exposure-set-to-1-500.frames.csv")); t0 = times[0]
along = near[2] - near[0]; along /= np.linalg.norm(along)
nrm = np.array([-along[1], along[0]])
# which side is the phone? the ball offsets were positive from near line; phone is on the other side
ball_side = np.sign(np.mean([(np.array(r[1:3]) - near[0]) @ nrm for r in rows]))
nrm_phone = -ball_side * nrm
D = 813.0
# overhead rests: median contact 0.3-1.5 s after each run end
ov_rest = []
fr = np.array([r[0] for r in rows]); P = np.array([[r[1], r[2]] for r in rows])
for o in ov:
    te = o["end_t"] - t0
    s = (times[fr] - t0 > te + 0.3) & (times[fr] - t0 < te + 1.5)
    ov_rest.append(np.median(P[s], 0) if s.sum() > 20 else None)
a = np.load(S + "iph_ball.npy"); it, icx = a[:, 1], a[:, 2] + a[:, 4] / 2
# iPhone rests (from the time summary): windows where the ball sits still
iph_rest_windows = [(9.5, 11.0), (16.5, 17.9), (22.5, 23.4), (31.5, 32.4), (37.6, 38.8), (44.0, 45.2)]
iph_rest = [np.median(icx[(it > lo) & (it < hi)]) for lo, hi in iph_rest_windows]
ov_rest_used = [ov_rest[i] for i in (0, 1, 2, 3, 4, 5)]
print("iPhone rest columns:", np.round(iph_rest, 1))
print("overhead rests mm:", [None if r is None else np.round(r, 1).tolist() for r in ov_rest_used])
TICK_COL = {"8'": 1550.0, "7'": 975.0, "6'": 427.0}
def col(Pm, Xc, th, f, cx=960.0):
    """Column of mat point(s) Pm seen from phone at along=Xc, D mm off the near line (phone side)."""
    rel = np.atleast_2d(Pm) - near[1]
    u = rel @ along - Xc; v = rel @ nrm_phone * -1 + D   # depth from phone
    return cx - f * np.tan(np.arctan2(u, v) - th) * SIGN
def fit(pts, cols, Dfree=False):
    best = None
    for Xc in np.arange(-400, 401, 4.0):
        for th in np.radians(np.arange(-10, 10.1, 0.25)):
            uu = []
            rel = pts - near[1]; u = rel @ along - Xc; v = -(rel @ nrm_phone) + D
            tt = np.tan(np.arctan2(u, v) - th)
            # linear in (f, cx): cols = cx - SIGN f tt
            A = np.c_[-SIGN * tt, np.ones(len(tt))]
            sol, *_ = np.linalg.lstsq(A, cols, rcond=None)
            if len(pts) <= 3: sol = np.array([np.linalg.lstsq(A[:, :1], cols - 960, rcond=None)[0][0], 960.0])
            e = A @ sol - cols; sse = float(e @ e)
            if best is None or sse < best[0]: best = (sse, Xc, th, sol[0], sol[1], e)
    return best
# image left/right vs mat direction: ball rolls 8'->6' while iPhone x decreases
SIGN = 1.0
tick_pts = near; tick_cols = np.array([TICK_COL["8'"], TICK_COL["7'"], TICK_COL["6'"]])
g_t = fit(tick_pts, tick_cols)
print(f"ticks-only fit: Xc {g_t[1]:.0f} mm from 7', yaw {np.degrees(g_t[2]):.2f} deg, f {g_t[3]:.0f}, cx {g_t[4]:.0f}, resid px {np.round(g_t[5],1)}")
rp = np.array([r for r in ov_rest_used]); g_r = fit(rp, np.array(iph_rest))
print(f"rests-only fit: Xc {g_r[1]:.0f}, yaw {np.degrees(g_r[2]):.2f}, f {g_r[3]:.0f}, cx {g_r[4]:.0f}, resid px {np.round(g_r[5],1)}")
def pred(g, pts):
    rel = pts - near[1]; u = rel @ along - g[1]; v = -(rel @ nrm_phone) + D
    return g[4] - SIGN * g[3] * np.tan(np.arctan2(u, v) - g[2])
print("ticks-fit predicts rest columns:", np.round(pred(g_t, rp), 1), "measured", np.round(iph_rest, 1))
print("rests-fit predicts tick columns:", np.round(pred(g_r, tick_pts), 1), "eyeballed", tick_cols)
pickle.dump(dict(g_t=g_t, g_r=g_r, along=along, nrm_phone=nrm_phone, near=near), open(S + "iph_geom.pkl", "wb"))

import cv2
lines = [np.array(l) for l in L["lines"][:3]]
def fit_fixed(pts, cols):
    best = None
    for Xc in np.arange(-400, 401, 2.0):
        for th in np.radians(np.arange(-10, 10.01, 0.05)):
            rel = pts - near[1]; u = rel @ along - Xc; v = -(rel @ nrm_phone) + D
            tt = np.tan(np.arctan2(u, v) - th)
            f = np.linalg.lstsq((-tt)[:, None], cols - 960, rcond=None)[0][0]
            e = 960 - f * tt - cols; sse = float(e @ e)
            if best is None or sse < best[0]: best = (sse, Xc, th, f, 960.0, e)
    return best
pts = np.vstack([near[1:], rp]); cols = np.r_[tick_cols[1:], iph_rest]
g_m = fit_fixed(pts, cols)
print(f"7',6' ticks + rests, cx 960: Xc {g_m[1]:.0f}, yaw {np.degrees(g_m[2]):.2f}, f {g_m[3]:.0f}, resid {np.round(g_m[5],1)}")
print("  predicts 8' near/far columns:", np.round(pred(g_m, lines[0]), 1))
print("ticks fit predicts near/far columns:", [np.round(pred(g_t, l), 1).tolist() for l in lines])
med = np.load(S + "iph_strip_med.npy")
for name, x0, k in [("8", 1440, 0), ("6", 360, 2)]:
    c = med[128:162, x0:x0 + 200].astype(np.float32); c = (c - c.min()) / (c.max() - c.min()) * 255
    big = cv2.cvtColor(cv2.resize(c.astype(np.uint8), None, fx=4, fy=12, interpolation=cv2.INTER_CUBIC)[..., 0], cv2.COLOR_GRAY2BGR) if c.ndim == 3 else None
    big = cv2.resize(c.astype(np.uint8), None, fx=4, fy=12, interpolation=cv2.INTER_CUBIC)
    for g, colr in [(g_t, (0, 0, 255)), (g_m, (255, 0, 0))]:
        for xx in pred(g, lines[k]):
            X = int((xx - x0) * 4); cv2.line(big, (X, 0), (X, 400), colr, 1)
    for xx in range(0, 200, 10):
        cv2.line(big, (xx * 4, 0), (xx * 4, 10 if xx % 50 else 30), (0, 255, 255), 1)
        if xx % 50 == 0: cv2.putText(big, str(x0 + xx), (xx * 4 + 2, 25), 0, 0.5, (0, 255, 255), 1)
    cv2.imwrite(S + f"scratchpad/ov{name}.jpg", big)

print()
ball_dir = -nrm_phone
def foot_point(k, o):
    ln = lines[k]; u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0])
    # point on foot line k whose distance from the near line is o (toward the ball side)
    return ln[0] + u * o / abs(u @ ball_dir)
iph_starts = [7.5, 14.0, 20.5, 29.0, 35.5, 41.5, 48.5, 57.0, 65.0]
NAMES = ["8'", "7'", "6'"]
def iph_cross(t_lo, t_hi, xq):
    s = (it > t_lo) & (it < t_hi); T, X = it[s], icx[s]
    j = np.nonzero((X[:-1] > xq) & (X[1:] <= xq))[0]
    if not len(j): return None
    j = j[0]; w = slice(max(0, j - 6), j + 8)
    c = np.polyfit(T[w], X[w], 2); r = np.roots(c - [0, 0, xq]); r = r[np.isreal(r)].real
    return float(r[np.argmin(abs(r - T[j]))])
# merge the split overhead roll (48.08 + 48.50)
ovr = []
for o in ov:
    if ovr and o["start"] - ovr[-1]["start"] < 1.0: ovr[-1]["cr"].update(o["cr"])
    else: ovr.append(dict(start=o["start"], cr=dict(o["cr"])))
print(f"{len(ovr)} overhead rolls, {len(iph_starts)} iPhone rolls")
out = []
for n, (o, ts) in enumerate(zip(ovr, iph_starts)):
    cr = {int(k): v for k, v in o["cr"].items()}
    for gname, g in [("fit A (7',6' ticks + rests)", g_m), ("fit B (3 ticks)", g_t)]:
        ic = {}
        for k, (tov, off) in cr.items():
            if k > 2: continue
            ic[k] = iph_cross(ts - 0.6, ts + 3.5, float(pred(g, foot_point(k, off)[None])[0]))
        for a_, b_ in [(0, 1), (1, 2), (0, 2)]:
            if a_ in cr and b_ in cr and ic.get(a_) and ic.get(b_):
                dov = cr[b_][0] - cr[a_][0]; dip = ic[b_] - ic[a_]
                out.append((n + 1, gname, f"{NAMES[a_]}->{NAMES[b_]}", dov, dip, (dov - dip) / dip * 100))
for r in out: print(f"roll {r[0]}  {r[2]:7s} {r[1]:28s} overhead {r[3]:.4f} s  iPhone {r[4]:.4f} s  diff {r[5]:+5.2f}%")

print()
P7o, P7i = [], []
for o, ts in zip(ovr, iph_starts):
    cr = {int(k): v for k, v in o["cr"].items()}
    if 1 in cr:
        xi = iph_cross(ts - 0.6, ts + 3.5, float(pred(g_m, foot_point(1, cr[1][1])[None])[0]))
        P7o.append(cr[1][0] - t0); P7i.append(xi)
P7o, P7i = np.array(P7o), np.array(P7i)
c = np.polyfit(P7o, P7i, 1); res = P7i - np.polyval(c, P7o)
print(f"7' crossings, iPhone time vs overhead time over {P7o[-1]-P7o[0]:.1f} s: slope {c[0]:.5f}, offset {c[1]:.3f} s, "
      f"residuals ms {np.round(res*1000, 1)}")
# same with raw overhead stamps
from frametiming import load_pts as LP
pts = LP("data/clips/2026-12-20T002414Z_exposure-set-to-1-500.frames.csv")
print("iPhone frame steps ms (median, min, max):", np.round(np.median(np.diff(it))*1000, 3), np.round(np.diff(it).min()*1000, 3), np.round(np.diff(it).max()*1000, 3))
