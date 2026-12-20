"""Milestone 6: which finer ball centre? Dev data only (the 7 iPhone putts, now dev). 2026-12-20.

For each sub-pixel method: (a) jitter = noise of the centre from frame to frame while the ball rolls (second
difference of position, rms / sqrt(6), in full-res px; motion itself barely shows in a second difference over
1/60 s); (b) 8'->6' time vs the iPhone for the 7 putts. "none" must reproduce detections.csv exactly.
"""
import csv, json, sys
sys.path.insert(0, "lab")
import cv2
import numpy as np
from ballfinder import Params, find_balls
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times

METHODS = ["none", "vpeak", "para", "wcent"]
O = "lab/out/iphone_check/"
cal = json.load(open("lab/out/2026-12-20T043201Z_card-val/matcal.json"))
IPH = {"043522Z_putts-iphone": ([0.9781, 1.2532, 0.9771, 0.7512], "pu"),
       "050035Z_putts-iphone2": ([0.7858, 1.0107, 0.8229], "pu2")}


def runs(rows):
    """Moving runs (lists of (frame, x, y)): step > 2 mm/frame (in mat mm), gaps <= 3 frames, >= 6 frames."""
    out, cur = [], []
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= 3 and np.hypot(b[1] - a[1], b[2] - a[2]) / df > 2.0:
            if not cur:
                cur.append(a)
            cur.append(b)
        else:
            if len(cur) >= 6:
                out.append(cur)
            cur = []
    if len(cur) >= 6:
        out.append(cur)
    return out


def crossing_time(run, lines, times):
    along = lines[-1].mean(0) - lines[0].mean(0); along /= np.linalg.norm(along)
    fr = np.array([q[0] for q in run]); P = np.array([[q[1], q[2]] for q in run]); t = times[fr]
    if (P[-1] - P[0]) @ along < 300:
        return None
    cr = {}
    for k in (1, 3):
        ln = lines[k]; u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0]); n = np.array([u[1], -u[0]])
        n *= np.sign(n @ along)
        s = (P - ln[0]) @ n; j = np.nonzero((s[:-1] < 0) & (s[1:] >= 0))[0]
        if len(j):
            j = j[0]; cr[k] = t[j] + (-s[j]) / (s[j + 1] - s[j]) * (t[j + 1] - t[j])
    return cr[3] - cr[1] if 1 in cr and 3 in cr else None


def jitter(run_px):
    """run_px: (frame, x, y) with consecutive frames only."""
    d = []
    for a, b, c in zip(run_px, run_px[1:], run_px[2:]):
        if b[0] - a[0] == 1 and c[0] - b[0] == 1:
            d += [a[1] - 2 * b[1] + c[1], a[2] - 2 * b[2] + c[2]]
    return np.array(d) / np.sqrt(6)


all_err = {m: [] for m in METHODS}
all_jit = {m: [] for m in METHODS}
for name, (iph, tag) in IPH.items():
    clip = f"2026-12-20T{name}"
    times, _, _ = steady_times(load_pts(f"data/clips/{clip}.frames.csv"))
    lines = [np.array(l) for l in json.load(open(O + f"{tag}_lines.json"))["lines"]]
    m = json.load(open(f"data/clips/{clip}.json"))["matRegion"]
    roi = (m["x"], m["y"], m["width"], m["height"])
    det = [r for r in csv.DictReader(open(f"lab/out/{clip}/detections.csv")) if r["x_px"]]
    ref = {int(r["frame"]): (float(r["x_px"]), float(r["y_px"])) for r in det}
    px = np.array(list(ref.values())); mm = ball_on_mat_mm(cal, px)
    rough = [(f, *q) for f, q in zip(ref, mm)]
    want = set()
    for rn in runs(rough):
        want.update(range(rn[0][0] - 4, rn[-1][0] + 5))
    found = {mt: {} for mt in METHODS}
    cap = cv2.VideoCapture(f"data/clips/{clip}.mov")
    i = 0
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if i in want:
            for mt in METHODS:
                d = find_balls(frame, Params(subpixel=mt), roi)
                if d:
                    found[mt][i] = (d[0].x, d[0].y)
        i += 1
    cap.release()
    bad = [f for f, q in found["none"].items() if f in ref and max(abs(q[0] - ref[f][0]), abs(q[1] - ref[f][1])) > 0.051]
    print(f"{name}: 'none' differs from detections.csv on {len(bad)} of {len(found['none'])} frames")
    for mt in METHODS:
        fr = sorted(found[mt]); P = np.array([found[mt][f] for f in fr])
        rows = [(f, *q) for f, q in zip(fr, ball_on_mat_mm(cal, P))]
        ts, jit = [], []
        for rn in runs(rows):
            t = crossing_time(rn, lines, times)
            if t is not None:
                ts.append(t)
                jit.append(jitter([(q[0], *found[mt][q[0]]) for q in rn]))
        if len(ts) != len(iph):
            print(f"  {mt}: {len(ts)} putts found, iPhone {len(iph)}; skipped")
            continue
        err = [100 * (a / b - 1) for a, b in zip(ts, iph)]
        all_err[mt] += err; all_jit[mt] += list(np.concatenate(jit))
        print(f"  {mt:6s} 8'->6' vs iPhone: " + " ".join(f"{e:+.2f}%" for e in err) +
              f"   jitter {np.sqrt(np.mean(np.concatenate(jit) ** 2)):.2f} px")
print("all 7 putts:")
for mt in METHODS:
    e = np.array(all_err[mt]); j = np.array(all_jit[mt])
    if len(e):
        print(f"  {mt:6s} worst {np.abs(e).max():.2f}%  rms {np.sqrt(np.mean(e ** 2)):.2f}%  jitter rms {np.sqrt(np.mean(j ** 2)):.2f} px")
