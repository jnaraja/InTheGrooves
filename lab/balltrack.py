"""Rolling ball: positions in mm per frame, then launch speed and direction (lab bench, offline). Milestone 5.

Per frame: the finder's detection (lab/run_ballfinder.py, detections.csv) is refined from the ball's outline
(lab/ballrefine.py, cone fit) and mapped to its contact point on the mat (lab/ballmm.py). Frame times are the steady
beat from lab/frametiming.py, not the raw stamps (those are up to ~9 ms late; over one frame that is a 50% error).
A constant delay between exposure and stamp cancels in speed.

Launch: the first run of frames where the ball moves more than MOVING_MM per frame. Positions are projected on
their own main direction; s(t) = v0 t + a t^2 / 2 is fitted over the first FIT_S seconds (a putt slows roughly
steadily on a mat; the first skid phase slows faster, so the window is short). v0 is the speed at the first moving
frame.

    lab/.venv/bin/python -I lab/balltrack.py data/clips/<clip>.mov --cal lab/out/<card clip>/matcal.json
"""
import argparse
import csv
import json
import os
import sys

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ballmm import ball_on_mat_mm  # noqa: E402
from ballrefine import refine  # noqa: E402
from frametiming import load_pts, steady_times  # noqa: E402

MOVING_MM = 2.0   # per frame: ~0.12 m/s at 60 fps
FIT_S = 0.25


def launch(times, mm, fit_s=FIT_S):
    """times (s), mm (Nx2) of consecutive moving frames -> dict(v0 m/s, accel m/s^2, angle deg, rms mm, n)."""
    t = np.asarray(times, float) - times[0]
    p = np.asarray(mm, float)
    use = t <= fit_s + 1e-9
    t, p = t[use], p[use]
    c = p.mean(0)
    d = np.linalg.svd(p - c)[2][0]
    if d @ (p[-1] - p[0]) < 0:
        d = -d
    s = (p - p[0]) @ d
    A = np.column_stack([np.ones_like(t), t, t * t / 2])
    coef, *_ = np.linalg.lstsq(A, s, rcond=None)
    rms = float(np.sqrt(np.mean((A @ coef - s) ** 2)))
    return {"v0_m_s": float(coef[1]) / 1000, "accel_m_s2": float(coef[2]) / 1000,
            "angle_deg": float(np.degrees(np.arctan2(d[1], d[0]))), "rms_mm": rms, "frames": int(use.sum())}


def track(clip, cal, detections_csv):
    """Refined contact points for every frame with a detection: list of (frame, x_mm, y_mm)."""
    dets = {int(r["frame"]): (float(r["x_px"]), float(r["y_px"]))
            for r in csv.DictReader(open(detections_csv)) if r["x_px"]}
    cap = cv2.VideoCapture(clip)
    out, i = [], 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        if i in dets:
            r = refine(f, *dets[i], cal=cal)
            if r:
                out.append((i, *ball_on_mat_mm(cal, [[r["x"], r["y"]]])[0]))
        i += 1
    return out


def moving_runs(rows, moving_mm=MOVING_MM, min_frames=6):
    """Runs of consecutive frames where the ball moves more than moving_mm per frame."""
    runs, cur = [], []
    for a, b in zip(rows, rows[1:]):
        if b[0] == a[0] + 1 and np.hypot(b[1] - a[1], b[2] - a[2]) > moving_mm:
            if not cur:
                cur = [a]
            cur.append(b)
        else:
            if len(cur) >= min_frames:
                runs.append(cur)
            cur = []
    if len(cur) >= min_frames:
        runs.append(cur)
    return runs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--out", default="lab/out")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    name = os.path.splitext(os.path.basename(a.clip))[0]
    rows = track(a.clip, cal, os.path.join(a.out, name, "detections.csv"))
    times, _, _ = steady_times(load_pts(os.path.splitext(a.clip)[0] + ".frames.csv"))
    for k, run in enumerate(moving_runs(rows)):
        fr = [r[0] for r in run]
        res = launch(times[fr], np.array([r[1:] for r in run]))
        print(f"roll {k}: frames {fr[0]}-{fr[-1]}, launch {res['v0_m_s']:.3f} m/s, slowing {-res['accel_m_s2']:.2f} "
              f"m/s^2, direction {res['angle_deg']:+.2f} deg, fit rms {res['rms_mm']:.2f} mm over {res['frames']} frames")


if __name__ == "__main__":
    main()
