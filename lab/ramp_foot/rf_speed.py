import json, numpy as np
S = "lab/out/ramp_foot/"
R = json.load(open(S + "rf_tracks.json"))
BALL = 42.67
for k, tr in R.items():
    T = np.array(tr); t = T[:, 1] - T[0, 1]; x = T[:, 2]; y = T[:, 3]; r = T[:, 4]
    keep = np.abs(r - np.median(r)) < 2.5 * np.median(np.abs(r - np.median(r))) + 1
    mmpp = BALL / (2 * np.median(r[keep]))
    print(f"roll {k}: ball radius {np.median(r[keep]):.1f} px -> {mmpp:.3f} mm/px; start x {x[0]:.0f}")
    line = []
    for tc in np.arange(0.02, min(t[-1] - 0.03, 0.62), 0.04):
        w = np.abs(t - tc) <= 0.03
        cx = np.polyfit(t[w] - tc, x[w], 2); cy = np.polyfit(t[w] - tc, y[w], 2)
        v = np.hypot(cx[1], cy[1]) * mmpp / 1000
        line.append(f"{tc:.2f}:{v:.3f}{'' if abs(cy[1]) < 0.3*abs(cx[1]) else '*'}")
    print("   t:speed m/s ", " ".join(line))
    print("   y px every 10 ms:", np.round(y[:60:2.4].astype(float) if False else y[::3][:25]).astype(int).tolist())

print()
H = {"10.79": 1, "16.38": 1, "23.92": 1, "29.77": 2.5, "36.63": 2.5, "43.54": 2.5, "50.75": 4}
out = {}
for k, tr in R.items():
    T = np.array(tr); t = T[:, 1] - T[0, 1]; x = T[:, 2]; y = T[:, 3]; r = T[:, 4]
    keep = np.abs(r - np.median(r)) < 2.5 * np.median(np.abs(r - np.median(r))) + 1
    mmpp = BALL / (2 * np.median(r[keep]))
    floor_y = np.median(y[-40:])
    land = t[np.nonzero(y > floor_y - 3)[0][0]]
    res = []
    for a0, a1 in [(0.06, 0.16), (0.16, 0.26), (0.26, 0.36)]:
        w = (t >= land + a0) & (t <= land + a1)
        if w.sum() < 15: res.append(None); continue
        s = np.hypot(x[w] - x[w][0], y[w] - y[w][0]) * mmpp
        c = np.polyfit(t[w] - t[w].mean(), s, 2)
        res.append((c[1] / 1000, 2 * c[0] / 1000))
    hop = floor_y - y[(t > land) & (t < land + 0.08)].min()
    out[k] = res
    print(f"roll {k} ({H[k]} in): landed {land:.3f} s, hop {hop:.1f} px; speed (m/s) / accel (m/s^2) at +0.06-0.16, +0.16-0.26, +0.26-0.36 s: " +
          "  ".join("--" if q is None else f"{q[0]:.3f}/{q[1]:+.2f}" for q in res))
