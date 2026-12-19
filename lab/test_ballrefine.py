"""Synthetic test for lab/ballrefine.py (outline cone fit), written before the validation clip was looked at.

    lab/.venv/bin/python -I lab/test_ballrefine.py

Images are rendered by ray casting through test_lenscal's bending lens and test_matcal's camera (~920 mm up,
~10 deg off straight down): green mat with noise, a white 42.67 mm ball shaded by a light from above (darker
underside, slightly bluish), optionally a 12 mm white painted line touching the ball, 3x3 supersampled, blurred
and JPEG-compressed. The lens and camera given to the fit come from synthetic card stops (lab/matcal.py), not
the true ones. The finder's rough centre is the true centre moved by 8 px (like the real finder's bias).

Rules, set before the first run:
  - lone ball: refined centre within 0.5 px of the image of the ball's middle (everywhere across the frame)
  - ball touching a painted line: within 1.0 px
  - contact point on the mat (ballmm, true focal given to the fit): within 1.0 mm
First run's images were wrong (fixed, rules unchanged): the light was on the wrong side (grey ball, V ~140), and
at the frame's ends the line didn't touch the ball's outline (it lay on the near side; seen at an angle there was
a gap). Both checked by eye on saved renders.
Reported only: the centre of the plain circle fit (no lens) at the same spots.
"""
import os
import sys
import unittest

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ballmm  # noqa: E402
import ballrefine  # noqa: E402
import matcal  # noqa: E402
import test_lenscal as TL  # noqa: E402
import test_matcal as TM  # noqa: E402

R_MM = ballmm.BALL_RADIUS_MM
SS = 3  # supersampling
LIGHT = np.array([0.3, -0.4, -1.0]) / np.linalg.norm([0.3, -0.4, -1.0])  # camera frame, from above-ish


def _rays(xs, ys):
    pts = np.column_stack([xs.ravel(), ys.ravel()]).astype(np.float64).reshape(-1, 1, 2)
    n = cv2.undistortPoints(pts, TL.K_TRUE, TL.D_TRUE).reshape(-1, 2)
    d = np.column_stack([n, np.ones(len(n))])
    return d / np.linalg.norm(d, axis=1, keepdims=True)


def render(ground, line=False, seed=0, half=60, blur_path=None):
    """Full frame (BGR) with a ball resting at mat point ground (mm); returns frame, true centre px.

    blur_path: optional list of mat points the ball passes during the exposure (motion blur: the ball is drawn at
    each and averaged); ground is then their middle, and the true centre is the image of the ball there.
    """
    R, t = TM.camera()
    C = R @ np.array([ground[0], ground[1], -R_MM]) + t
    cpx, _ = cv2.projectPoints(C.reshape(1, 3), np.zeros(3), np.zeros(3), TL.K_TRUE, TL.D_TRUE)
    cx, cy = cpx.ravel()
    rng = np.random.default_rng(seed)
    frame = np.empty((TL.H, TL.W, 3), np.float32)
    frame[...] = (60, 125, 50)  # BGR green mat
    frame += rng.normal(0, 6, frame.shape)
    x0, y0 = int(cx) - half, int(cy) - half
    x0c, y0c = max(x0, 0), max(y0, 0)
    x1c, y1c = min(x0 + 2 * half, TL.W), min(y0 + 2 * half, TL.H)
    gx, gy = np.meshgrid(np.arange(x0c, x1c, 1 / SS) + (1 / SS - 1) / 2,
                         np.arange(y0c, y1c, 1 / SS) + (1 / SS - 1) / 2)
    d = _rays(gx, gy)
    # mat plane hit (for the painted line) and sphere hit
    Rt = R.T
    rz = d @ Rt[2]
    s_plane = (Rt[2] @ t) / rz
    hit = (s_plane[:, None] * d - t) @ Rt.T  # mat coordinates
    base = np.tile(np.array([60, 125, 50], np.float32), (len(d), 1))
    if line:
        side = 1.0 if ground[0] >= 0 else -1.0  # far side from the camera, so it touches the ball's outline
        on_line = np.abs(hit[:, 0] - (ground[0] + side * (R_MM - 4))) < 6  # 12 mm line, partly under the ball
        base[on_line] = (235, 240, 240)
    acc = np.zeros_like(base)
    path = blur_path if blur_path is not None else [ground]
    for g in path:
        Cg = R @ np.array([g[0], g[1], -R_MM]) + t
        col = base.copy()
        b = d @ Cg
        disc = b * b - (Cg @ Cg - R_MM ** 2)
        ball = disc > 0
        s = b[ball] - np.sqrt(disc[ball])
        nrm = (s[:, None] * d[ball] - Cg) / R_MM
        shade = 0.6 + 0.4 * np.clip(nrm @ LIGHT, 0, 1)  # LIGHT points from the ball toward the light
        col[ball] = np.column_stack([255 * shade, 245 * shade, 240 * shade])  # slightly bluish white
        acc += col
    patch = (acc / len(path)).reshape(gy.shape + (3,))
    patch = cv2.resize(patch, (x1c - x0c, y1c - y0c), interpolation=cv2.INTER_AREA)
    frame[y0c:y1c, x0c:x1c] = patch + rng.normal(0, 4, patch.shape)
    frame = cv2.GaussianBlur(frame, (0, 0), 0.7)
    ok, jpg = cv2.imencode(".jpg", np.clip(frame, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 85])
    return cv2.imdecode(jpg, cv2.IMREAD_COLOR), np.array([cx, cy])


SPOTS = [(x, y) for x in (-600, -300, 0, 300, 600) for y in (-120, 0, 120)]


class BallRefine(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        stops = TM.make_stops(0.0, 0.15, seed=3)
        cal = matcal.fit(stops, (TL.W, TL.H), f_px=TL.F)
        cal["camera_height_mm"], cal["below_camera_mm"], _ = matcal.camera_over_mat(stops, cal)
        cls.cal = cal
        cls.rows = []
        R, t = TM.camera()
        for i, g in enumerate(SPOTS):
            for line in (False, True):
                frame, true_px = render(g, line=line, seed=i)
                if not TM.in_frame(true_px.reshape(1, 2) + [[40, 40]]).all() or \
                        not TM.in_frame(true_px.reshape(1, 2) - [[40, 40]]).all():
                    continue
                rough = true_px + [8 / np.sqrt(2), -8 / np.sqrt(2)]
                cone = ballrefine.refine(frame, *rough, cal=cal)
                circ = ballrefine.refine(frame, *rough)
                e_cone = np.linalg.norm([cone["x"], cone["y"]] - true_px) if cone else np.inf
                e_circ = np.linalg.norm([circ["x"], circ["y"]] - true_px) if circ else np.inf
                mm = ballmm.ball_on_mat_mm(cal, [[cone["x"], cone["y"]]])[0] if cone else None
                cls.rows.append((g, line, e_cone, e_circ, mm))
        # contact points: rigid alignment of the calibration's frame to the truth, lone balls only
        lone = [r for r in cls.rows if not r[1] and r[4] is not None]
        cls.mm_err = TM.rigid_errors(np.array([r[4] for r in lone]), np.array([r[0] for r in lone], float))
        print("\n spot (mm)       line  cone px  circle px")
        for g, line, ec, ei, _ in cls.rows:
            print(f" ({g[0]:5.0f},{g[1]:5.0f})   {'yes' if line else 'no ':3s}  {ec:6.2f}   {ei:6.2f}")
        print(f"contact points (lone balls): worst {cls.mm_err.max():.2f} mm, median {np.median(cls.mm_err):.2f}")

    def test_lone_ball_centre(self):
        for g, line, ec, _, _ in self.rows:
            if not line:
                self.assertLessEqual(ec, 0.5, f"{g}")

    def test_ball_by_line_centre(self):
        for g, line, ec, _, _ in self.rows:
            if line:
                self.assertLessEqual(ec, 1.0, f"{g}")

    def test_contact_point(self):
        self.assertLessEqual(self.mm_err.max(), 1.0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
