"""Scores ball-finder rest segments against a hand-made expected file.

    lab/.venv/bin/python -I lab/score_ballfinder.py lab/expected/<clip>.json lab/out/<clip>/segments.json

A spot is FOUND when a segment lies within position_tolerance_px of it and overlaps its still period.
Coverage = time the matching segments cover inside the still period / length of the period.
A FALSE rest is a segment that matches no spot.
"""
import json
import math
import sys

exp = json.load(open(sys.argv[1]))
got = json.load(open(sys.argv[2]))["segments"]
tol = exp["position_tolerance_px"]
used = set()
found = 0
cov_total = 0.0
for i, s in enumerate(exp["spots"]):
    period = s["to_s"] - s["from_s"]
    covered, best_err = 0.0, None
    for j, g in enumerate(got):
        err = math.hypot(g["x"] - s["x"], g["y"] - s["y"])
        overlap = min(g["end_s"], s["to_s"]) - max(g["start_s"], s["from_s"])
        if err <= tol and overlap > 0:
            used.add(j)
            covered += overlap
            best_err = err if best_err is None else min(best_err, err)
    cov = min(1.0, covered / period)
    cov_total += cov
    found += best_err is not None
    print(f"spot {i + 1} ({s['where']}): " +
          (f"FOUND, position off by {best_err:.0f} px, coverage {100 * cov:.0f}%" if best_err is not None else "MISSED"))
false = [g for j, g in enumerate(got) if j not in used]
for g in false:
    print(f"FALSE rest: {g['start_s']:.2f}-{g['end_s']:.2f} s at ({g['x']:.0f}, {g['y']:.0f})")
n = len(exp["spots"])
print(f"Score: {found} of {n} spots found, mean coverage {100 * cov_total / n:.0f}%, {len(false)} false rests")
