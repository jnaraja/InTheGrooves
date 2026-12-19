"""Synthetic test for lab/balltrack.py: a rendered rolling ball, through the whole chain.

    lab/.venv/bin/python -I lab/test_balltrack.py

Frames are rendered with test_ballrefine's ray caster (made-up lens and camera, ~920 mm up): the ball rolls at
1, 2 and 3 m/s, slowing 0.6 m/s^2, heading 2 deg off the mat's long axis. Each frame averages 4 renders across a
3 ms exposure (motion blur, as measured roughly on 072245Z). Frame stamps carry the measured late-only wobble
(test_frametiming.measured_clip); times come from frametiming.steady_times, as on real clips. The finder's rough
centre is the true one moved by up to 3 px. The mat calibration comes from synthetic card stops (true focal).

Rules, set before the first run, for each speed: launch speed within 1% of the truth; direction within 0.5 deg
(truth expressed in the calibration's frame by mapping the true path's ends through it).
Reported only: the same with the raw stamps.
"""
import os
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import balltrack  # noqa: E402
import ballmm  # noqa: E402
import ballrefine  # noqa: E402
import matcal  # noqa: E402
import test_ballrefine as TB  # noqa: E402
import test_frametiming as TF  # noqa: E402
import test_lenscal as TL  # noqa: E402
import test_matcal as TM  # noqa: E402

DECEL = 600.0        # mm/s^2
HEADING = np.radians(2.0)
EXPOSURE = 0.003
N_FRAMES = 16
START = np.array([-560.0, -20.0])


def run(v0_mm_s, cal, seed):
    true_t, stamps, _ = TF.measured_clip(n=900, seed=seed)
    steady, _, _ = balltrack.steady_times(stamps)
    k0 = 400
    d = np.array([np.cos(HEADING), np.sin(HEADING)])
    rng = np.random.default_rng(seed)

    def where(t):
        return START + d * (v0_mm_s * t - DECEL * t * t / 2)

    mm = []
    for k in range(k0, k0 + N_FRAMES):
        t = true_t[k] - true_t[k0]
        path = [where(t + e) for e in np.linspace(-EXPOSURE / 2, EXPOSURE / 2, 4)]
        frame, true_px = TB.render(where(t), seed=k, blur_path=path)
        rough = true_px + rng.uniform(-2, 2, 2)
        r = ballrefine.refine(frame, *rough, cal=cal)
        if r is None:
            mm.append(None)
            continue
        mm.append(ballmm.ball_on_mat_mm(cal, [[r["x"], r["y"]]])[0])
    ok = [i for i, m in enumerate(mm) if m is not None]
    frames = np.arange(k0, k0 + N_FRAMES)[ok]
    pts = np.array([mm[i] for i in ok])
    res = balltrack.launch(steady[frames], pts)
    raw = balltrack.launch(stamps[frames], pts)
    # truth in the calibration's frame: map the true path's two ends (on the mat) through the calibration
    ends_px = TM.project(np.array([[*where(0.0), 0.0], [*where(0.2), 0.0]]))
    e = matcal.pixels_to_mat_mm(cal, ends_px)
    true_angle = np.degrees(np.arctan2(*(e[1] - e[0])[::-1]))
    true_v0 = v0_mm_s / 1000 - DECEL / 1000 * (true_t[frames[0]] - true_t[k0])  # speed at the first found frame
    return res, raw, true_v0, true_angle, len(ok)


class BallTrack(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        stops = TM.make_stops(0.0, 0.15, seed=3)
        cal = matcal.fit(stops, (TL.W, TL.H), f_px=TL.F)
        cal["camera_height_mm"], cal["below_camera_mm"], _ = matcal.camera_over_mat(stops, cal)
        cls.rows = []
        print("\n speed m/s  frames  launch found  error %   direction err deg   raw stamps: error %")
        for i, v in enumerate((1000.0, 2000.0, 3000.0)):
            res, raw, tv, ta, n = run(v, cal, seed=i)
            err = (res["v0_m_s"] - tv) / tv * 100
            aerr = res["angle_deg"] - ta
            rerr = (raw["v0_m_s"] - tv) / tv * 100
            cls.rows.append((v, err, aerr))
            print(f"   {v/1000:.0f}        {n:2d}     {res['v0_m_s']:.4f}     {err:+6.2f}      {aerr:+6.3f}"
                  f"              {rerr:+6.2f}   (fit rms {res['rms_mm']:.2f} mm)")

    def test_speed(self):
        for v, err, _ in self.rows:
            self.assertLessEqual(abs(err), 1.0, f"{v} mm/s")

    def test_direction(self):
        for v, _, aerr in self.rows:
            self.assertLessEqual(abs(aerr), 0.5, f"{v} mm/s")


if __name__ == "__main__":
    unittest.main(verbosity=2)
