"""Lens calibration from the ChArUco board v1 (lab bench, offline only). Milestone 3.

Measures a camera's focal length, centre and lens bending (distortion) from a clip of the board moved around under
the camera, and saves a lens profile (one per camera and resolution). Later steps undistort points with it.

    lab/.venv/bin/python -I lab/lenscal.py data/clips/<clip>.mov --camera "OBSBOT Meet 2" [--every 6] [--max-views 40]

Writes calibration/profiles/<camera>_<width>x<height>.json and prints the fit quality.

Limits: the lens model is OpenCV's standard one (k1, k2, p1, p2; k3 fixed at 0 unless --k3): fine for mild barrel
bending; a fisheye lens would need another model. The profile holds only for the focus and zoom used while
recording: if the camera refocuses or zooms, it changes.
"""
import argparse
import datetime
import json
import os
import re
import sys
from dataclasses import dataclass

import cv2
import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "calibration"))
from make_board import make_board  # noqa: E402  (the board's single source of truth)

PROFILE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "calibration", "profiles")
MIN_CORNERS = 8  # of 24; fewer gives a weak, nearly collinear view


@dataclass
class View:
    obj: np.ndarray   # N x 3 board points, metres
    img: np.ndarray   # N x 2 image points, pixels
    frame: int


@dataclass
class Lens:
    K: np.ndarray       # 3x3 camera matrix (pixels)
    dist: np.ndarray    # k1, k2, p1, p2, k3
    size: tuple         # (width, height)
    rms_px: float = float("nan")


_board = None
_detector = None


def board():
    global _board, _detector
    if _board is None:
        _board = make_board()
        params = cv2.aruco.DetectorParameters()
        params.cornerRefinementMethod = cv2.aruco.CORNER_REFINE_SUBPIX
        _detector = cv2.aruco.CharucoDetector(_board, cv2.aruco.CharucoParameters(), params)
    return _board, _detector


def detect_board(gray, frame=-1):
    """Returns a View with the board's inner corners found in this frame, or None."""
    b, det = board()
    cc, ci, _, _ = det.detectBoard(gray)
    if ci is None or len(ci) < MIN_CORNERS:
        return None
    obj, img = b.matchImagePoints(cc, ci)
    if obj is None or len(obj) < MIN_CORNERS:
        return None
    if b.checkCharucoCornersCollinear(ci):
        return None
    return View(obj.reshape(-1, 3).astype(np.float64), img.reshape(-1, 2).astype(np.float64), frame)


def pick_views(views, size, max_views=40, grid=(4, 3)):
    """Spread views over the picture: lens bending is strongest at the edges, so every part of the frame should be
    covered. Views are binned by where the board sits (grid cells) and how big it looks; each bin gives its best
    (most corners) views in turn until max_views."""
    if len(views) <= max_views:
        return list(views)
    w, h = size
    bins = {}
    for v in views:
        cx, cy = v.img.mean(0)
        span = np.ptp(v.img, axis=0).max() / max(w, h)
        key = (min(grid[0] - 1, int(cx / w * grid[0])), min(grid[1] - 1, int(cy / h * grid[1])), int(span * 4))
        bins.setdefault(key, []).append(v)
    for b in bins.values():
        b.sort(key=lambda v: -len(v.img))
    picked = []
    while len(picked) < max_views and any(bins.values()):
        for key in sorted(bins):
            if bins[key] and len(picked) < max_views:
                picked.append(bins[key].pop(0))
    return picked


def _fit(views, size, flags):
    rms, K, dist, rvecs, tvecs = cv2.calibrateCamera([v.obj.astype(np.float32) for v in views],
                                                     [v.img.astype(np.float32) for v in views],
                                                     size, None, None, flags=flags)
    resid = []
    for v, r, t in zip(views, rvecs, tvecs):
        proj, _ = cv2.projectPoints(v.obj, r, t, K, dist)
        resid.append(np.linalg.norm(proj.reshape(-1, 2) - v.img, axis=1))
    lens = Lens(K, dist.ravel(), tuple(size), float(rms))
    # board tilt per view: angle between the board's normal and the camera's axis
    lens.tilts_deg = [float(np.degrees(np.arccos(abs(cv2.Rodrigues(r)[0][2, 2])))) for r in rvecs]
    return lens, resid


def calibrate(views, size, k3=False, rounds=3, min_corners=MIN_CORNERS):
    """Fit, then drop corners that disagree with the fit (a steeply tilted marker can put a corner pixels off),
    then refit. A corner goes if its error is over 4x the median corner error and over 0.5 px; a view goes if it
    is left with too few corners. Returns (lens, per-view rms); lens.dropped says what went."""
    flags = 0 if k3 else cv2.CALIB_FIX_K3
    views = list(views)
    dropped_corners, dropped_views = 0, 0
    for _ in range(rounds):
        lens, resid = _fit(views, size, flags)
        limit = max(0.5, 4 * float(np.median(np.concatenate(resid))))
        kept = []
        for v, e in zip(views, resid):
            keep = e <= limit
            dropped_corners += int((~keep).sum())
            if keep.sum() >= min_corners:
                kept.append(View(v.obj[keep], v.img[keep], v.frame))
            else:
                dropped_views += 1
        if dropped_corners == 0 or all(len(a.img) == len(b.img) for a, b in zip(kept, views)) and len(kept) == len(views):
            break
        views = kept
    lens, resid = _fit(views, size, flags)
    lens.dropped = (dropped_corners, dropped_views)
    lens.views_used = len(views)
    return lens, [float(np.sqrt(np.mean(e ** 2))) for e in resid]


def coverage(views, size, grid=(8, 6)):
    """Share of grid cells over the picture that some board corner landed in."""
    w, h = size
    hit = np.zeros(grid[::-1], bool)
    for v in views:
        gx = np.clip((v.img[:, 0] / w * grid[0]).astype(int), 0, grid[0] - 1)
        gy = np.clip((v.img[:, 1] / h * grid[1]).astype(int), 0, grid[1] - 1)
        hit[gy, gx] = True
    return float(hit.mean())


def undistort_px(lens, pts):
    """Image pixels -> where they would be with a perfect (bend-free) lens of the same focal length and centre."""
    pts = np.asarray(pts, np.float64).reshape(-1, 1, 2)
    return cv2.undistortPoints(pts, lens.K, lens.dist, P=lens.K).reshape(-1, 2)


def save_profile(lens, camera, source, n_views, cover, per_view):
    os.makedirs(PROFILE_DIR, exist_ok=True)
    name = re.sub(r"[^A-Za-z0-9]+", "-", camera).strip("-").lower()
    path = os.path.join(PROFILE_DIR, f"{name}_{lens.size[0]}x{lens.size[1]}.json")
    prof = {
        "camera": camera, "width": lens.size[0], "height": lens.size[1],
        "K": lens.K.tolist(), "dist_k1_k2_p1_p2_k3": lens.dist.tolist(),
        "rms_reprojection_px": round(lens.rms_px, 4),
        "worst_view_px": round(max(per_view), 4), "views": n_views, "frame_coverage": round(cover, 3),
        "source_clip": os.path.basename(source), "made": datetime.date.today().isoformat(),
        "valid_for": "this camera, this resolution, the focus and zoom used while recording",
    }
    with open(path, "w") as f:
        json.dump(prof, f, indent=2)
    return path


def load_profile(path):
    with open(path) as f:
        p = json.load(f)
    return Lens(np.array(p["K"]), np.array(p["dist_k1_k2_p1_p2_k3"]), (p["width"], p["height"]), p["rms_reprojection_px"])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--camera", required=True)
    ap.add_argument("--every", type=int, default=6, help="look at every Nth frame (default 6 = 10 per second)")
    ap.add_argument("--max-views", type=int, default=40)
    ap.add_argument("--k3", action="store_true", help="also fit k3 (only with many, well spread views)")
    a = ap.parse_args()

    cap = cv2.VideoCapture(a.clip)
    views, size, i = [], None, 0
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if i % a.every == 0:
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            size = gray.shape[::-1]
            v = detect_board(gray, i)
            if v is not None:
                views.append(v)
        i += 1
    print(f"{i} frames read, board found in {len(views)} of {len(range(0, i, a.every))} looked at")
    if len(views) < 10:
        sys.exit("Too few board views (need 10 or more). Move the board slowly through the whole picture.")
    picked = pick_views(views, size, a.max_views)
    lens, per_view = calibrate(picked, size, a.k3)
    cover = coverage(picked, size)
    tilted = sum(t >= 15 for t in lens.tilts_deg)
    print(f"views used {lens.views_used} of {len(picked)} picked, frame coverage {cover:.0%}, rms reprojection "
          f"{lens.rms_px:.3f} px, worst view {max(per_view):.3f} px, corners dropped {lens.dropped[0]}")
    print(f"board tilt: {tilted} views tilted 15 deg or more (max {max(lens.tilts_deg):.0f} deg)")
    if tilted < 8:
        print("WARNING: fewer than 8 tilted views. In synthetic tests a flat-only board left up to 9 px of lens "
              "bending uncorrected. Record again, tilting the board 20-35 deg in several directions.")
    if cover < 0.8:
        print("WARNING: the board did not reach every part of the picture (coverage under 80%). Edges and corners "
              "matter most: bring the board there too.")
    print("K =", np.round(lens.K, 2).tolist())
    print("dist k1 k2 p1 p2 k3 =", np.round(lens.dist, 5).tolist())
    print("profile:", save_profile(lens, a.camera, a.clip, len(picked), cover, per_view))


if __name__ == "__main__":
    main()
