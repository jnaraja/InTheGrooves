"""End to end, synthetic: card v1 on the mat seen through a bending lens; lens profile measured from the board.

    lab/.venv/bin/python -I lab/test_card_lens.py

The camera: test_lenscal's made-up lens (79.4 deg diagonal, barrel k1 -0.12, k2 0.08), ~920 mm above the mat
(1.44 px/mm), a few degrees off straight down. The lens profile used is the one MEASURED from synthetic board
views (test_lenscal), not the true lens, so calibration error counts too.

Rules, set before the first run, the same as test_cardcal's: with the lens profile, on the card <= 0.5 mm and
300 mm beyond the card <= 1.5 mm. Reported only (no rule): points ~600 mm along the mat (frame edge) and the
same numbers without a lens profile.
"""
import unittest

import cv2
import numpy as np

import lenscal
import test_lenscal as TL
from cardcal import fit_card, load_card, pixels_to_card_mm
from test_cardcal import PAGE, card_mm_to_page_px

SPEC, CARD = load_card()
W, H = TL.W, TL.H
CARD_MID = np.array([70.0, 95.0])  # card mm, middle of the four tags


def pose(centre_px, depth_mm, tilt, yaw):
    """Card frame (mm) -> camera (mm): card middle on centre_px at depth_mm."""
    R = TL.rot(tilt[0], tilt[1], yaw)
    ray = np.linalg.inv(TL.K_TRUE) @ np.array([centre_px[0], centre_px[1], 1.0])
    t = ray / ray[2] * depth_mm - R @ np.array([CARD_MID[0], CARD_MID[1], 0])
    return R, t


def draw(R, t, seed):
    Hn = np.column_stack([R[:, 0], R[:, 1], t])  # card mm (x, y, 1) -> normalised ray
    Hi = np.linalg.inv(Hn)
    r = TL.rays()
    xyz = r[..., 0:1] * Hi[:, 0] + r[..., 1:2] * Hi[:, 1] + Hi[:, 2]
    X, Y = xyz[..., 0] / xyz[..., 2], xyz[..., 1] / xyz[..., 2]
    M = card_mm_to_page_px()
    mapx = (M[0, 0] * X + M[0, 2] - 0.5).astype(np.float32)
    mapy = (M[1, 1] * Y + M[1, 2] - 0.5).astype(np.float32)
    src = cv2.GaussianBlur(PAGE, (0, 0), 0.5 * M[0, 0] / 1.44)
    rng = np.random.default_rng(seed)
    out = cv2.remap(src, mapx, mapy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=255)
    inside = cv2.remap(np.full_like(PAGE, 255), mapx, mapy, cv2.INTER_NEAREST, borderValue=0) > 0
    frame = np.where(inside, 40 + out.astype(np.float32) * 160 / 255, rng.normal(70, 6, out.shape))
    frame = cv2.GaussianBlur(frame.astype(np.float32), (0, 0), 0.8) + rng.normal(0, 3, frame.shape)
    ok, jpg = cv2.imencode(".jpg", np.clip(frame, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 80])
    return cv2.imdecode(jpg, cv2.IMREAD_GRAYSCALE)


def card_to_px(R, t, pts):
    obj = np.column_stack([pts, np.zeros(len(pts))])
    px, _ = cv2.projectPoints(obj, cv2.Rodrigues(R)[0], t, TL.K_TRUE, TL.D_TRUE)
    return px.reshape(-1, 2)


def in_frame(px):
    return (px[:, 0] >= 0) & (px[:, 0] < W) & (px[:, 1] >= 0) & (px[:, 1] < H)


# (card middle in px, depth mm, camera tilt (rx, ry) rad, card turn rad)
CASES = [
    ((960, 540), 920, (0.00, 0.00), 0.00),
    ((960, 540), 920, (0.05, -0.03), 0.05),
    ((960, 540), 920, (-0.10, 0.06), np.pi / 2),
    ((640, 560), 920, (0.04, 0.08), -0.03),
    ((1300, 500), 900, (-0.06, -0.04), np.pi / 2 + 0.04),
]


def measure(lens_est):
    rows = []
    on_card = np.array([[x, y] for x in np.linspace(-25, 165, 9) for y in np.linspace(-25, 215, 9)])
    for i, (c, d, tilt, yaw) in enumerate(CASES):
        R, t = pose(c, d, tilt, yaw)
        frame = draw(R, t, seed=i)
        # card x runs along the mat when yaw ~ 0; with a 90 deg turn the mat runs along card y
        along = np.array([1.0, 0.0]) if abs(np.sin(yaw)) < 0.5 else np.array([0.0, 1.0])
        far = np.array([CARD_MID + along * s + across for s in (-370, 370)
                        for across in (np.array([0, 0]), along[::-1] * 60, -along[::-1] * 60)])
        edge = np.array([CARD_MID + along * s for s in np.arange(-900, 901, 50)])
        row = {"case": i}
        for name, lens in (("none", None), ("lens", lens_est)):
            fit = fit_card(frame, CARD, lens=lens)
            if fit is None:
                row[name] = None
                continue
            errs = []
            for pts in (on_card, far, edge):
                px = card_to_px(R, t, pts)
                keep = in_frame(px)
                back = pixels_to_card_mm(fit.H, px[keep], lens)
                errs.append(float(np.linalg.norm(back - pts[keep], axis=1).max()) if keep.any() else float("nan"))
            edge_px = card_to_px(R, t, edge)
            reach = float(np.abs(((edge - CARD_MID) @ along))[in_frame(edge_px)].max())
            row[name] = (len(fit.tags_found), *errs, reach)
        rows.append(row)
    return rows


class CardWithLens(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        views = [v for v in (lenscal.detect_board(f, i) for i, f in enumerate(TL.make_views())) if v is not None]
        cls.lens, _ = lenscal.calibrate(views, (W, H))
        cls.rows = measure(cls.lens)
        print("\n case  method  tags  on-card mm  ~300 mm beyond mm  frame edge mm (reach mm)")
        for r in cls.rows:
            for name in ("none", "lens"):
                v = r[name]
                if v is None:
                    print(f"  {r['case']}    {name:5s}  card not found")
                else:
                    print(f"  {r['case']}    {name:5s}  {v[0]}     {v[1]:7.3f}      {v[2]:7.3f}            "
                          f"{v[3]:7.3f} ({v[4]:.0f})")

    def test_card_found(self):
        for r in self.rows:
            self.assertIsNotNone(r["lens"], f"case {r['case']}")
            self.assertEqual(r["lens"][0], 4)

    def test_on_card(self):
        for r in self.rows:
            self.assertLessEqual(r["lens"][1], 0.5, f"case {r['case']}")

    def test_300mm_beyond(self):
        for r in self.rows:
            self.assertLessEqual(r["lens"][2], 1.5, f"case {r['case']}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
