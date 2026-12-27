"""Speed at the 1 ft gate on fast putts: current method vs a short-window 240 fps measurement (2026-12-26, dev).

Truth per putt: all 240 fps contact points within +/-SHORT_S of the 1 ft crossing, quadratic, slope at the crossing.
Test: gates.measure's speed (quadratic over +/-0.15 s) at 60 fps (every 4th frame, offsets 0-3) and at 240 fps.
Prints, per putt, the window's earliest point (time before the crossing and distance from start) so a window
that reaches back to the strike shows.

    lab/.venv/bin/python -I lab/speed1_eval.py <clip.mov> --cal <matcal.json> [--toward right] [--plot out.png]
"""
import argparse, csv, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np

import gates
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times

STEP = 4
SHORT_S = 0.04


def short_speed(run, p0, times, g=gates.GATES_MM[0]):
    fr = np.array([q[0] for q in run]); P = np.array([[q[1], q[2]] for q in run]); t = times[fr]
    d = np.hypot(*(P - p0).T)
    j = np.nonzero((d[:-1] < g) & (d[1:] >= g))[0]
    if not len(j):
        return None, None, None
    j = j[0]
    tc = t[j] + (g - d[j]) / (d[j + 1] - d[j]) * (t[j + 1] - t[j])
    w = np.abs(t - tc) <= SHORT_S
    if w.sum() < 12:
        return None, None, None
    c = np.polyfit(t[w] - tc, d[w], 2)
    return float(c[1] / 1000), tc, (t, d)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--det", default="detections_vpeak.csv")
    ap.add_argument("--toward", choices=["right", "left"], default="right")
    ap.add_argument("--plot")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    base = os.path.splitext(a.clip)[0]
    times, _, _ = steady_times(load_pts(base + ".frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{os.path.basename(base)}/{a.det}")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    fwd = gates.toward_mm(cal, a.toward)

    tests = []
    for k in range(STEP):
        sub = [(r[0] // STEP, r[1], r[2]) for r in rows if r[0] % STEP == k]
        ps = gates.putts(sub, times[k::STEP], forward=fwd)
        for p in ps:
            p["first240"], p["last240"] = p["first"] * STEP + k, p["last"] * STEP + k
        tests.append(ps)
    allrows = gates.drop_jumps(sorted({r[0]: r for r in rows}.values()), gates.MAX_STEP_MM / STEP, gates.MAX_GAP * STEP)

    curves = []
    print("putt  truth(+/-0.04s)  240fps(+/-0.15s)  60fps offsets 0-3 (+/-0.15s) %  | window start: s before 1', mm from start")
    for i, p in enumerate(tests[0]):
        if 1 not in [1]:
            pass
        f0, f1 = p["first240"] - STEP, p["last240"]
        run = [r for r in allrows if f0 <= r[0] <= f1]
        p0 = gates.rest_point(allrows, f0, times)
        if p0 is None or len(run) < 10:
            continue
        v, tc, td = short_speed(run, p0, times)
        if v is None:
            continue
        ref = gates.measure(run, p0, times)
        t, d = td
        early = t >= tc - gates.FIT_HALF_S
        k0 = np.argmax(early)
        line = f"{i + 1:3d}   {v:.3f}           "
        line += f"{ref['v1']:.3f} {100 * (ref['v1'] / v - 1):+5.1f}%   " if ref["v1"] else "  -            "
        for k in range(STEP):
            m = [q for q in tests[k] if abs(times[q["first240"]] - times[p["first240"]]) <= 0.1]
            line += f" {100 * (m[0]['v1'] / v - 1):+5.1f}" if m and m[0]["v1"] else "     -"
        line += f"   | run starts {tc - t[0]:.3f} s before 1' at {d[0]:.0f} mm"
        print(line)
        curves.append((i + 1, v, t - tc, d))
    if a.plot:
        import matplotlib; matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(9, 5))
        for n, v, tt, d in curves:
            w = (tt > -0.3) & (tt < 0.2)
            ax.plot(tt[w], d[w] - 304.8 - v * 1000 * tt[w], ".", ms=2, label=f"{n}: {v:.2f} m/s")
        ax.axvspan(-0.15, 0.15, alpha=0.08)
        ax.set_xlabel("s from 1 ft crossing"); ax.set_ylabel("distance minus straight line at truth speed (mm)")
        ax.legend(fontsize=6, ncol=2); fig.savefig(a.plot, dpi=120)


if __name__ == "__main__":
    main()
