"""Ball position in millimetres on the mat (lab bench, offline). Milestone 4.

The mat calibration (lab/matcal.py) maps points ON the mat. A ball's middle is one radius above the mat, so the
camera, seen at an angle, puts it further out than its contact point: up to ~9 mm at the frame's ends at the
current mount. Correction by similar triangles, using the camera's height H and the mat point straight below it B:
the ray through the ball's middle meets the mat at Q (calibration); the contact point is B + (Q - B) * (H - r) / H.
Not corrected (small, ~0.2 mm at the ends): a sphere's outline centre sits slightly outward of its middle's image.

    lab/.venv/bin/python -I lab/ballmm.py lab/out/<ball clip>/segments.json --cal lab/out/<card clip>/matcal.json \
        [--clip data/clips/<ball clip>.mov]

With --clip, each rest's centre is refined from the ball's outline (lab/ballrefine.py, cone fit) before mapping;
rests without a trustworthy outline (cut by the picture's border, or not a ball) are reported and skipped.
"""
import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from matcal import pixels_to_mat_mm  # noqa: E402

BALL_RADIUS_MM = 42.67 / 2  # rules-of-golf minimum diameter, 1.680 in


def ball_on_mat_mm(cal, px, radius_mm=BALL_RADIUS_MM):
    """Ball image centres (pixels, Nx2) -> contact points on the mat (mm, in the calibration's frame)."""
    q = pixels_to_mat_mm(cal, np.asarray(px, np.float64).reshape(-1, 2))
    b = np.array(cal["below_camera_mm"])
    h = cal["camera_height_mm"]
    return b + (q - b) * (h - radius_mm) / h


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("segments")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--clip")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    segs = json.load(open(a.segments))["segments"]
    if a.clip:
        from ballrefine import refine_rest
        kept = []
        for i, s in enumerate(segs):
            r = refine_rest(a.clip, s, cal=cal)
            if r is None:
                print(f"  rest {i} ({s['x']:.0f},{s['y']:.0f}) px: no trustworthy outline, skipped")
                continue
            kept.append(dict(s, x=r["x"], y=r["y"], diameter=r["diameter"], rest=i))
        segs = kept
    px = np.array([[s["x"], s["y"]] for s in segs])
    mm = ball_on_mat_mm(cal, px)
    raw = pixels_to_mat_mm(cal, px)
    print(" rest  time s        pixel          mat mm (contact)   height fix mm")
    for k, (s, m, r) in enumerate(zip(segs, mm, raw)):
        i = s.get("rest", k)
        print(f"  {i:2d}  {s['start_s']:5.1f}-{s['end_s']:5.1f}  ({s['x']:6.1f},{s['y']:6.1f})  "
              f"({m[0]:7.1f},{m[1]:7.1f})   {np.linalg.norm(r - m):4.1f}")


if __name__ == "__main__":
    main()
