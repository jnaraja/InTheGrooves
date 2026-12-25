"""Gate timing at 60 fps vs 240 fps on the same iPhone Slo-Mo clip (2026-12-24; rule in CHANGELOG, set before recording).

Test: the clip thinned to every 4th frame (offsets 0-3), each run through gates.putts exactly as a 60 fps clip.
Reference, per putt: all 240 fps contact points from just before the putt's start to its last moving frame, own rest
point (gates.rest_point over the 0.5 s before the start, from 240 fps points), gates.measure (quadratic crossings
over +/-0.1 s, ~48 points). The putt's start and end frames come from the offset-0 run (thinned frames x4), so the
reference depends on the 60 fps search only for where to look.

    lab/.venv/bin/python -I lab/slomo_check.py <clip.mov> --cal <matcal.json> [--toward left] [--limit-pct 1]

Pass: >= 8 putts that the reference times (reached 3 ft + 10 cm, seen at both gates), and for each such putt all 4
offsets time it within --limit-pct of the reference.
"""
import argparse, csv, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np

import gates
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times

STEP = 4


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--det", default="detections_vpeak.csv")
    ap.add_argument("--toward", choices=["right", "left", "any"], default="left")
    ap.add_argument("--limit-pct", type=float, default=1.0)
    ap.add_argument("--need", type=int, default=8)
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    base = os.path.splitext(a.clip)[0]
    times, _, period = steady_times(load_pts(base + ".frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{os.path.basename(base)}/{a.det}")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    fwd = None if a.toward == "any" else gates.toward_mm(cal, a.toward)
    print(f"{os.path.basename(base)}: {len(times)} frames, period {period * 1000:.4f} ms, ball in {len(rows)} frames")

    # test: thinned to 60 fps, renumbered so frame steps are 1 as in a real 60 fps clip
    tests = []
    for k in range(STEP):
        sub = [(r[0] // STEP, r[1], r[2]) for r in rows if r[0] % STEP == k]
        tk = times[k::STEP]
        ps = gates.putts(sub, tk, forward=fwd)
        for p in ps:  # back to 240 fps frame numbers
            p["first240"], p["last240"] = p["first"] * STEP + k, p["last"] * STEP + k
        tests.append(ps)

    # reference from all frames, one per offset-0 putt
    byframe = {r[0]: r for r in rows}
    allrows = gates.drop_jumps(sorted(byframe.values()), gates.MAX_STEP_MM / STEP, gates.MAX_GAP * STEP)
    refs = []
    for p in tests[0]:
        f0, f1 = p["first240"] - STEP, p["last240"]
        run = [r for r in allrows if f0 <= r[0] <= f1]
        p0 = gates.rest_point(allrows, f0, times)
        if p0 is None or len(run) < 10:
            refs.append(None)
            continue
        tail_end = times[f1] + gates.TAIL_FRAMES / 60.0
        tail = [r for r in allrows if f1 < r[0] and times[r[0]] <= tail_end]
        refs.append(gates.measure(run, p0, times, tail=tail))

    scored, worst, fails = 0, 0.0, []
    for i, (p, ref) in enumerate(zip(tests[0], refs)):
        t0 = times[p["first240"]]
        if ref is None:
            print(f"putt {i + 1}: t {t0:6.2f} s  reference: no rest point seen")
            continue
        line = f"putt {i + 1}: t {t0:6.2f} s  rolled {ref['travel_mm']:.0f} mm  "
        if ref["dt"] is None:
            why = "stopped near 3'" if ref["stopped_near_last"] else "did not reach 3'"
            print(line + f"reference not timed ({why})")
            continue
        scored += 1
        line += f"ref 1'->3' {ref['dt']:.4f} s  v1 {ref['v1'] or float('nan'):.3f} m/s |"
        bad = False
        for k in range(STEP):
            m = [q for q in tests[k] if abs(times[q["first240"]] - t0) <= 0.1]
            if not m or m[0]["dt"] is None:
                line += f"  off{k}: not timed"; bad = True
                continue
            e = 100 * (m[0]["dt"] - ref["dt"]) / ref["dt"]
            worst = max(worst, abs(e)); bad |= abs(e) > a.limit_pct
            line += f"  off{k} {e:+.2f}%"
        if bad:
            fails.append(i + 1)
        print(line + ("  FAIL" if bad else ""))
    extra = [len(t) for t in tests]
    print(f"putts found per offset: {extra}")
    print(f"scored {scored} putts (need {a.need}); worst offset error {worst:.2f}% (rule {a.limit_pct}%); "
          f"failing putts: {fails or 'none'}")
    ok = scored >= a.need and not fails
    print("PASS" if ok else ("FAIL" if fails else "INCOMPLETE (too few putts)"))


if __name__ == "__main__":
    main()
