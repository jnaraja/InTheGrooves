"""Speed of each roll as the ball crosses one painted foot line (overhead clip).

    lab/.venv/bin/python -I lab/speed_at_line.py <clip.mov> --cal <matcal.json> [--line 8] [--warm 40]

Needs detections.csv from run_ballfinder.py. Tracks the outline-fit contact point every frame (cached as
track.pkl next to detections.csv; the cache key includes --warm), joins runs across outline dropouts of up to 3
frames, keeps rolls heading from 9' toward 5', and fits a quadratic to the distance along the mat against steady
frame time within +/-0.15 s of the crossing. Speed = its slope at the crossing.

Why a fixed line instead of balltrack's launch fit: launch speed depends on where tracking first catches the ball,
which varies by 25-230 mm between rolls (2026-12-20); every roll passes the same line.
Foot lines are found in the clip itself (matmarks) and named by position: the leftmost found line is taken as 9'
only if it lies within 150 px of the picture's left edge, else as 8'.
"""
import argparse
import csv
import json
import os
import pickle
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ballrefine  # noqa: E402
from frametiming import load_pts, steady_times  # noqa: E402
from matcal import pixels_to_mat_mm  # noqa: E402
from matmarks import clean_mat, find_marks  # noqa: E402

HALF_S = 0.15
GAP = 3
MOVING_MM = 2.0


def runs(rows, gap=GAP, mv=MOVING_MM, min_frames=6):
    out, cur = [], []
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= gap and np.hypot(b[1] - a[1], b[2] - a[2]) / df > mv:
            if not cur:
                cur = [a]
            cur.append(b)
        else:
            if len(cur) >= min_frames:
                out.append(cur)
            cur = []
    if len(cur) >= min_frames:
        out.append(cur)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--line", type=int, default=8, help="foot line in feet")
    ap.add_argument("--warm", type=float, default=ballrefine.WARM_EDGE)
    ap.add_argument("--out", default="lab/out")
    a = ap.parse_args()
    ballrefine.WARM_EDGE = a.warm
    from balltrack import track  # after the edge is set

    cal = json.load(open(a.cal))
    base = os.path.splitext(a.clip)[0]
    od = os.path.join(a.out, os.path.basename(base))
    pk = os.path.join(od, f"track_warm{a.warm:g}.pkl")
    if os.path.exists(pk):
        rows = pickle.load(open(pk, "rb"))
    else:
        rows = track(a.clip, cal, os.path.join(od, "detections.csv"))
        pickle.dump(rows, open(pk, "wb"))
    times, _, _ = steady_times(load_pts(base + ".frames.csv"))
    r = json.load(open(base + ".json"))["matRegion"]
    marks, _ = find_marks(clean_mat(a.clip, n=40), (r["x"], r["y"], r["width"], r["height"]))
    first_ft = 9 if marks[0]["x_mid"] < 150 else 8
    names = {first_ft - i: m for i, m in enumerate(marks)}
    print(f"foot lines: " + ", ".join(f"{k}' x {m['x_mid']:.0f}" for k, m in names.items()))
    m = names[a.line]
    ln = pixels_to_mat_mm(cal, np.array([m["top"], m["bottom"]], float))
    lines_mm = [pixels_to_mat_mm(cal, np.array([q["top"], q["bottom"]], float)).mean(0) for q in marks]
    along = lines_mm[-1] - lines_mm[0]
    along /= np.linalg.norm(along)
    u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0])
    n = np.array([u[1], -u[0]])
    n *= np.sign(n @ along)
    merged = []
    for rr in runs(rows):
        if merged and rr[0][0] - merged[-1][-1][0] <= GAP:
            merged[-1] += rr
        else:
            merged.append(list(rr))
    res = []
    for rr in merged:
        fr = np.array([q[0] for q in rr])
        P = np.array([[q[1], q[2]] for q in rr])
        if (P[-1] - P[0]) @ along < 200:
            continue
        s = (P - ln[0]) @ n
        j = np.nonzero((s[:-1] < 0) & (s[1:] >= 0))[0]
        if not len(j):
            continue
        j = j[0]
        t = times[fr] - times[0]
        tc = t[j] + (-s[j]) / (s[j + 1] - s[j]) * (t[j + 1] - t[j])
        w = np.abs(t - tc) <= HALF_S
        if w.sum() < 10 or t[w].min() > tc - HALF_S * 0.8 or t[w].max() < tc + HALF_S * 0.8:
            print(f"  roll at {t[0]:6.2f} s: too few frames around the line, skipped")
            continue
        c = np.polyfit(t[w] - tc, s[w], 2)
        fit_rms = float(np.sqrt(np.mean((np.polyval(c, t[w] - tc) - s[w]) ** 2)))
        res.append(dict(t_cross=float(tc), v_m_s=float(c[1]) / 1000, accel_m_s2=2 * float(c[0]) / 1000,
                        rms_mm=fit_rms, frames=int(w.sum())))
        print(f"  roll crossing {a.line}' at {tc:6.2f} s: {c[1] / 1000:.3f} m/s, accel {2 * c[0] / 1000:+.2f} m/s^2, "
              f"fit rms {fit_rms:.2f} mm, {int(w.sum())} frames")
    json.dump(res, open(os.path.join(od, f"speed_at_{a.line}ft.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
