"""Card-stop consistency: an independent, real-footage check of the card fit and a lens profile (lab bench).

The card is slid along the mat and left still at several spots (a "card" clip). From each stop, the mat's painted
foot lines (found by lab/matmarks.py in a clean view of the mat) are mapped into millimetres. The marks don't move,
so every stop should give the same spacings; how much they change from stop to stop is the error. No tape measure
needed. The spacings' mean is also printed against the nominal 304.8 mm (1 ft), which is NOT measured.

    lab/.venv/bin/python -I lab/cardstops.py <card clip.mov> --mat <clip with a clear mat view .mov> \
        [--roi x,y,w,h] [--profile calibration/profiles/<name>.json]

The mat clip must be from the same mount (a board or ball clip recorded just before works: moving things drop out
of the median). --roi defaults to the mat area saved with the mat clip.
"""
import argparse
import json
import os
import sys

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cardcal import detect_tags, fit_card, load_card, pixels_to_card_mm  # noqa: E402
from matmarks import clean_mat, find_marks  # noqa: E402


def card_stops(clip, every=15, still_px=2.0, min_samples=6):
    """Frames where the card sat still: the middle sample of each run of >= min_samples looks whose card centre
    moved under still_px. Returns [(frame, centre, gray)]."""
    _, card = load_card()
    cap = cv2.VideoCapture(clip)
    samples, i = [], 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        if i % every == 0:
            g = cv2.cvtColor(f, cv2.COLOR_BGR2GRAY)
            tags = {k: v for k, v in detect_tags(g).items() if k in card}
            if len(tags) == 4:
                samples.append((i, np.mean([v.mean(0) for v in tags.values()], 0), g))
        i += 1
    stops, run = [], samples[:1]
    for s in samples[1:]:
        if np.linalg.norm(s[1] - run[-1][1]) < still_px and s[0] - run[-1][0] == every:
            run.append(s)
        else:
            if len(run) >= min_samples:
                stops.append(run[len(run) // 2])
            run = [s]
    if len(run) >= min_samples:
        stops.append(run[len(run) // 2])
    return stops


def spacings(stops, lines_px, lens=None):
    _, card = load_card()
    rows = []
    for _, _, g in stops:
        fit = fit_card(g, card, lens=lens)
        mm = pixels_to_card_mm(fit.H, lines_px, lens)
        rows.append(np.linalg.norm(np.diff(mm, axis=0), axis=1))
    return np.array(rows)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--mat", required=True)
    ap.add_argument("--roi")
    ap.add_argument("--profile")
    a = ap.parse_args()
    if a.roi:
        roi = tuple(int(v) for v in a.roi.split(","))
    else:
        r = json.load(open(os.path.splitext(a.mat)[0] + ".json"))["matRegion"]
        roi = (r["x"], r["y"], r["width"], r["height"])
    marks, _ = find_marks(clean_mat(a.mat, n=60), roi)
    lines = np.array([[m["x_mid"], m["y_mid"]] for m in marks])
    print(f"{len(lines)} foot lines at x = {np.round(lines[:, 0], 1).tolist()} px")
    stops = card_stops(a.clip)
    print(f"{len(stops)} card stops, card centre x = {[int(s[1][0]) for s in stops]}")
    lens = None
    if a.profile:
        import lenscal
        lens = lenscal.load_profile(a.profile)
    for name, L in (("no lens profile", None), ("lens profile", lens)) if lens is not None else (("no lens profile", None),):
        T = spacings(stops, lines, L)
        print(f"\n{name}: spacing mm between neighbouring lines, per stop")
        for (fr, c, _), row in zip(stops, T):
            print(f"  card at x {c[0]:6.0f}: " + "  ".join(f"{v:6.1f}" for v in row))
        print(f"  change across stops (max-min) per gap: " + "  ".join(f"{v:6.1f}" for v in np.ptp(T, 0)))
        print(f"  all gaps: mean {T.mean():.1f} mm (nominal 304.8, not measured), sd {T.std():.1f} mm")


if __name__ == "__main__":
    main()
