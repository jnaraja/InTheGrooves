"""Does the camera hold its picture still? (lab bench, offline)

Tracks four fixed patches at the ends of the mat (from the clip's saved mat area) against the first frame. If the
camera refocuses, zooms or reframes by itself, the mat grows, shrinks or slides in the picture.

    lab/.venv/bin/python -I lab/camstable.py data/clips/<clip>.mov

Test clip: mat in view, then hold something (the board) close to the camera, a quarter and half of the way up, for a
few seconds each, then take it away. Rule (set 2026-12-19 before any locked-settings clip): no confident sample with
the picture's size changed by more than 0.05%.
Found 2026-12-19 on clip 174759Z (OBSBOT, settings as delivered): mat 0.4-0.8% larger while the board was raised,
back near 0 when lowered; up to ~2-4% in samples where the board covered a patch (those are not trusted).
"""
import json
import os
import sys

import cv2
import numpy as np

LIMIT_PCT = 0.05
PATCH = (260, 60)


def patches(clip):
    r = json.load(open(os.path.splitext(clip)[0] + ".json"))["matRegion"]
    x0, y0, w, h = r["x"], r["y"], r["width"], r["height"]
    pw, ph = PATCH
    # centred on the mat's top and bottom borders, near each end
    return {"left top": (x0 + 50, y0 - ph // 2), "right top": (x0 + w - pw - 50, y0 - ph // 2),
            "left bottom": (x0 + 50, y0 + h - ph // 2), "right bottom": (x0 + w - pw - 50, y0 + h - ph // 2)}


def track(clip, every=30, min_response=0.2):
    P = patches(clip)
    win = cv2.createHanningWindow(PATCH, cv2.CV_64F)
    cap = cv2.VideoCapture(clip)
    ref, rows, i = None, [], 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        if i % every == 0:
            g = cv2.cvtColor(f, cv2.COLOR_BGR2GRAY).astype(np.float64)
            if ref is None:
                ref = g
            shifts, confident = {}, True
            for k, (x, y) in P.items():
                (dx, dy), resp = cv2.phaseCorrelate(ref[y:y + PATCH[1], x:x + PATCH[0]],
                                                    g[y:y + PATCH[1], x:x + PATCH[0]], win)
                shifts[k] = (dx, dy)
                confident &= resp >= min_response
            sep_x = P["right top"][0] - P["left top"][0]
            sep_y = P["left bottom"][1] - P["left top"][1]
            zx = ((shifts["right top"][0] - shifts["left top"][0]) + (shifts["right bottom"][0] - shifts["left bottom"][0])) / 2 / sep_x
            zy = ((shifts["left bottom"][1] - shifts["left top"][1]) + (shifts["right bottom"][1] - shifts["right top"][1])) / 2 / sep_y
            slide = np.mean([s for s in shifts.values()], axis=0)
            rows.append((i, 100 * zx, 100 * zy, slide[0], slide[1], confident))
        i += 1
    return rows


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    rows = track(sys.argv[1])
    ok = [r for r in rows if r[5]]
    if not ok:
        sys.exit("No confident samples: are the mat's ends visible?")
    zx = np.array([r[1] for r in ok])
    zy = np.array([r[2] for r in ok])
    sl = np.array([[r[3], r[4]] for r in ok])
    worst = np.maximum(np.abs(zx), np.abs(zy))
    print(f"{len(ok)} of {len(rows)} samples confident (patches uncovered)")
    print(f"size change x: median {np.median(zx):+.3f}%, max |{np.abs(zx).max():.3f}|%;  "
          f"y: median {np.median(zy):+.3f}%, max |{np.abs(zy).max():.3f}|%")
    print(f"slide: max |{np.abs(sl).max():.2f}| px")
    bad = [r for r, w in zip(ok, worst) if w > LIMIT_PCT]
    for r in bad[:10]:
        print(f"  at {r[0] / 60:6.1f} s: size {r[1]:+.2f}% x, {r[2]:+.2f}% y")
    print("PASS: picture size held within 0.05%" if not bad else
          f"FAIL: {len(bad)} samples changed size by more than {LIMIT_PCT}%")


if __name__ == "__main__":
    main()
