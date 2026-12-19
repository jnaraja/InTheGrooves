"""Lens calibration from the ChArUco board v1 (lab bench, offline only). Milestone 3.

Measures a camera's focal length, centre and lens bending (distortion) from a clip of the board moved around under
the camera, and saves a lens profile (one per camera and resolution). Later steps undistort points with it.

    lab/.venv/bin/python -I lab/lenscal.py data/clips/<clip>.mov --camera "OBSBOT Meet 2" [--every 6] [--max-views 300]

Writes calibration/profiles/<camera>_<width>x<height>.json and prints the fit quality.

Lens models, richest first (OpenCV's model; k3 always 0):
  standard  focal x and y, centre, k1, k2, p1, p2
  square    square pixels, centre, k1, k2 (no tangential)
  simple    square pixels, centre fixed at the picture's middle, k1 only
The script keeps the richest model whose answer stays steady when refitted on 5 random halves of the views (focal
length within 1%, k1 within 0.02). Why: on 2026-12-19 a board that only moved along the mat (a strip, 48% of the
picture) gave the standard model a centre 90 px off and unequal x/y focal lengths, while still fitting its own views
well. If no model is steady, or coverage or tilt is short, nothing is saved (--force overrides; don't).

Limits: a fisheye lens would need another model. The profile holds only for the focus and zoom used while recording.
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


MODELS = {
    "standard": cv2.CALIB_FIX_K3,
    "square": cv2.CALIB_FIX_K3 | cv2.CALIB_FIX_ASPECT_RATIO | cv2.CALIB_ZERO_TANGENT_DIST,
    "simple": cv2.CALIB_FIX_K3 | cv2.CALIB_FIX_ASPECT_RATIO | cv2.CALIB_ZERO_TANGENT_DIST
    | cv2.CALIB_FIX_PRINCIPAL_POINT | cv2.CALIB_FIX_K2,
}
STEADY_F, STEADY_K1 = 0.01, 0.02


def view_tilt_deg(view, lens):
    ok, r, _ = cv2.solvePnP(view.obj, view.img, lens.K, lens.dist, flags=cv2.SOLVEPNP_IPPE)
    return float(np.degrees(np.arccos(abs(cv2.Rodrigues(r)[0][2, 2])))) if ok else 0.0


def pick_views(views, size, max_views=60, grid=(6, 3), lens=None, seed=None):
    """Spread views over the picture (lens bending is strongest at the edges) and, given a first lens estimate, over
    board tilts too (flat-only views leave bending uncorrected). Views are binned by where the board sits and, with
    a lens, by tilt (under 10, 10-22, over 22 deg); bins give views in turn until max_views. Within a bin: most
    corners first, or shuffled with a seed (for the steadiness check)."""
    if len(views) <= max_views:
        return list(views)
    w, h = size
    bins = {}
    for v in views:
        cx, cy = v.img.mean(0)
        t = view_tilt_deg(v, lens) if lens is not None else 0.0
        key = (min(grid[0] - 1, int(cx / w * grid[0])), min(grid[1] - 1, int(cy / h * grid[1])),
               0 if t < 10 else 1 if t < 22 else 2)
        bins.setdefault(key, []).append(v)
    rng = np.random.default_rng(seed)
    for b in bins.values():
        if seed is None:
            b.sort(key=lambda v: -len(v.img))
        else:
            rng.shuffle(b)
    picked = []
    while len(picked) < max_views and any(bins.values()):
        for key in sorted(bins):
            if bins[key] and len(picked) < max_views:
                picked.append(bins[key].pop(0))
    return picked


def _fit(views, size, flags):
    w, h = size
    K0 = np.array([[max(w, h), 0, (w - 1) / 2], [0, max(w, h), (h - 1) / 2], [0, 0, 1.0]])
    rms, K, dist, rvecs, tvecs = cv2.calibrateCamera([v.obj.astype(np.float32) for v in views],
                                                     [v.img.astype(np.float32) for v in views],
                                                     size, K0, None, flags=flags | cv2.CALIB_USE_INTRINSIC_GUESS)
    resid = []
    for v, r, t in zip(views, rvecs, tvecs):
        proj, _ = cv2.projectPoints(v.obj, r, t, K, dist)
        resid.append(np.linalg.norm(proj.reshape(-1, 2) - v.img, axis=1))
    lens = Lens(K, dist.ravel(), tuple(size), float(rms))
    # board tilt per view: angle between the board's normal and the camera's axis
    lens.tilts_deg = [float(np.degrees(np.arccos(abs(cv2.Rodrigues(r)[0][2, 2])))) for r in rvecs]
    return lens, resid


def calibrate(views, size, model="standard", rounds=3, min_corners=MIN_CORNERS):
    """Fit, then drop corners that disagree with the fit (a steeply tilted marker can put a corner pixels off),
    then refit. A corner goes if its error is over 4x the median corner error and over 0.5 px; a view goes if it
    is left with too few corners. Returns (lens, per-view rms); lens.dropped says what went."""
    flags = MODELS[model]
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
    lens.model = model
    return lens, [float(np.sqrt(np.mean(e ** 2))) for e in resid]


def fit_two_pass(views, size, model, max_views=60, seed=None):
    """Pick by position, fit, then pick again by position and tilt with that first lens, and fit again."""
    first, _ = calibrate(pick_views(views, size, max_views, seed=seed), size, model)
    picked = pick_views(views, size, max_views, lens=first, seed=seed)
    lens, per_view = calibrate(picked, size, model)
    return lens, per_view, picked


def steadiness(views, size, model, max_views=60, seeds=(1, 2, 3, 4, 5)):
    """Refit on random halves of the views (each half picked and fitted on its own); returns (relative focal
    spread, k1 spread). Halves, not re-picks: re-picking from a small pool gives near-identical sets that agree
    trivially."""
    fits = []
    for s in seeds:
        half = np.random.default_rng(s).permutation(len(views))[: len(views) // 2]
        fits.append(fit_two_pass([views[i] for i in half], size, model, max_views)[0])
    f = np.array([l.K[0, 0] for l in fits])
    k1 = np.array([l.dist[0] for l in fits])
    return float(np.ptp(f) / f.mean()), float(np.ptp(k1))


def choose_model(views, size, max_views=60, report=print):
    """Richest model whose answer is steady; None if none is."""
    for model in MODELS:
        fs, ks = steadiness(views, size, model, max_views)
        ok = fs <= STEADY_F and ks <= STEADY_K1
        report(f"  {model:8s}: focal length moves {100 * fs:.1f}% and k1 {ks:.3f} across 5 random halves "
               f"-> {'steady' if ok else 'not steady'}")
        if ok:
            return model
    return None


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
        "camera": camera, "width": lens.size[0], "height": lens.size[1], "model": getattr(lens, "model", "?"),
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
    ap.add_argument("--max-views", type=int, default=300, help="views per fit (60 was too few for real corner noise, 2026-12-19)")
    ap.add_argument("--force", action="store_true", help="save even when a check fails (not recommended)")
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
    problems = []
    cover_all = coverage(views, size)
    print(f"coverage of the picture by all board views: {cover_all:.0%}")
    if cover_all < 0.8:
        problems.append("the board did not reach every part of the picture (under 80%): bring it over the floor "
                        "and rug around the mat too, and into the corners")
    print("lens model steadiness:")
    model = choose_model(views, size, a.max_views)
    if model is None:
        problems.append("no lens model gave a steady answer: the views do not pin the lens down")
        model = "simple"
    lens, per_view, picked = fit_two_pass(views, size, model, a.max_views)
    tilted = sum(t >= 15 for t in lens.tilts_deg)
    if tilted < 8:
        problems.append(f"only {tilted} picked views tilted 15 deg or more (need 8): tilt the board 20-35 deg")
    print(f"model {model}: views used {lens.views_used}, rms reprojection {lens.rms_px:.3f} px, worst view "
          f"{max(per_view):.3f} px, corners dropped {lens.dropped[0]}, tilted views {tilted} "
          f"(max {max(lens.tilts_deg):.0f} deg)")
    print("K =", np.round(lens.K, 2).tolist())
    print("dist k1 k2 p1 p2 k3 =", np.round(lens.dist, 5).tolist())
    for p in problems:
        print("PROBLEM:", p)
    if problems and not a.force:
        sys.exit("No profile saved.")
    print("profile:", save_profile(lens, a.camera, a.clip, lens.views_used, cover_all, per_view))


if __name__ == "__main__":
    main()
