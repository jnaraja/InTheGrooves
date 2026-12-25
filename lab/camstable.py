"""Does the camera hold its picture still? (lab bench, offline)

Tracks four fixed patches in the corners of the picture (floor and rug around the mat) against the first frame.
If the camera refocuses, zooms or reframes by itself, everything grows, shrinks or slides together: a zoom changes
width and height by the same amount. Samples where width and height disagree by more than 0.05% are not a zoom
(something in a patch moved: a person, a shadow) and are counted apart.
Revised 2026-12-19 after clip 182534Z: the first version tracked the mat's own edges, and kneeling on the mat
moved them (height -0.2% while width +0.1%). Re-run on all clips after the change (see CHANGELOG).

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


def patches(clip, size=(1920, 1080), margin=30):
    w, h = size
    pw, ph = PATCH
    return {"left top": (margin, margin), "right top": (w - pw - margin, margin),
            "left bottom": (margin, h - ph - margin), "right bottom": (w - pw - margin, h - ph - margin)}


def track(clip, every=30, min_response=0.3):
    cap = cv2.VideoCapture(clip)
    P = patches(clip, (int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))))
    win = cv2.createHanningWindow(PATCH, cv2.CV_64F)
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
    fps = cv2.VideoCapture(sys.argv[1]).get(cv2.CAP_PROP_FPS) or 60.0
    ok = [r for r in rows if r[5]]
    if not ok:
        sys.exit("No confident samples: are the picture's corners covered?")
    zoomlike = [r for r in ok if abs(r[1] - r[2]) <= LIMIT_PCT]
    odd = [r for r in ok if abs(r[1] - r[2]) > LIMIT_PCT]
    z = np.array([(r[1] + r[2]) / 2 for r in zoomlike]) if zoomlike else np.zeros(0)
    sl = np.array([[r[3], r[4]] for r in ok])
    print(f"{len(ok)} of {len(rows)} samples confident; {len(zoomlike)} zoom-like (width and height agree), "
          f"{len(odd)} not (something moved in a patch)")
    if len(z):
        print(f"zoom-like size change: median {np.median(z):+.3f}%, max |{np.abs(z).max():.3f}|%")
    print(f"slide: max |{np.abs(sl).max():.2f}| px")
    bad = [r for r in zoomlike if abs((r[1] + r[2]) / 2) > LIMIT_PCT]
    for r in bad[:10]:
        print(f"  at {r[0] / fps:6.1f} s: size {r[1]:+.2f}% x, {r[2]:+.2f}% y")
    print("PASS: picture size held within 0.05%" if not bad else
          f"FAIL: {len(bad)} samples changed size by more than {LIMIT_PCT}%")


if __name__ == "__main__":
    main()
