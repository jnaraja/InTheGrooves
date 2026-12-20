"""8'->6' times from the rough ball-finder centre (no outline fit) vs the outline fit, both vs the iPhone."""
import csv, json, pickle, sys
sys.path.insert(0, "lab")
import numpy as np
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times
O = "lab/out/iphone_check/"
cal = json.load(open("lab/out/2026-12-20T043201Z_card-val/matcal.json"))
IPH = {"043522Z_putts-iphone": [0.9781, 1.2532, 0.9771, 0.7512], "050035Z_putts-iphone2": [0.7858, 1.0107, 0.8229]}
def crossings(rows, lines, times):
    along = lines[-1].mean(0) - lines[0].mean(0); along /= np.linalg.norm(along)
    out, cur = [], []
    def flush():
        if len(cur) < 6: return
        fr = np.array([q[0] for q in cur]); P = np.array([[q[1], q[2]] for q in cur]); t = times[fr]
        if (P[-1] - P[0]) @ along < 300: return
        cr = {}
        for k in (1, 3):
            ln = lines[k]; u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0]); n = np.array([u[1], -u[0]]); n *= np.sign(n @ along)
            s = (P - ln[0]) @ n; j = np.nonzero((s[:-1] < 0) & (s[1:] >= 0))[0]
            if len(j): j = j[0]; cr[k] = t[j] + (-s[j]) / (s[j+1] - s[j]) * (t[j+1] - t[j])
        if 1 in cr and 3 in cr: out.append(cr[3] - cr[1])
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= 3 and np.hypot(b[1]-a[1], b[2]-a[2]) / df > 2.0:
            if not cur: cur.append(a)
            cur.append(b)
        else:
            flush(); cur = []
    flush()
    return out
for name, iph in IPH.items():
    clip = f"2026-12-20T{name}"
    times, _, _ = steady_times(load_pts(f"data/clips/{clip}.frames.csv"))
    tag = "pu" if name.endswith("iphone") else "pu2"
    lines = [np.array(l) for l in json.load(open(O + f"{tag}_lines.json"))["lines"]]
    fit_rows = pickle.load(open(O + f"{tag}_track.pkl", "rb"))
    det = [r for r in csv.DictReader(open(f"lab/out/{clip}/detections.csv")) if r["x_px"]]
    px = np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]); mm = ball_on_mat_mm(cal, px)
    rough_rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    for label, rows in [("outline fit", fit_rows), ("rough centre", rough_rows)]:
        d = crossings(rows, lines, times)
        print(f"{name} {label:12s}: " + "  ".join(f"{x:.4f}" for x in d))
    print(f"{name} iPhone      : " + "  ".join(f"{x:.4f}" for x in iph))
