"""Validate a mat-wide calibration (lab/matcal.py) on the mat's painted foot lines, which the fit never sees.

    lab/.venv/bin/python -I lab/matcal_check.py lab/out/<card clip>/matcal.json --mat <clip with a clear mat .mov> \
        [--roi x,y,w,h]

Rules, set before the first real run (2026-12-19):
  - every gap between neighbouring visible foot lines: 304.8 +/- 3 mm
  - the whole visible span (first to last line): within 3 mm of 304.8 x (number of gaps)
Nominal spacing 1 ft is the mat's printing; Jonathan's tape check of 9' to 5' read as expected (~0.5 mm reading,
exact values not recorded). Lines outside the card stops' reach are flagged: the fit there is an extrapolation.
"""
import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from matcal import pixels_to_mat_mm  # noqa: E402
from matmarks import clean_mat, find_marks  # noqa: E402

FOOT = 304.8
GAP_TOL = 3.0
SPAN_TOL = 3.0


def check(cal, lines_px):
    mm = pixels_to_mat_mm(cal, lines_px)
    gaps = np.linalg.norm(np.diff(mm, axis=0), axis=1)
    span = float(np.linalg.norm(mm[-1] - mm[0]))
    nominal = FOOT * len(gaps)
    return {"gaps_mm": gaps.tolist(), "span_mm": span, "span_nominal_mm": nominal,
            "gaps_pass": bool(np.all(np.abs(gaps - FOOT) <= GAP_TOL)),
            "span_pass": bool(abs(span - nominal) <= SPAN_TOL)}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cal")
    ap.add_argument("--mat", required=True)
    ap.add_argument("--roi")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    if a.roi:
        roi = tuple(int(v) for v in a.roi.split(","))
    else:
        r = json.load(open(os.path.splitext(a.mat)[0] + ".json"))["matRegion"]
        roi = (r["x"], r["y"], r["width"], r["height"])
    marks, _ = find_marks(clean_mat(a.mat, n=60), roi)
    lines = np.array([[m["x_mid"], m["y_mid"]] for m in marks])
    print(f"{len(lines)} foot lines at x = {np.round(lines[:, 0], 1).tolist()} px")
    reach = cal.get("stop_px_range")
    if reach:
        out = [round(x, 1) for x in lines[:, 0] if not reach[0] <= x <= reach[1]]
        print(f"card stops reached x {reach[0]:.0f}-{reach[1]:.0f} px" + (f"; lines outside (extrapolated): {out}"
                                                                         if out else ""))
    r = check(cal, lines)
    print("gaps mm:", "  ".join(f"{g:.1f}" for g in r["gaps_mm"]),
          f"(rule 304.8 +/- {GAP_TOL}) ->", "PASS" if r["gaps_pass"] else "FAIL")
    print(f"span {r['span_mm']:.1f} mm vs {r['span_nominal_mm']:.1f} (rule +/- {SPAN_TOL}) ->",
          "PASS" if r["span_pass"] else "FAIL")


if __name__ == "__main__":
    main()
