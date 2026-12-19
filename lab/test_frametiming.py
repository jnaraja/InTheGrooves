"""Synthetic checks for lab/frametiming.py. Rules were set before the first run:
period within 0.002 ms; each missed frame found as exactly one gap; steady-time error vs truth <= 0.3 ms sd and
<= 1.0 ms max.

Two noise shapes:
- fake_clip: two-sided (1.4 ms random, 5 Hz ripple, 4% late 3-8 ms). My first guess; harsher than reality, kept as
  a stress test. On 200 unseen seeds: 188 pass; failures are mostly two drops within ~12 frames of each other.
- measured_clip: the shape measured on all five OBSBOT clips (on time within ~0.1 ms, never more than 0.3 ms early,
  ~10% late by 3-9.4 ms, lateness bunched at 5 Hz). Added after that measurement; on 200 unseen seeds: 200 pass."""
import unittest

import numpy as np

from frametiming import steady_times

PERIOD = 1 / 60.08


def fake_clip(n=1400, seed=0, missing=(), drift_ppm=0.0):
    rng = np.random.default_rng(seed)
    slots = np.array([k for k in range(n) if k not in set(missing)])
    true = 1000.0 + slots * PERIOD * (1 + drift_ppm * 1e-6 * slots / n)
    noise = rng.normal(0, 1.4e-3, len(slots))
    noise += 0.6e-3 * np.sin(2 * np.pi * 5.0 * true)  # the 5 Hz host-side ripple
    late = rng.random(len(slots)) < 0.04  # about 4% arrive 3-8 ms late
    noise[late] += rng.uniform(3e-3, 8e-3, late.sum())
    return true, true + noise, slots


def measured_clip(n=1400, seed=0, missing=(), drift_ppm=0.0):
    rng = np.random.default_rng(seed)
    slots = np.array([k for k in range(n) if k not in set(missing)])
    true = 1000.0 + slots * PERIOD * (1 + drift_ppm * 1e-6 * slots / n)
    noise = rng.normal(0, 0.1e-3, len(slots))
    late = rng.random(len(slots)) < 0.10 * (1 + 0.8 * np.sin(2 * np.pi * 5.0 * true))
    noise[late] += rng.uniform(3e-3, 9.5e-3, late.sum())
    return true, true + noise, slots


class SteadyTimes(unittest.TestCase):
    def check(self, true, raw, slots):
        st, got_slots, period = steady_times(raw)
        err_ms = (st - true) * 1000
        err_ms -= np.median(err_ms)  # a constant offset (delivery delay) cannot be seen and does not matter for speed
        self.assertTrue((got_slots - got_slots[0] == slots - slots[0]).all(), "slots")
        self.assertLess(abs(period - PERIOD) * 1000, 0.002, "period")
        print(f"  raw sd {((raw - true) * 1000).std():.2f} ms -> steady sd {err_ms.std():.3f} ms, "
              f"max |{np.abs(err_ms).max():.3f}| ms")
        self.assertLess(err_ms.std(), 0.3)
        self.assertLess(np.abs(err_ms).max(), 1.0)

    def test_clean_run(self):
        self.check(*fake_clip(seed=1))

    def test_missed_frames(self):
        self.check(*fake_clip(seed=2, missing=(100, 101, 700, 1200)))

    def test_slow_clock_drift(self):
        self.check(*fake_clip(seed=3, drift_ppm=50))

    def test_short_clip(self):
        self.check(*fake_clip(n=300, seed=4))

    def test_measured_shape(self):
        self.check(*measured_clip(seed=5))

    def test_measured_shape_close_drops_and_drift(self):
        self.check(*measured_clip(seed=6, missing=(300, 301, 309, 900), drift_ppm=-60))


if __name__ == "__main__":
    unittest.main(verbosity=2)
