"""Check ball positions in mm against the mat's painted foot lines (Milestone 4), for a ball_lines clip.

    lab/.venv/bin/python -I lab/ballmm_check.py data/clips/<ball clip>.mov --cal lab/out/<card clip>/matcal.json

Needs lab/run_ballfinder.py run on the clip first (segments.json). Each rest is refined from its outline
(lab/ballrefine.py) and mapped to its contact point (lab/ballmm.py). Foot lines come from the clip's own median
picture (lab/matmarks.py); each line is the line through its top and bottom tick, mapped onto the mat (no height
correction: the paint is on the mat). The mat has no centre line, so only the along-mat distance is checked.

Rules (set 2026-12-19 before the dev baseline; spacing form for edge rests set before the validation run):
  - every rest's along-mat offset from its nearest foot line: within 4 mm
  - neighbouring foot lines, same edge (top or bottom; repeats averaged): rest spacing 304.8 +/- 5 mm
Reported: repeat placements at the same spot (scatter of hand placement).
"""
import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ballmm import ball_on_mat_mm  # noqa: E402
from ballrefine import refine_rest  # noqa: E402
from matcal import pixels_to_mat_mm  # noqa: E402
from matmarks import clean_mat, find_marks  # noqa: E402

OFFSET_TOL = 4.0
FOOT = 304.8
SPACING_TOL = 5.0
NAMES = ["9'", "8'", "7'", "6'", "5'"]  # left to right in the current mount


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--out", default="lab/out")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    name = os.path.splitext(os.path.basename(a.clip))[0]
    segs = json.load(open(os.path.join(a.out, name, "segments.json")))["segments"]
    r = json.load(open(os.path.splitext(a.clip)[0] + ".json"))["matRegion"]
    marks, _ = find_marks(clean_mat(a.clip, n=60), (r["x"], r["y"], r["width"], r["height"]))
    print("foot lines x px:", [round(m["x_mid"], 1) for m in marks])
    lines = [pixels_to_mat_mm(cal, np.array([m["top"], m["bottom"]], float)) for m in marks]
    along = lines[-1].mean(0) - lines[0].mean(0)
    along /= np.linalg.norm(along)
    across = np.array([-along[1], along[0]])
    mat_mid = np.mean([ln.mean(0) for ln in lines], axis=0)
    rows = []
    print(" rest   pixel            line  edge    offset mm  ")
    for i, s in enumerate(segs):
        rr = refine_rest(a.clip, s, cal=cal)
        if rr is None:
            print(f"  {i:2d}  ({s['x']:6.1f},{s['y']:6.1f})  no trustworthy outline: skipped")
            continue
        p = ball_on_mat_mm(cal, [[rr["x"], rr["y"]]])[0]
        offs = []
        for ln in lines:
            u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0])
            n = np.array([u[1], -u[0]])
            n *= np.sign(n @ along)
            offs.append(float((p - ln[0]) @ n))
        k = int(np.argmin(np.abs(offs)))
        c = float((p - mat_mid) @ across)
        edge = "mid" if abs(c) < 60 else ("A" if c < 0 else "B")
        ok = abs(offs[k]) <= OFFSET_TOL
        rows.append(dict(rest=i, line=k, edge=edge, p=p, off=offs[k], ok=ok))
        print(f"  {i:2d}  ({rr['x']:6.1f},{rr['y']:6.1f})  {NAMES[k]:3s}   {edge:3s}   {offs[k]:+6.1f}  "
              f"{'' if ok else '<- over ' + str(OFFSET_TOL)}")
    n_ok = sum(r["ok"] for r in rows)
    print(f"offset rule (within {OFFSET_TOL} mm): {n_ok} of {len(rows)} ->", "PASS" if n_ok == len(rows) else "FAIL")

    groups = {}
    for r in rows:
        groups.setdefault((r["line"], r["edge"]), []).append(r)
    reps = [(k, g) for k, g in groups.items() if len(g) > 1]
    if reps:
        print("repeat placements (same line and edge): spread along the mat, mm")
        for (k, e), g in sorted(reps):
            o = [r["off"] for r in g]
            print(f"   {NAMES[k]} {e}: {len(g)} placements, offsets {' '.join(f'{v:+.1f}' for v in o)}, "
                  f"spread {max(o) - min(o):.1f}")
    spacing_ok = True
    print(f"spacing, neighbouring lines on the same edge (rule {FOOT} +/- {SPACING_TOL}):")
    for e in sorted({r["edge"] for r in rows}):
        for k in range(len(lines) - 1):
            if (k, e) in groups and (k + 1, e) in groups:
                p0 = np.mean([r["p"] for r in groups[(k, e)]], axis=0)
                p1 = np.mean([r["p"] for r in groups[(k + 1, e)]], axis=0)
                d = float(np.linalg.norm(p1 - p0))
                ok = abs(d - FOOT) <= SPACING_TOL
                spacing_ok &= ok
                print(f"   {e:3s} {NAMES[k]}->{NAMES[k + 1]}: {d:6.1f} mm  {'' if ok else 'FAIL'}")
    print("spacing rule ->", "PASS" if spacing_ok else "FAIL")


if __name__ == "__main__":
    main()
