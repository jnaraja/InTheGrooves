"""Mat-wide calibration from many card stops (lab bench, offline). Milestone 3, approved 2026-12-19.

One small card can't calibrate the whole mat: the mat is wavy (the card's tilt changes by up to 2.5 deg along it),
and a fit from one spot stretched across a metre is off by 25-50 mm. Here the card is slid along the mat and left
still at many spots; all stops are fitted together:

    pixel --(lens bending k1, k2; centre at the picture's middle; focal f fixed)--> straightened pixel
          --(one homography H)--> mat plane, millimetres

Unknowns: k1, k2, H (8), and each stop's position and turn on the mat (x, y, angle; the first stop is the origin).
The card's printed size sets the scale. Waves are left in as a few mm of parallax (not modelled).

    lab/.venv/bin/python -I lab/matcal.py <card clip.mov> [--out lab/out/<clip>/matcal.json]

Then: pixels_to_mat_mm(cal, pts). Validate with the mat's foot marks (lab/matcal_check.py), which the fit never sees.
"""
import argparse
import json
import os
import sys

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cardcal import detect_tags, load_card  # noqa: E402

F_PX = 1640.0  # OBSBOT 1080p focal guess (board fits 1612-1718 px); mat mapping barely depends on it, camera height does


def collect_stops(clip, every=15, still_px=2.0, min_samples=6):
    """Card corners averaged over each still stop. Returns list of (frame, ids, corners Nx2 in pixels)."""
    _, card = load_card()
    cap = cv2.VideoCapture(clip)
    samples, i = [], 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        if i % every == 0:
            tags = {k: v for k, v in detect_tags(cv2.cvtColor(f, cv2.COLOR_BGR2GRAY)).items() if k in card}
            if len(tags) == 4:
                samples.append((i, tags))
        i += 1
        size = f.shape[1::-1]
    stops, run = [], samples[:1]

    def centre(s):
        return np.mean([v.mean(0) for v in s[1].values()], 0)

    def close(run):
        if len(run) >= min_samples:
            ids = sorted(run[0][1])
            stack = np.stack([np.vstack([s[1][k] for k in ids]) for s in run])
            stops.append((run[len(run) // 2][0], ids, np.median(stack, axis=0)))

    for s in samples[1:]:
        if np.linalg.norm(centre(s) - centre(run[-1])) < still_px and s[0] - run[-1][0] == every:
            run.append(s)
        else:
            close(run)
            run = [s]
    close(run)
    return stops, size


def _undistort(pts, k1, k2, size, f=F_PX):
    w, h = size
    K = np.array([[f, 0, (w - 1) / 2], [0, f, (h - 1) / 2], [0, 0, 1.0]])
    return cv2.undistortPoints(np.asarray(pts, np.float64).reshape(-1, 1, 2), K, np.array([k1, k2, 0, 0, 0]),
                               P=K).reshape(-1, 2)


def _apply_h(H, pts):
    p = np.column_stack([pts, np.ones(len(pts))]) @ H.T
    return p[:, :2] / p[:, 2:3]


def _unpack(p, n_stops):
    k1, k2 = p[0], p[1]
    H = np.append(p[2:10], 1.0).reshape(3, 3)
    poses = np.vstack([[0.0, 0.0, 0.0], p[10:].reshape(n_stops - 1, 3)])
    return k1, k2, H, poses


def _residuals(p, stops, card, size, f=F_PX):
    k1, k2, H, poses = _unpack(p, len(stops))
    out = []
    for (fr, ids, px), (x, y, a) in zip(stops, poses):
        mat = _apply_h(H, _undistort(px, k1, k2, size, f))
        c, s = np.cos(a), np.sin(a)
        model = np.vstack([card[k] for k in ids]) @ np.array([[c, s], [-s, c]]) + [x, y]
        out.append((mat - model).ravel())
    return np.concatenate(out)


def fit(stops, size, iters=50, bend=True, f_px=F_PX):
    """Levenberg-Marquardt with a numeric Jacobian (no scipy). bend=False fits H and poses only (k1=k2=0).

    f_px: assumed focal length. The mat mapping barely depends on it (k1, k2 adapt); the camera height
    (camera_over_mat) scales with it.
    """
    _, card = load_card()
    # start: H from the first stop alone, poses from each stop's own homography relative to the first
    ids0, px0 = stops[0][1], stops[0][2]
    H0, _ = cv2.findHomography(px0, np.vstack([card[k] for k in ids0]), 0)
    H0 /= H0[2, 2]
    poses = []
    for fr, ids, px in stops[1:]:
        m = _apply_h(H0, px)
        ref = np.vstack([card[k] for k in ids])
        A, _ = cv2.estimateAffinePartial2D(ref, m)
        poses.append([A[0, 2], A[1, 2], np.arctan2(A[1, 0], A[0, 0])])
    p = np.concatenate([[0.0, 0.0], H0.ravel()[:8], np.ravel(poses)])
    free = np.ones(len(p), bool)
    if not bend:
        free[:2] = False
    scale = np.ones(len(p))
    scale[:2] = 1e-3
    scale[2:10] = np.abs(p[2:10]) * 1e-4 + 1e-9
    scale[10:] = 1e-3
    lam = 1e-3
    r = _residuals(p, stops, card, size, f_px)
    for _ in range(iters):
        J = np.zeros((len(r), free.sum()))
        for j, idx in enumerate(np.where(free)[0]):
            q = p.copy()
            q[idx] += scale[idx]
            J[:, j] = (_residuals(q, stops, card, size, f_px) - r) / scale[idx]
        A = J.T @ J
        g = J.T @ r
        improved = False
        for _ in range(10):
            step = np.linalg.solve(A + lam * np.diag(np.diag(A) + 1e-12), -g)
            q = p.copy()
            q[free] += step
            rq = _residuals(q, stops, card, size, f_px)
            if rq @ rq < r @ r:
                p, r, lam, improved = q, rq, lam * 0.3, True
                break
            lam *= 10
        if not improved or np.abs(step).max() < 1e-10:
            break
    k1, k2, H, poses = _unpack(p, len(stops))
    return {"k1": float(k1), "k2": float(k2), "H": H.tolist(), "f_px": float(f_px), "size": list(size),
            "rms_mm": float(np.sqrt(np.mean(r ** 2))), "max_mm": float(np.abs(r).max()),
            "stops": len(stops), "poses": poses.tolist()}


def camera_over_mat(stops, cal):
    """Camera height above the mat (mm) and the mat point straight below it (mat mm), from each stop's card pose.

    Each stop's card is placed in 3D with solvePnP (lens from this fit, focal f_px); the mat's average surface is
    the plane through the card centres' mean, facing along the cards' mean orientation. Heights scale with the assumed focal length (F_PX): a 5% focal error
    gives a 5% height error, which moves a ball's ground point by ~0.5 mm at the frame's ends (test_ballmm).
    """
    _, card = load_card()
    w, h = cal["size"]
    f = cal["f_px"]
    K = np.array([[f, 0, (w - 1) / 2], [0, f, (h - 1) / 2], [0, 0, 1.0]])
    D = np.array([cal["k1"], cal["k2"], 0, 0, 0])
    mid = np.mean(np.vstack(list(card.values())), axis=0)
    centres, normals = [], []
    for fr, ids, px in stops:
        obj = np.column_stack([np.vstack([card[k] for k in ids]), np.zeros(4 * len(ids))])
        ok, rv, tv = cv2.solvePnP(obj, px, K, D, flags=cv2.SOLVEPNP_IPPE)
        rv, tv = cv2.solvePnPRefineLM(obj, px, K, D, rv, tv)
        R = cv2.Rodrigues(rv)[0]
        centres.append(R @ np.array([mid[0], mid[1], 0.0]) + tv.ravel())
        normals.append(R[:, 2] if R[2, 2] > 0 else -R[:, 2])
    # The stops lie nearly on a line along the mat, so a plane fitted through their centres can tip freely about
    # that line (found 2026-12-19 on 195621Z: 861 mm, below-camera point off the picture). Tilt comes from the
    # cards' own orientation instead; the plane passes through the centres' mean.
    c = np.mean(centres, axis=0)
    n = np.mean(normals, axis=0)
    n /= np.linalg.norm(n)
    d = float(n @ c)
    below_px, _ = cv2.projectPoints((d * n).reshape(1, 3), np.zeros(3), np.zeros(3), K, D)
    below_px = below_px.reshape(1, 2)
    return abs(d), pixels_to_mat_mm(cal, below_px)[0].tolist(), below_px[0].tolist()


def pixels_to_mat_mm(cal, pts):
    """Pixels -> mat millimetres in the fit's frame (origin and axes of the first card stop)."""
    und = _undistort(pts, cal["k1"], cal["k2"], cal["size"], cal.get("f_px", F_PX))
    return _apply_h(np.array(cal["H"]), und)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--out")
    ap.add_argument("--f-px", type=float, help="focal length in pixels (default: the OBSBOT 1080p guess scaled "
                    "to the clip's width); only the camera height depends much on it")
    a = ap.parse_args()
    stops, size = collect_stops(a.clip)
    f_px = a.f_px or F_PX * size[0] / 1920.0
    print(f"{len(stops)} still card stops, card centre x = "
          f"{[int(s[2].mean(0)[0]) for s in stops]}")
    cal = fit(stops, size, f_px=f_px)
    print(f"assumed focal length {f_px:.0f} px")
    print(f"k1 {cal['k1']:+.4f}, k2 {cal['k2']:+.4f}; card corners fit to rms {cal['rms_mm']:.3f} mm, "
          f"max {cal['max_mm']:.3f} mm")
    out = a.out or os.path.join("lab", "out", os.path.splitext(os.path.basename(a.clip))[0], "matcal.json")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    cal["source_clip"] = os.path.basename(a.clip)
    cal["camera_height_mm"], cal["below_camera_mm"], cal["below_camera_px"] = camera_over_mat(stops, cal)
    print(f"camera {cal['camera_height_mm']:.0f} mm above the mat, straight above pixel "
          f"({cal['below_camera_px'][0]:.0f}, {cal['below_camera_px'][1]:.0f})")
    allx = np.concatenate([s[2][:, 0] for s in stops])
    cal["stop_px_range"] = [float(allx.min()), float(allx.max())]  # card corners' x reach; beyond is extrapolation
    with open(out, "w") as f:
        json.dump(cal, f, indent=2)
    print("wrote", out)


if __name__ == "__main__":
    main()
