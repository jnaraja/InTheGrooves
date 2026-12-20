"""Mat calibration from Swift AprilTag corners vs Python (OpenCV aruco) corners, same fit, same foot-line check.

    apps/GrooveLab/.build/release/tag-check --clip data/clips/<card clip>.mov --every 15 > lab/out/tag_check/<file>.txt
    lab/.venv/bin/python -I lab/cal_parity.py 2026-12-19T194923Z_card-val

Clips and output files are listed in the loop below (Milestone 6, 2026-12-20).
"""
import json, os, sys
sys.path.insert(0, "lab")
import numpy as np
import matcal
from matcal import fit, camera_over_mat, load_card, pixels_to_mat_mm
from matcal_check import check
from matmarks import clean_mat, find_marks

def stops_from_samples(samples, every=15, still_px=2.0, min_samples=6):
    """matcal.collect_stops' stop logic, on given (frame, {id: 4x2}) samples."""
    stops, run = [], samples[:1]
    def centre(s): return np.mean([v.mean(0) for v in s[1].values()], 0)
    def close(run):
        if len(run) >= min_samples:
            ids = sorted(run[0][1]); stack = np.stack([np.vstack([s[1][k] for k in ids]) for s in run])
            stops.append((run[len(run) // 2][0], ids, np.median(stack, axis=0)))
    for s in samples[1:]:
        if np.linalg.norm(centre(s) - centre(run[-1])) < still_px and s[0] - run[-1][0] == every: run.append(s)
        else: close(run); run = [s]
    close(run)
    return stops

_, card = load_card()
for clip, swfile, mat in [("2026-12-20T043201Z_card-val", "card_val_sw.txt", "2026-12-20T043522Z_putts-iphone"),
                          (sys.argv[1], "card_194923_sw.txt", sys.argv[1])]:
    path = f"data/clips/{clip}.mov"
    by = {}
    for line in open("lab/out/tag_check/" + swfile):
        p = line.split(); fr, i = int(p[0]), int(p[1])
        if i in card: by.setdefault(fr, {})[i] = np.array([[float(v) for v in q.split(",")] for q in p[2:6]])
    samples = sorted((fr, t) for fr, t in by.items() if len(t) == 4)
    sw_stops = stops_from_samples(samples)
    py_stops, size = matcal.collect_stops(path)
    r = json.load(open(f"data/clips/{mat}.json"))["matRegion"]
    marks, _ = find_marks(clean_mat(f"data/clips/{mat}.mov", n=60), (r["x"], r["y"], r["width"], r["height"]))
    lines = np.array([[m["x_mid"], m["y_mid"]] for m in marks])
    print(f"== {clip}: Python {len(py_stops)} stops, Swift {len(sw_stops)} stops")
    cals = {}
    for name, st in [("Python", py_stops), ("Swift", sw_stops)]:
        c = fit(st, size); c["camera_height_mm"], _, _ = camera_over_mat(st, c)
        cals[name] = c
        k = check(c, lines)
        print(f"  {name:6s}: k1 {c['k1']:+.4f} k2 {c['k2']:+.4f}  corner rms {c['rms_mm']:.3f} mm max {c['max_mm']:.3f}  "
              f"camera {c['camera_height_mm']:.0f} mm  foot gaps " + " ".join(f"{g:.1f}" for g in k["gaps_mm"]) +
              f"  span {k['span_mm']:.1f}/{k['span_nominal_mm']:.1f}")
    # same pixels through both calibrations: how far apart on the mat?
    w, h = size
    grid = np.array([[x, y] for x in np.linspace(150, w - 150, 12) for y in np.linspace(r["y"] + 20, r["y"] + r["height"] - 20, 4)])
    a = pixels_to_mat_mm(cals["Python"], grid); b = pixels_to_mat_mm(cals["Swift"], grid)
    a -= a.mean(0); b -= b.mean(0)
    print(f"  same pixels on the mat, Swift vs Python fit (after removing a common shift): max {np.linalg.norm(a - b, axis=1).max():.2f} mm")
