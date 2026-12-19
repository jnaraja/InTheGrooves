"""Steady frame times from wobbly capture timestamps (lab bench, offline).

Finding (2026-12-19, all five OBSBOT 1080p60 clips): the timestamps macOS gives each frame are late, never early.
About half sit within 0.2 ms of a steady beat, none is more than 0.3 ms early, and ~10% are 3-9.4 ms late. The
lateness follows the frame's arrival over USB (correlation 0.70-0.90) and bunches on an exact 5.000 Hz rhythm of
the Mac's clock, while the beat itself is steady (16.644 ms, same to 0.001 ms in every 5 s window). So the wobble
is delivery, not the shutter. Best estimate of when frame k was taken: its slot on a locally fitted steady beat.

Assumption, NOT measured: the camera's shutter itself runs on that steady beat. Only a filmed event of known
timing (the "known speed" test) can confirm it.

Usage: python lab/frametiming.py data/clips/<clip>.frames.csv [...]
"""
import csv
import sys

import numpy as np


def load_pts(csv_path):
    """Camera timestamps (s) of the frames that were written, in order."""
    with open(csv_path, newline="") as fh:
        rows = [r for r in csv.DictReader(fh) if r.get("written", "1") == "1"]
    return np.array([float(r["pts_s"]) for r in rows])


def _running_median(x, half):
    padded = np.pad(x, half, mode="edge")
    windows = np.lib.stride_tricks.sliding_window_view(padded, 2 * half + 1)
    return np.median(windows, axis=1)


def assign_slots(pts, half=10):
    """Whole-number beat slot of each frame, so a missed frame leaves a gap instead of shifting the rest.

    A missed frame shifts every later timestamp by a whole period; a late delivery moves one frame only. So the
    gaps are read from jumps in a running median (21 frames) of time minus frame number x period, which a few
    late frames cannot move. Looking at one step alone fails: an 8 ms late frame makes a 25 ms step.
    """
    pts = np.asarray(pts, float)
    n = len(pts)
    if n < 3:
        return np.arange(n), float(np.diff(pts).mean()) if n == 2 else 1.0
    period = float(np.median(np.diff(pts)))
    r = pts - pts[0] - period * np.arange(n)
    jumps = np.diff(_running_median(r, half))
    # the median spreads one jump over nearby steps (e.g. 0.3 + 1.5 for 2 missed frames): group those within a
    # window of each other and size each group from the frames on either side. Where the gap sits is decided by
    # fit, not by the biggest step: a late frame next to a gap splits it into two near-equal steps (25.5, 25.1 ms).
    extra = np.zeros(n - 1, int)
    hot = np.where(jumps > 0.1 * period)[0]
    groups = np.split(hot, np.where(np.diff(hot) > half)[0] + 1) if len(hot) else []
    for g in groups:
        before = r[max(0, g[0] - half): g[0] + 1]
        after = r[g[-1] + 1: g[-1] + 2 + half]
        size = int(round((np.median(after) - np.median(before)) / period)) if len(after) else 0
        if size <= 0:
            continue
        w0, w1 = max(0, g[0] - half), min(n, g[-1] + 2 + half)  # frames judged
        idx = np.arange(w0, w1)
        best = None
        for p in range(max(w0, g[0] - 2), min(w1 - 1, g[-1] + 3)):  # gap between frame p and p+1
            s = (idx - w0) + size * (idx > p)
            a, b = np.polyfit(s, pts[w0:w1], 1)
            cost = np.abs(pts[w0:w1] - (a * s + b)).sum()
            if best is None or cost < best[0]:
                best = (cost, p)
        extra[best[1]] += size
    return np.arange(n) + np.concatenate([[0], np.cumsum(extra)]), period


def _robust_line(x, y, iters=4):
    """Least squares line, then refit dropping points beyond 3 robust sd (late USB deliveries)."""
    keep = np.ones(len(x), bool)
    for _ in range(iters):
        a, b = np.polyfit(x[keep], y[keep], 1)
        r = y - (a * x + b)
        s = 1.4826 * np.median(np.abs(r[keep])) or 1e-9
        new = np.abs(r) <= 3 * s
        if new.sum() < 3 or (new == keep).all():
            break
        keep = new
    return a, b


def _local_fit(pts, slots, half):
    """Robust straight-line fit of time against slot over frames within +/- half slots of each frame."""
    out = np.empty_like(pts)
    # one fit per block of frames keeps this fast; blocks are short so the local fit barely changes within one
    block = max(1, half // 8)
    for start in range(0, len(pts), block):
        stop = min(len(pts), start + block)
        centre = slots[(start + stop - 1) // 2]
        sel = np.abs(slots - centre) <= half
        a, b = _robust_line(slots[sel].astype(float), pts[sel])
        out[start:stop] = a * slots[start:stop] + b
    return out


# Measured on all five OBSBOT clips: no frame is stamped more than 0.3 ms early; ~10% are 3-9.4 ms late. So a frame
# belongs to the last beat at or before its stamp, allowing it to be up to EARLY_SHARE of a period early.
EARLY_SHARE = 0.3


def steady_times(pts, window_s=4.0, passes=2):
    """Steady time for each frame. Slots come from assign_slots, then are re-read against the fitted beat with the
    late-only rule above (fixes a frame put one slot off next to a gap). Returns (times, slots, period_s)."""
    pts = np.asarray(pts, float)
    slots, period = assign_slots(pts)
    half = max(2, int(round(window_s / period / 2)))
    out = _local_fit(pts, slots, half)
    for _ in range(passes):
        new = slots + np.floor((pts - out) / period + EARLY_SHARE).astype(int)
        for k in range(1, len(new)):  # stamps are in order, so slots must rise
            new[k] = max(new[k], new[k - 1] + 1)
        new -= new[0]
        if (new == slots).all():
            break
        slots = new
        out = _local_fit(pts, slots, half)
    a_all, _ = _robust_line(slots.astype(float), pts)
    return out, slots, float(a_all)


def report(csv_path):
    pts = load_pts(csv_path)
    st, slots, period = steady_times(pts)
    err = (pts - st) * 1000
    gaps = int(slots[-1] + 1 - len(slots))
    print(f"{csv_path.split('/')[-1]}: {len(pts)} frames, {gaps} missing slots, period {period * 1000:.4f} ms "
          f"({1 / period:.3f} fps)")
    print(f"  raw minus steady: sd {err.std():.2f} ms, median |{np.median(np.abs(err)):.2f}| ms, "
          f"max |{np.abs(err).max():.2f}| ms, over 3 ms: {100 * np.mean(np.abs(err) > 3):.1f}% of frames")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for p in sys.argv[1:]:
        report(p)
