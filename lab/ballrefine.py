"""Ball centre from its outline (lab bench, offline). Milestone 4; runs AFTER ballfinder.find_balls, which it leaves
unchanged (Milestone 2 and its Swift port stay as validated).

Why: find_balls places the ball by the largest circle inside its bright patch. Where the ball touches a white painted
line, or its underside is shaded, that circle shrinks (~44 px instead of ~60) and sits off-centre by up to ~10 px
(~7 mm), found on dev clip 195847Z.

How: the ball is colourless and bright; the mat is green (saturated), shadows and the mat border are dark. From the
rough centre, 120 rays go outward; each stops where the colour stops being ball-like (sub-pixel). Where the ball
touches something else colourless (painted line, rug, another ball) the ray runs on: those points are outliers.
A circle is fitted to the boundary points with RANSAC, then least squares on the inliers.

With the lens (a mat calibration, lab/matcal.py) the fit is a CONE instead: each boundary pixel becomes a viewing
direction, and a sphere's outline is exactly a cone of directions around the direction to its middle. Away from
the picture's centre a ball images as an oval (~14% longer toward the edge at ~29 deg), which a circle can't fit;
found on 195847Z, where all bad circle fits were at the frame's left/right ends. The cone is linear to fit
(d . w = 1, w = axis / cos(half angle)), and its axis is the ball's middle, not the outline's centre.

Built and tuned on dev clip 195847Z only.
"""
import cv2
import numpy as np

# Ball-like colour, measured on 11 well-fitted rests of dev clip 195847Z (ball pixels vs a ring around the ball).
# Each edge sits about halfway between ball and surroundings, so the boundary lands where the two blend.
# (Saturation was tried first: a bluish ball rim reads S ~55 while dark mat reads S ~64; 1.6% of ball pixels failed.)
GREEN_EDGE = 15   # G - max(R, B): ball p1/p50/p99 -27/0/9, mat median 31
WARM_EDGE = 40    # R - B: ball -42/-3/8; wood floor ~100
VAL_EDGE = 90     # max(R, G, B): ball >= 143 even on its shaded side; shadow and mat border are darker
N_RAYS = 120
STEP = 0.25
INLIER_PX = 1.0
MIN_INLIER_SHARE = 0.4
MIN_COVER_DEG = 180   # inliers must span at least this much of the circle


def _features(frame_bgr):
    f = frame_bgr.astype(np.float32)
    b, g, r = f[..., 0], f[..., 1], f[..., 2]
    return np.stack([g - np.maximum(r, b), r - b, f.max(2)], -1)


def _ball_score(feat, xs, ys):
    """>0 inside the ball, <0 outside; sampled with bilinear interpolation."""
    green = cv2.remap(feat[..., 0], xs, ys, cv2.INTER_LINEAR)
    warm = cv2.remap(feat[..., 1], xs, ys, cv2.INTER_LINEAR)
    v = cv2.remap(feat[..., 2], xs, ys, cv2.INTER_LINEAR)
    return np.minimum(np.minimum((GREEN_EDGE - green) / 8.0, (WARM_EDGE - warm) / 20.0), (v - VAL_EDGE) / 40.0)


def _inside(res, shape, margin=2):
    """The whole ball must be in the picture: a ball cut by the border has no trustworthy outline."""
    r = res["diameter"] / 2 * 1.2  # outline is up to ~15% longer than the centre-size near the edges
    return margin <= res["x"] - r and res["x"] + r <= shape[1] - 1 - margin and \
        margin <= res["y"] - r and res["y"] + r <= shape[0] - 1 - margin


def _circle_ls(p):
    """Algebraic least-squares circle (Kasa): returns cx, cy, r."""
    A = np.column_stack([2 * p[:, 0], 2 * p[:, 1], np.ones(len(p))])
    b = (p ** 2).sum(1)
    cx, cy, c = np.linalg.lstsq(A, b, rcond=None)[0]
    return cx, cy, float(np.sqrt(max(c + cx * cx + cy * cy, 0.0)))


def _cover_deg(p, cx, cy):
    ang = np.sort(np.degrees(np.arctan2(p[:, 1] - cy, p[:, 0] - cx)))
    gaps = np.diff(np.concatenate([ang, ang[:1] + 360]))
    return 360 - gaps.max()


def _rays(cal, pts):
    w, h = cal["size"]
    f = cal["f_px"]
    K = np.array([[f, 0, (w - 1) / 2], [0, f, (h - 1) / 2], [0, 0, 1.0]])
    D = np.array([cal["k1"], cal["k2"], 0, 0, 0])
    n = cv2.undistortPoints(np.asarray(pts, np.float64).reshape(-1, 1, 2), K, D).reshape(-1, 2)
    d = np.column_stack([n, np.ones(len(n))])
    return d / np.linalg.norm(d, axis=1, keepdims=True), K, D


def _cone(dirs):
    """Least-squares cone through unit directions: returns axis (unit), half angle (rad)."""
    w = np.linalg.lstsq(dirs, np.ones(len(dirs)), rcond=None)[0]
    nw = np.linalg.norm(w)
    if nw <= 1:
        return None, None
    return w / nw, float(np.arccos(1 / nw))


def refine(frame_bgr, x, y, r_min=15.0, r_max=70.0, seed=0, cal=None):
    """Returns dict(x, y, diameter, inlier_share, cover_deg) or None if no trustworthy outline.

    With cal (mat calibration dict): cone fit; x, y is the image of the ball's middle, diameter is the
    outline's angular size in pixels at the picture's centre (2 f tan(half angle)), and half_angle_rad is given.
    """
    feat = _features(frame_bgr)
    t = np.arange(0, r_max * 1.3, STEP, dtype=np.float32)
    ang = np.linspace(0, 2 * np.pi, N_RAYS, endpoint=False).astype(np.float32)
    xs = (x + np.outer(np.cos(ang), t)).astype(np.float32)
    ys = (y + np.outer(np.sin(ang), t)).astype(np.float32)
    sc = _ball_score(feat, xs, ys)
    pts = []
    for k in range(N_RAYS):
        row = sc[k]
        if row[0] <= 0:
            continue
        out = np.where(row <= 0)[0]
        if not len(out):
            continue
        j = out[0]
        frac = row[j - 1] / (row[j - 1] - row[j])  # linear crossing between samples j-1 and j
        r = t[j - 1] + frac * STEP
        px, py = x + np.cos(ang[k]) * r, y + np.sin(ang[k]) * r
        if not (1 <= px <= feat.shape[1] - 2 and 1 <= py <= feat.shape[0] - 2):
            continue  # ran off the picture: the picture's border is not the ball's
        pts.append((px, py))
    pts = np.array(pts)
    if len(pts) < 10:
        return None
    if cal is not None:
        res = _refine_cone(pts, cal, r_min, r_max, seed)
        return res if res and _inside(res, feat.shape) else None
    rng = np.random.default_rng(seed)
    best = None
    for _ in range(400):
        tri = pts[rng.choice(len(pts), 3, replace=False)]
        try:
            cx, cy, r = _circle_ls(tri)
        except np.linalg.LinAlgError:
            continue
        if not r_min <= r <= r_max:
            continue
        inl = np.abs(np.hypot(pts[:, 0] - cx, pts[:, 1] - cy) - r) < INLIER_PX
        if best is None or inl.sum() > best.sum():
            best = inl
    if best is None:
        return None
    for _ in range(3):  # least squares on inliers, then re-select
        cx, cy, r = _circle_ls(pts[best])
        best = np.abs(np.hypot(pts[:, 0] - cx, pts[:, 1] - cy) - r) < INLIER_PX
    share = best.sum() / N_RAYS
    cover = _cover_deg(pts[best], cx, cy)
    if share < MIN_INLIER_SHARE or cover < MIN_COVER_DEG or not r_min <= r <= r_max:
        return None
    return {"x": float(cx), "y": float(cy), "diameter": float(2 * r), "inlier_share": float(share),
            "cover_deg": float(cover)}


def _refine_cone(pts, cal, r_min, r_max, seed):
    dirs, K, D = _rays(cal, pts)
    f = cal["f_px"]
    tol = INLIER_PX / f
    rng = np.random.default_rng(seed)
    best = None
    for _ in range(400):
        idx = rng.choice(len(pts), 3, replace=False)
        try:
            w = np.linalg.solve(dirs[idx], np.ones(3))
        except np.linalg.LinAlgError:
            continue
        nw = np.linalg.norm(w)
        if nw <= 1:
            continue
        u, a = w / nw, np.arccos(1 / nw)
        if not r_min <= f * np.tan(a) <= r_max:
            continue
        inl = np.abs(np.arccos(np.clip(dirs @ u, -1, 1)) - a) < tol
        if best is None or inl.sum() > best.sum():
            best = inl
    if best is None:
        return None
    for _ in range(3):
        u, a = _cone(dirs[best])
        if u is None:
            return None
        best = np.abs(np.arccos(np.clip(dirs @ u, -1, 1)) - a) < tol
    c, _ = cv2.projectPoints(u.reshape(1, 3), np.zeros(3), np.zeros(3), K, D)
    cx, cy = c.ravel()
    r = f * np.tan(a)
    share = best.sum() / N_RAYS
    cover = _cover_deg(pts[best], cx, cy)
    if share < MIN_INLIER_SHARE or cover < MIN_COVER_DEG or not r_min <= r <= r_max:
        return None
    return {"x": float(cx), "y": float(cy), "diameter": float(2 * r), "inlier_share": float(share),
            "cover_deg": float(cover), "half_angle_rad": float(a)}


def refine_rest(clip, seg, times=None, max_frames=20, cal=None):
    """Refines up to max_frames frames spread over a rest segment; returns the median result (or None)."""
    cap = cv2.VideoCapture(clip)
    fps = cap.get(cv2.CAP_PROP_FPS) or 60.0
    t0, t1 = seg["start_s"], seg["end_s"]
    out = []
    for ts in np.linspace(t0, t1, max_frames):
        cap.set(cv2.CAP_PROP_POS_FRAMES, int(round(ts * fps)))
        ok, f = cap.read()
        if not ok:
            continue
        r = refine(f, seg["x"], seg["y"], cal=cal)
        if r:
            out.append(r)
    cap.release()
    if len(out) < max_frames // 2:
        return None
    keys = ("x", "y", "diameter", "inlier_share", "cover_deg")
    res = {k: float(np.median([o[k] for o in out])) for k in keys}
    res["frames"] = len(out)
    res["x_sd"] = float(np.std([o["x"] for o in out]))
    res["y_sd"] = float(np.std([o["y"] for o in out]))
    return res
