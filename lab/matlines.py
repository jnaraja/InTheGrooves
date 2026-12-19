"""Straightness of the mat's two long painted lines (lab bench, offline). An independent check of a lens profile:
the lines are straight on the mat, so after a correct undistortion they must be straight in the picture too.

    lab/.venv/bin/python -I lab/matlines.py <clip.mov> [--profile calibration/profiles/<name>.json]

Traces each line's centre (top-hat, sub-pixel centroid) every 8 px across the picture, skips the foot-mark
crossings and paint gaps, fits a straight line and reports how far the trace strays from it.
Assumes the painted lines are themselves straight to well under a pixel (about 0.7 mm here): not measured.
"""
import argparse
import os
import sys

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from matmarks import clean_mat  # noqa: E402


def trace_lines(gray, step=8, search=40):
    """Returns two arrays of (x, y) points, upper and lower long line. Finds each line's rough row from the
    left and right thirds, then follows it column by column."""
    th = cv2.morphologyEx(gray.astype(np.float32), cv2.MORPH_TOPHAT,
                          cv2.getStructuringElement(cv2.MORPH_RECT, (1, 25)))
    w = gray.shape[1]
    lines = []
    # strongest two horizontal ridges in the middle third, at least 100 px apart
    mid = th[:, w // 3: 2 * w // 3].mean(1)
    order = np.argsort(mid)[::-1]
    rows = [int(order[0])]
    rows.append(int(next(r for r in order if abs(r - rows[0]) > 100)))
    for r0 in sorted(rows):
        pts = []
        prev = r0
        for x in range(step, w - step, step):
            lo, hi = max(0, prev - search // 2), min(gray.shape[0], prev + search // 2)
            col = th[lo:hi, x]
            k = int(np.argmax(col))
            if col[k] < 0.5 * th[r0 - 3:r0 + 4, w // 3: 2 * w // 3].max(0).mean():
                continue  # paint gap
            a, b = max(0, k - 4), min(len(col), k + 5)
            wts = np.clip(col[a:b] - np.median(col), 0, None)
            if wts.sum() <= 0:
                continue
            y = lo + a + float((wts * np.arange(b - a)).sum() / wts.sum())
            # a foot-mark crossing makes the column bright over a long run: skip it
            if (col > 0.5 * col[k]).sum() > 14:
                continue
            pts.append((x, y))
            prev = int(round(y))
        lines.append(np.array(pts))
    return lines


def straightness(pts):
    """Fit y = a x + b; returns (rms px, peak-to-peak px, bow px). Bow = the quadratic term's sag over the span."""
    x, y = pts[:, 0], pts[:, 1]
    r = y - np.polyval(np.polyfit(x, y, 1), x)
    q = np.polyfit(x, y, 2)
    span = x.max() - x.min()
    bow = q[0] * (span / 2) ** 2
    return float(np.sqrt(np.mean(r ** 2))), float(np.ptp(r)), float(bow)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clip")
    ap.add_argument("--profile")
    a = ap.parse_args()
    g = clean_mat(a.clip, n=60)
    lines = trace_lines(g)
    lens = None
    if a.profile:
        import lenscal
        lens = lenscal.load_profile(a.profile)
    for name, pts in zip(("upper", "lower"), lines):
        raw = straightness(pts)
        msg = f"{name} line: {len(pts)} points, x {pts[:, 0].min():.0f}-{pts[:, 0].max():.0f}, y ~{pts[:, 1].mean():.0f}; " \
              f"raw rms {raw[0]:.2f} px, bow {raw[2]:+.2f} px"
        if lens is not None:
            import lenscal
            u = straightness(lenscal.undistort_px(lens, pts))
            msg += f" | undistorted rms {u[0]:.2f} px, bow {u[2]:+.2f} px"
        print(msg)


if __name__ == "__main__":
    main()
