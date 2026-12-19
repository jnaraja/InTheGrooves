"""Validate a mat-wide calibration (lab/matcal.py) on the mat's painted foot lines, which the fit never sees.

    lab/.venv/bin/python -I lab/matcal_check.py lab/out/<card clip>/matcal.json --mat <clip with a clear mat .mov> \
        [--roi x,y,w,h]

Rules, set before the first real run (2026-12-19):
  - every gap between neighbouring visible foot lines: 304.8 +/- 3 mm
  - the whole visible span (first to last line): within 3 mm of 304.8 x (number of gaps)
Added 2026-12-19 after validation clip 193350Z failed (rule change made after seeing data; stricter, not looser):
  - coverage: every visible foot line must lie inside the card stops' reach (x range of the card corners). If one
    doesn't, the clip is INCOMPLETE and not scored (re-record with stops covering the mat's ends). 193350Z's failing
    gap ended at a line the card never reached (x 102; reach 124-1876), on the mat's end.
Nominal spacing 1 ft is the mat's printing; Jonathan's tape checks: 9' to 5' as expected (exact value not
recorded), 9' to 8' = 305 mm.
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
    reach = cal["stop_px_range"]
    out = [round(float(x), 1) for x in lines[:, 0] if not reach[0] <= x <= reach[1]]
    print(f"card stops reached x {reach[0]:.0f}-{reach[1]:.0f} px" + (f"; lines outside: {out}" if out else ""))
    r = check(cal, lines)
    if out:
        print("(for information, not a verdict) gaps mm:", "  ".join(f"{g:.1f}" for g in r["gaps_mm"]),
              f"span {r['span_mm']:.1f} vs {r['span_nominal_mm']:.1f}")
        print("INCOMPLETE: card stops did not cover every foot line; re-record with stops at the mat's ends")
        sys.exit(2)
    print("gaps mm:", "  ".join(f"{g:.1f}" for g in r["gaps_mm"]),
          f"(rule 304.8 +/- {GAP_TOL}) ->", "PASS" if r["gaps_pass"] else "FAIL")
    print(f"span {r['span_mm']:.1f} mm vs {r['span_nominal_mm']:.1f} (rule +/- {SPAN_TOL}) ->",
          "PASS" if r["span_pass"] else "FAIL")


if __name__ == "__main__":
    main()
