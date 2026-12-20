"""Stationary ball finder, Milestone 2 (lab bench, offline on recorded clips only).

Per frame: find bright, round, filled blobs of plausible ball size. Over time: a ball "at rest" is a detection
that stays within a few pixels for a minimum duration.

Built and tuned ONLY on dev clips (data/manifest.csv set=dev). Validation clips are run once, untouched by tuning.
No clip-specific coordinates: the whole frame is searched. Units here are pixels and seconds; real-world units
come with the calibration card (Milestone 3).
"""
from dataclasses import dataclass, asdict, field

import cv2
import numpy as np


@dataclass
class Params:
    # Ball diameter range in pixels at full resolution. Wide on purpose: camera height is not calibrated yet.
    # At the current overhead mount a ball measures about 60 px; 36 px allows a camera ~1.6x higher, and stays
    # above painted mat numerals (about 26 px measured on the dev clip). Calibration (Milestone 3) replaces this.
    min_diameter_px: float = 36.0
    max_diameter_px: float = 140.0
    # Work at reduced size for speed; results are reported in full-resolution pixels.
    scale: float = 0.5
    # A blob must be at least this much brighter than its local surroundings, as a share of the frame's
    # contrast range (robust: 99.9th minus 50th percentile of the background-subtracted image).
    min_relative_contrast: float = 0.35
    # Shape check on the largest circle that fits inside the bright patch (so markings touching the ball
    # do not matter). Share of a ring 1.3x that radius covered by the patch: a lone disk gives 0.59,
    # a square about 0.75, a thick bar about 0.8.
    max_surround_cover: float = 0.72
    # Stillness: same spot (within this many px) for at least this long.
    still_tolerance_px: float = 4.0
    still_min_seconds: float = 0.5
    # Centre below the half-size grid step (Milestone 6, being tried; "none" = the validated Milestone 2 centre):
    # "vpeak"/"para" = V-shaped / parabola peak of the distance map, "wcent" = brightness-weighted centroid
    # inside the inscribed circle.
    subpixel: str = "none"


@dataclass
class Detection:
    x: float
    y: float
    diameter: float
    surround_cover: float
    contrast: float  # relative contrast, 0..1+

    def score(self) -> float:
        return min(self.contrast, 1.0) * (1.0 - self.surround_cover)


def background_tophat(gray: np.ndarray, max_diameter_scaled: float) -> np.ndarray:
    """Image minus a local background that has every ball-sized bright object removed.

    The background is a grey opening computed at 1/4 size (fast) and scaled back up.
    """
    small = cv2.resize(gray, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA)
    k = max(3, int(round(max_diameter_scaled * 0.25 * 1.3)) | 1)
    bg = cv2.morphologyEx(small, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (k, k)))
    bg = cv2.GaussianBlur(bg, (5, 5), 0)
    bg = cv2.resize(bg, (gray.shape[1], gray.shape[0]), interpolation=cv2.INTER_LINEAR)
    return cv2.subtract(gray, bg).astype(np.float32)


def find_balls(frame_bgr: np.ndarray, p: Params, roi=None) -> list:
    """Candidate balls in one frame, best first.

    roi: optional (x, y, w, h) in full-resolution pixels, the mat area drawn in Groove Lab. Only balls whose
    centre lies inside it are returned; a margin of half the largest ball is kept around it so a ball on the
    edge is still seen whole.
    """
    if roi is not None:
        x, y, w, h = roi
        m = int(p.max_diameter_px / 2)
        H, W = frame_bgr.shape[:2]
        cx0, cy0 = max(0, x - m), max(0, y - m)
        cx1, cy1 = min(W, x + w + m), min(H, y + h + m)
        found = find_balls(frame_bgr[cy0:cy1, cx0:cx1], p)
        for d in found:
            d.x += cx0
            d.y += cy0
        return [d for d in found if x <= d.x <= x + w and y <= d.y <= y + h]

    gray = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2GRAY)
    if p.scale != 1.0:
        gray = cv2.resize(gray, None, fx=p.scale, fy=p.scale, interpolation=cv2.INTER_AREA)
    gray = cv2.GaussianBlur(gray, (3, 3), 0)
    tophat = background_tophat(gray, p.max_diameter_px * p.scale)

    lo, hi = np.percentile(tophat, [50, 99.9])
    span = max(hi - lo, 4.0)  # floor so a flat, empty frame does not amplify noise into blobs
    mask = ((tophat - lo) >= p.min_relative_contrast * span).astype(np.uint8) * 255
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
    # Fill small holes such as the dimple pattern or an alignment line across the ball.
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5)))

    dist = cv2.distanceTransform(mask, cv2.DIST_L2, 5)
    n, labels, stats, _ = cv2.connectedComponentsWithStats(mask, connectivity=8)
    r_min = p.min_diameter_px * p.scale / 2
    r_max = p.max_diameter_px * p.scale / 2
    h, w = mask.shape
    out = []
    for lab in range(1, n):
        x0, y0, bw, bh, area = stats[lab]
        if area < np.pi * r_min * r_min * 0.8:
            continue
        sub = dist[y0:y0 + bh, x0:x0 + bw] * (labels[y0:y0 + bh, x0:x0 + bw] == lab)
        r = float(sub.max())
        if not (r_min <= r <= r_max):
            continue
        cy, cx = np.unravel_index(int(sub.argmax()), sub.shape)
        cx += x0
        cy += y0
        fx, fy = subpixel_centre(p.subpixel, cx, cy, r, dist, labels == lab if p.subpixel in ("vpeak", "para") else None,
                                 tophat, lo)
        # Ring between r and 1.3 r around the inscribed circle: how much of it is also bright?
        R = int(np.ceil(r * 1.3)) + 1
        ys, xs = np.ogrid[max(0, cy - R):min(h, cy + R + 1), max(0, cx - R):min(w, cx + R + 1)]
        rr = np.hypot(xs - cx, ys - cy)
        ring = (rr > r + 1) & (rr <= r * 1.3)
        if ring.sum() == 0:
            continue
        cover = float((mask[ys, xs][ring] > 0).mean())
        if cover > p.max_surround_cover:
            continue
        inside = rr <= r
        contrast = (float(tophat[ys, xs][inside].mean()) - lo) / span
        out.append(Detection(fx / p.scale, fy / p.scale, 2 * r / p.scale, cover, contrast))
    out.sort(key=lambda d: d.score(), reverse=True)
    return out


def subpixel_centre(method, cx, cy, r, dist, inlab, tophat, lo):
    """Centre (half-size pixels) at a finer step than the integer peak (cx, cy) of the distance map."""
    if method == "none":
        return float(cx), float(cy)
    h, w = dist.shape
    if method in ("vpeak", "para"):
        def off(fm, f0, fp):
            if method == "vpeak":
                den = 2.0 * (f0 - min(fm, fp))
                o = (fp - fm) / den if den > 0 else 0.0
            else:
                den = fm - 2.0 * f0 + fp
                o = 0.5 * (fm - fp) / den if den < 0 else 0.0
            return float(np.clip(o, -0.5, 0.5))
        def val(y, x):
            return float(dist[y, x]) if 0 <= x < w and 0 <= y < h and inlab[y, x] else 0.0
        return (cx + off(val(cy, cx - 1), val(cy, cx), val(cy, cx + 1)),
                cy + off(val(cy - 1, cx), val(cy, cx), val(cy + 1, cx)))
    if method == "wcent":
        R = int(np.ceil(r)) + 1
        ya, yb, xa, xb = max(0, cy - R), min(h, cy + R + 1), max(0, cx - R), min(w, cx + R + 1)
        ys, xs = np.mgrid[ya:yb, xa:xb]
        wt = np.clip(tophat[ya:yb, xa:xb].astype(np.float64) - lo, 0, None) * (np.hypot(xs - cx, ys - cy) <= r)
        if wt.sum() <= 0:
            return float(cx), float(cy)
        return float((wt * xs).sum() / wt.sum()), float((wt * ys).sum() / wt.sum())
    raise ValueError(method)


@dataclass
class RestSegment:
    start_s: float
    end_s: float
    x: float
    y: float
    diameter: float
    frames: int


def rest_segments(times: list, best: list, p: Params) -> list:
    """Groups the best detection per frame into periods where it stays put.

    times[i] is the frame time in seconds; best[i] is a Detection or None.
    """
    segs = []
    run = []  # (t, det)

    def close_run():
        if len(run) >= 2 and run[-1][0] - run[0][0] >= p.still_min_seconds:
            xs = np.array([d.x for _, d in run])
            ys = np.array([d.y for _, d in run])
            ds = np.array([d.diameter for _, d in run])
            segs.append(RestSegment(run[0][0], run[-1][0], float(np.median(xs)), float(np.median(ys)),
                                    float(np.median(ds)), len(run)))

    for t, d in zip(times, best):
        if d is None:
            close_run()
            run = []
            continue
        if run:
            ax = np.median([r.x for _, r in run[-15:]])
            ay = np.median([r.y for _, r in run[-15:]])
            if np.hypot(d.x - ax, d.y - ay) > p.still_tolerance_px:
                close_run()
                run = []
        run.append((t, d))
    close_run()

    # Merge back-to-back segments at the same spot (a single odd frame can split one rest in two).
    merged = []
    for s in segs:
        m = merged[-1] if merged else None
        if m and s.start_s - m.end_s <= 0.2 and np.hypot(s.x - m.x, s.y - m.y) <= p.still_tolerance_px:
            total = m.frames + s.frames
            merged[-1] = RestSegment(m.start_s, s.end_s, (m.x * m.frames + s.x * s.frames) / total,
                                     (m.y * m.frames + s.y * s.frames) / total,
                                     (m.diameter * m.frames + s.diameter * s.frames) / total, total)
        else:
            merged.append(s)
    return merged
