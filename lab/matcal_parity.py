"""Swift mat calibration (GrooveCore MatCalibration via matcal-swift) vs lab/matcal.py. Milestone 6, 2026-12-20.

    lab/.venv/bin/python -I lab/matcal_parity.py <card clip name> [...] [--f-px F] [--stops-grid]

--f-px: focal length in pixels for both fits (default: matcal's, 1640 at 1080p). --stops-grid: grid points over the
card stops' pixel extent instead of the OBSBOT mat strip (y 250-700), for other mounts (Milestone 9, 2026-12-24).

Rules, set before the first run:
  (a) same stops (Python's) into both fits: grid points across the mat map within 0.1 mm; camera height and the
      point below the camera within 1 mm.
  (b) full Swift chain (Swift tags -> Swift stops -> Swift fit) vs Python's whole chain: grid points within 1 mm.
"""
import json, os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import matcal

TOOL = "apps/GrooveLab/.build/release/matcal-swift"
OUT = "lab/out/matcal_parity"
os.makedirs(OUT, exist_ok=True)
ok_all = True
argv = sys.argv[1:]
F = None
if "--f-px" in argv:
    i = argv.index("--f-px"); F = float(argv[i + 1]); del argv[i:i + 2]
stops_grid = "--stops-grid" in argv
argv = [a for a in argv if a != "--stops-grid"]
fx = [] if F is None else ["--f-px", str(F)]
for name in argv:
    clip = f"data/clips/{name}.mov"
    stops, size = matcal.collect_stops(clip)
    py = matcal.fit(stops, size) if F is None else matcal.fit(stops, size, f_px=F)
    py["camera_height_mm"], py["below_camera_mm"], py["below_camera_px"] = matcal.camera_over_mat(stops, py)
    sj = os.path.join(OUT, f"{name}_stops.json")
    json.dump({"size": list(size), "stops": [{"frame": int(f), "ids": [int(i) for i in ids], "px": px.tolist()}
                                             for f, ids, px in stops]}, open(sj, "w"))
    a_out, b_out = os.path.join(OUT, f"{name}_swift_a.json"), os.path.join(OUT, f"{name}_swift_b.json")
    subprocess.run([TOOL, "--stops", sj, "--out", a_out] + fx, check=True, capture_output=True)
    subprocess.run([TOOL, "--clip", clip, "--out", b_out] + fx, check=True, capture_output=True)
    sa, sb = json.load(open(a_out)), json.load(open(b_out))
    w, h = size
    if stops_grid:
        allpx = np.concatenate([px for _, _, px in stops])
        (x0, y0), (x1, y1) = allpx.min(0), allpx.max(0)
        grid = np.array([[x, y] for x in np.linspace(x0, x1, 15) for y in np.linspace(y0, y1, 6)])
    else:
        grid = np.array([[x, y] for x in np.linspace(60, w - 60, 15) for y in np.linspace(250, 700, 6)])
    P = matcal.pixels_to_mat_mm(py, grid)
    A = matcal.pixels_to_mat_mm(sa, grid)
    B = matcal.pixels_to_mat_mm(sb, grid)
    da = np.linalg.norm(A - P, axis=1).max()
    dh = abs(sa["camera_height_mm"] - py["camera_height_mm"])
    dbelow = np.linalg.norm(np.array(sa["below_camera_mm"]) - np.array(py["below_camera_mm"]))
    db = np.linalg.norm(B - P, axis=1).max()
    db_shift = np.linalg.norm((B - B.mean(0)) - (P - P.mean(0)), axis=1).max()
    pa = da <= 0.1 and dh <= 1 and dbelow <= 1
    pb = db <= 1.0
    ok_all &= pa and pb
    print(f"== {name}: {len(stops)} Python stops, Swift chain {sb['stops']} stops")
    print(f"  Python: k1 {py['k1']:+.5f} k2 {py['k2']:+.5f} rms {py['rms_mm']:.4f} camera {py['camera_height_mm']:.1f} mm below {np.round(py['below_camera_mm'], 1)}")
    print(f"  Swift a: k1 {sa['k1']:+.5f} k2 {sa['k2']:+.5f} rms {sa['rms_mm']:.4f} camera {sa['camera_height_mm']:.1f} mm below {np.round(sa['below_camera_mm'], 1)}")
    print(f"  Swift b: k1 {sb['k1']:+.5f} k2 {sb['k2']:+.5f} rms {sb['rms_mm']:.4f} camera {sb['camera_height_mm']:.1f} mm below {np.round(sb['below_camera_mm'], 1)}")
    print(f"  (a) same stops: grid max {da:.4f} mm (rule 0.1), camera height {dh:.2f} mm, below point {dbelow:.2f} mm (rule 1) -> {'PASS' if pa else 'FAIL'}")
    print(f"  (b) full Swift chain: grid max {db:.3f} mm (rule 1.0) -> {'PASS' if pb else 'FAIL'}  [shape only, common shift removed: {db_shift:.3f} mm]")
print("ALL PASS" if ok_all else "NOT ALL PASS")
