import sys, os, json, pickle
sys.path.insert(0, "lab")
import numpy as np, cv2
import ballrefine
ballrefine.WARM_EDGE = 70  # check only: warmer, darker room light (ball R-B ~40-46)
from balltrack import track, moving_runs
from frametiming import load_pts, steady_times
from matcal import pixels_to_mat_mm
from matmarks import clean_mat, find_marks
clip = "data/clips/2026-12-20T050035Z_putts-iphone2.mov"
calclip = "data/clips/2026-12-20T043201Z_card-val.mov"
cal = json.load(open("lab/out/2026-12-20T043201Z_card-val/matcal.json"))
g1 = clean_mat(clip, n=40); g0 = clean_mat(calclip, n=40)
# floor above the mat (top rows) to check camera unmoved
sh = cv2.phaseCorrelate(np.float32(g0[0:250]), np.float32(g1[0:250]))
print("camera shift vs card clip (floor):", np.round(sh[0], 2), "px, response", round(sh[1], 2))
r = json.load(open(os.path.splitext(clip)[0] + ".json"))["matRegion"]
marks, _ = find_marks(g1, (r["x"], r["y"], r["width"], r["height"]))
print("foot lines x px:", [round(m["x_mid"], 1) for m in marks])
lines = [pixels_to_mat_mm(cal, np.array([m["top"], m["bottom"]], float)) for m in marks]
near = np.array([ln[1] for ln in lines])  # bottom ticks = near long line (phone on the carpet side)
pk = "lab/out/iphone_check/pu2_track.pkl"
if os.path.exists(pk): rows = pickle.load(open(pk, "rb"))
else:
    rows = track(clip, cal, f"lab/out/{os.path.splitext(os.path.basename(clip))[0]}/detections.csv")
    pickle.dump(rows, open(pk, "wb"))
times, _, _ = steady_times(load_pts(os.path.splitext(clip)[0] + ".frames.csv"))
along = near[-1] - near[0]; along /= np.linalg.norm(along)
nl_u = along; nl_n = np.array([-along[1], along[0]])
res = []
def runs_gap(rows, gap=3, mv=2.0):
    out, cur = [], []
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= gap and np.hypot(b[1]-a[1], b[2]-a[2]) / df > mv:
            if not cur: cur = [a]
            cur.append(b)
        else:
            if len(cur) >= 6: out.append(cur)
            cur = []
    if len(cur) >= 6: out.append(cur)
    return out
NAMES = ["9'", "8'", "7'", "6'", "5'"]
for run in runs_gap(rows):
    fr = np.array([q[0] for q in run]); P = np.array([[q[1], q[2]] for q in run]); t = times[fr]
    if (P[-1] - P[0]) @ along < 300: continue  # only rolls toward 5'
    cr = {}
    for k, ln in enumerate(lines):
        u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0]); n = np.array([u[1], -u[0]]); n *= np.sign(n @ along)
        s = (P - ln[0]) @ n
        j = np.nonzero((s[:-1] < 0) & (s[1:] >= 0))[0]
        if len(j):
            j = j[0]; f = -s[j] / (s[j+1] - s[j])
            pt = P[j] + f * (P[j+1] - P[j])
            o = abs((pt - near[0]) @ nl_n)
            cr[k] = (float(t[j] + f * (t[j+1] - t[j])), float(o), pt.tolist())
    res.append(dict(start=float(t[0]-times[0]), cr=cr))
    res[-1]["end_mm"] = P[-1].tolist(); res[-1]["end_t"] = float(t[-1])
    print(f"roll from {t[0]-times[0]:6.2f} s:", {NAMES[k]: (round(v[0]-times[0],4), round(v[1],1)) for k, v in cr.items()})
json.dump(res, open("lab/out/iphone_check/pu2_cross.json", "w"))

json.dump(dict(lines=[l.tolist() for l in lines], near=near.tolist()), open("lab/out/iphone_check/pu2_lines.json","w"))
