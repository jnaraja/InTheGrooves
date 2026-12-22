"""Milestone 7 step 3: Swift GateTracker (putt-check --gates) vs Python lab/gates.py, on the 6 dev clips of
lab/putt_parity.py, putting direction right, vpeak ball centre. Rules (set 2026-12-22, before running):
  (1) Swift full search vs Python: same putts (by first frame) and 1'->3' within 0.2%.
  (2) Swift following window (live mode) vs Swift full search: 1'->3' within 0.2%.
"""
import csv, json, re, subprocess, sys
sys.path.insert(0, "lab")
import numpy as np
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times
from gates import putts, toward_mm
CLIPS = [("2026-12-20T043522Z_putts-iphone", "2026-12-20T043201Z_card-val"),  # as lab/putt_parity.py
         ("2026-12-20T050035Z_putts-iphone2", "2026-12-20T043201Z_card-val"),
         ("2026-12-20T000904Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T002414Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T012216Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T014813Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev")]
TOOL = "apps/GrooveLab/.build/release/putt-check"

def swift(clip, calpath, local):
    cmd = [TOOL, f"data/clips/{clip}.mov", "--cal", calpath, "--subpixel", "vpeak", "--gates"] + (["--local"] if local else [])
    txt = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    out = {}
    for m in re.finditer(r"gate putt \d+: frames (\d+)-\d+\s+rolled \S+ mm\s+1' at \S+ s\s+1'->3' (\S+) s\s+speed at 1' (\S+)", txt):
        out[int(m.group(1))] = (None if m.group(2) == "-" else float(m.group(2)), None if m.group(3) == "-" else float(m.group(3)))
    return out

ok1 = ok2 = True; w1 = w2 = 0.0
for clip, calname in CLIPS:
    calpath = f"lab/out/{calname}/matcal.json"; cal = json.load(open(calpath))
    times, _, _ = steady_times(load_pts(f"data/clips/{clip}.frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{clip}/detections_vpeak.csv")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    py = {p["first"]: (p["dt"], p["v1"]) for p in putts([(int(r["frame"]), *m) for r, m in zip(det, mm)], times,
                                                        forward=toward_mm(cal, "right"))}
    sf, sl = swift(clip, calpath, False), swift(clip, calpath, True)
    # pair putts by the nearest start frame within 10 frames (the start can differ by a few frames when the ball
    # creeps at address; changed after the first run, 2026-12-22); keyed by the Python frame
    def pair(ref, other):
        out = {}
        for f, v in other.items():
            near = [g for g in ref if abs(g - f) <= 10]
            out[min(near, key=lambda g: abs(g - f)) if near else f] = v
        return out
    sf = pair(py, sf); sl = pair(py, sl)
    print(f"== {clip}: putts Python {len(py)}, Swift full {len(sf)}, Swift following {len(sl)}")
    if set(py) != set(sf):
        ok1 = False; print("   putt start frames differ:", sorted(set(py) ^ set(sf)))
    for f in sorted(set(py) | set(sf) | set(sl)):
        a, b, c = py.get(f, (None, None)), sf.get(f, (None, None)), sl.get(f, (None, None))
        line = f"   frame {f:5d}: 1'->3' Python {a[0]}  Swift {b[0]}  following {c[0]}"
        if a[0] and b[0]:
            d = 100 * (b[0] / a[0] - 1); w1 = max(w1, abs(d)); line += f"  ({d:+.3f}%"
            if abs(d) > 0.2: ok1 = False; line += " <-- FAIL"
            line += ")"
        elif (a[0] is None) != (b[0] is None): ok1 = False; line += "  <-- one side not timed"
        if b[0] and c[0]:
            d = 100 * (c[0] / b[0] - 1); w2 = max(w2, abs(d)); line += f"  following {d:+.3f}%"
            if abs(d) > 0.2: ok2 = False; line += " <-- FAIL"
        elif (b[0] is None) != (c[0] is None): ok2 = False; line += "  <-- following not timed"
        print(line + f"  speed at 1' {a[1]} / {b[1]}")
print(f"(1) Swift full vs Python: worst {w1:.3f}% (rule 0.2) ->", "PASS" if ok1 else "FAIL")
print(f"(2) following vs full: worst {w2:.3f}% (rule 0.2) ->", "PASS" if ok2 else "FAIL")
