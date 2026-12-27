"""Speed validation (rules A and B in CHANGELOG, set 2026-12-26 before the session): the phone's live speeds at 1 ft
and 3 ft vs the 240 fps short-window truth (lab/speed1_eval.py: quadratic over +/-0.04 s at the gate) on the
phone's own recording. Putts matched by the 1 ft crossing time (both on the camera's clock).

    lab/.venv/bin/python -I lab/speed_val.py <clip.mov> --cal <matcal.json> --log <gates.csv> [--toward right]

(A) speed at 1 ft within 3%, >= 8 putts of which >= 5 above 1.2 m/s. (B) speed at 3 ft within 2%, >= 8 putts.
"""
import argparse, csv, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np

import gates
import speed1_eval as se
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--log", required=True)
    ap.add_argument("--det", default="detections_vpeak.csv")
    ap.add_argument("--toward", choices=["right", "left"], default="right")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    base = os.path.splitext(a.clip)[0]
    times, _, _ = steady_times(load_pts(base + ".frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{os.path.basename(base)}/{a.det}")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    allrows = gates.drop_jumps(sorted(rows), gates.MAX_STEP_MM / 4, gates.MAX_GAP * 4)
    truth = []
    for p in gates.putts(allrows, times, forward=gates.toward_mm(cal, a.toward)):
        run = [r for r in allrows if p["first"] <= r[0] <= p["last"]]
        p0 = np.array(p["start_mm"])
        v1, tc, _ = se.short_speed(run, p0, times, gates.GATES_MM[0])
        v3, _, _ = se.short_speed(run, p0, times, gates.GATES_MM[1])
        if v1 is not None:
            truth.append((tc, v1, v3))
    live = [r for r in csv.DictReader(open(a.log)) if r["cross_1ft_s"]]
    e1, e3, fast = [], [], 0
    for r in live:
        c = float(r["cross_1ft_s"])
        m = [t for t in truth if abs(t[0] - c) <= 0.05]
        lv1 = float(r["speed_at_1ft_mps"]) if r["speed_at_1ft_mps"] else None
        lv3 = float(r["speed_at_3ft_mps"]) if r.get("speed_at_3ft_mps") else None
        if not m:
            print(f"{r['wall_time']}  live v1 {lv1}  no 240 fps putt at this time (not a putt in the recording?)")
            continue
        tc, v1, v3 = m[0]
        line = f"{r['wall_time']}  v1 live {lv1 or 0:.3f} truth {v1:.3f}"
        if lv1 is not None:
            e = 100 * (lv1 / v1 - 1); e1.append(e); fast += v1 > 1.2
            line += f" {e:+.2f}%{'' if abs(e) <= 3 else ' FAIL'}"
        if lv3 is not None and v3 is not None:
            e = 100 * (lv3 / v3 - 1); e3.append(e)
            line += f"   v3 live {lv3:.3f} truth {v3:.3f} {e:+.2f}%{'' if abs(e) <= 2 else ' FAIL'}"
        print(line)
    okA = len(e1) >= 8 and fast >= 5 and all(abs(e) <= 3 for e in e1)
    okB = len(e3) >= 8 and all(abs(e) <= 2 for e in e3)
    badA, badB = any(abs(e) > 3 for e in e1), any(abs(e) > 2 for e in e3)
    print(f"(A) 1 ft: {len(e1)} putts ({fast} above 1.2 m/s), worst {max(map(abs, e1), default=0):.2f}% (rule 3%): "
          + ("PASS" if okA else "FAIL" if badA else "INCOMPLETE"))
    print(f"(B) 3 ft: {len(e3)} putts, worst {max(map(abs, e3), default=0):.2f}% (rule 2%): "
          + ("PASS" if okB else "FAIL" if badB else "INCOMPLETE"))


if __name__ == "__main__":
    main()
