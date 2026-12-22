"""Synthetic check of lab/gates.py (Milestone 7): a ball at rest, then rolling from it at a known speed with constant
deceleration, in several directions. Rule (set in the plan, 2026-12-22): noise-free 1'->3' time and speed at 1'
within 0.1% of the exact values. Also reported, no rule: the same with 1 mm of position noise per frame."""
import sys
sys.path.insert(0, "lab")
import numpy as np
from gates import putts, GATES_MM

FPS, DECEL = 60.0, 600.0  # mm/s^2, about what the mat gave in Milestone 5
def roll(v0, ang, noise, rng):
    t = np.arange(0, 6, 1 / FPS); start = 1.0
    tt = np.clip(t - start, 0, v0 / DECEL)
    d = v0 * tt - DECEL * tt ** 2 / 2
    p0 = np.array([120.0, -40.0]); u = np.array([np.cos(ang), np.sin(ang)])
    P = p0 + d[:, None] * u + rng.normal(0, noise, (len(t), 2))
    rows = [(i, *P[i]) for i in range(len(t))]
    g1, g2 = GATES_MM
    tg = lambda g: start + (v0 - np.sqrt(v0 ** 2 - 2 * DECEL * g)) / DECEL
    return rows, t, tg(g2) - tg(g1), np.sqrt(v0 ** 2 - 2 * DECEL * g1) / 1000
rng = np.random.default_rng(1)
worst = 0.0
for noise in (0.0, 1.0):
    errs_t, errs_v = [], []
    for v0 in (1150.0, 1400.0, 1800.0):  # stop >= 10 cm past 3 ft (1150: 1102 mm)
        for ang in np.radians([0, 25, 90, 200]):
            for _ in range(1 if noise == 0 else 25):
                rows, t, dt, v1 = roll(v0, ang, noise, rng)
                p = putts(rows, t)
                assert len(p) == 1, len(p)
                errs_t.append(100 * (p[0]["dt"] / dt - 1)); errs_v.append(100 * (p[0]["v1"] / v1 - 1))
    et, ev = np.abs(errs_t), np.abs(errs_v)
    print(f"noise {noise} mm: 1'->3' time max {et.max():.3f}% (rms {np.sqrt(np.mean(et**2)):.3f}%), "
          f"speed at 1' max {ev.max():.3f}% (rms {np.sqrt(np.mean(ev**2)):.3f}%), {len(et)} rolls")
    if noise == 0:
        worst = max(et.max(), ev.max())
print("rule: noise-free within 0.1% ->", "PASS" if worst <= 0.1 else "FAIL")
