"""Swift steady frame times (frametiming-check) vs lab/frametiming.py. Milestone 6, 2026-12-20.

    lab/.venv/bin/python -I lab/frametiming_parity.py data/clips/*.frames.csv

Rules, set before the first run:
  full clip: Swift within 0.01 ms of Python for every frame.
  live: with 1 s (60 frames) of later frames and 20 s of history, within 0.3 ms of Python's full-clip time.
"""
import subprocess, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from frametiming import load_pts, steady_times

TOOL = "apps/GrooveLab/.build/release/frametiming-check"
worst_full = worst_live = 0.0
ok = True
for p in sys.argv[1:]:
    pts = load_pts(p)
    if len(pts) < 200:
        continue
    py, slots, _ = steady_times(pts)
    full = subprocess.run([TOOL, p], check=True, capture_output=True, text=True).stdout.split("\n")
    sw = np.array([float(l.split()[1]) for l in full if l])
    live = subprocess.run([TOOL, p, "--trail", "60", "--history", "20", "--every", "30"], check=True,
                          capture_output=True, text=True).stdout.split("\n")
    lv = np.array([[int(l.split()[0]), float(l.split()[1])] for l in live if l])
    d_full = np.abs(sw - py).max() * 1000
    d_live = np.abs(lv[:, 1] - py[lv[:, 0].astype(int)]).max() * 1000
    gaps = int(slots[-1] + 1 - len(slots))
    worst_full, worst_live = max(worst_full, d_full), max(worst_live, d_live)
    flag = "" if d_full <= 0.01 and d_live <= 0.3 else "  <-- over"
    ok &= not flag
    print(f"{os.path.basename(p)[:44]:44s} {len(pts):6d} frames, {gaps} missing slots: full {d_full:.4f} ms, live {d_live:.3f} ms{flag}")
print(f"worst: full {worst_full:.4f} ms (rule 0.01), live {worst_live:.3f} ms (rule 0.3) ->", "PASS" if ok else "FAIL")
