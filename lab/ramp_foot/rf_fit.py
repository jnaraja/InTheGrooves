import cv2, numpy as np, json
S = "lab/out/ramp_foot/"
a = np.load(S + "rf_ball.npy")
ROLLS = [10.79, 16.38, 23.92, 29.77, 36.63, 43.54, 50.75]
cap = cv2.VideoCapture("data/clips/ramp_foot_iphone.mov")
def white(f):
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    m = ((hsv[..., 2] > 150) & (hsv[..., 1] > 45) & (hsv[..., 1] < 170) & (hsv[..., 0] > 90) & (hsv[..., 0] < 125)).astype(np.uint8)
    return cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
def circ(pts):
    A = np.c_[2 * pts, np.ones(len(pts))]; b = (pts ** 2).sum(1)
    c = np.linalg.lstsq(A, b, rcond=None)[0]; return c[0], c[1], np.sqrt(c[2] + c[0] ** 2 + c[1] ** 2)
res = {}
for r0 in ROLLS:
    s = (a[:, 1] >= r0 - 0.01) & (a[:, 1] < r0 + 0.7)
    seed = a[s][0]; x, y = seed[2] + seed[4] / 2, seed[3] + seed[5] / 2
    i0 = int(seed[0]) - 120  # 0.5 s before: ball still on the board
    cap.set(cv2.CAP_PROP_POS_FRAMES, i0)
    # walk forward from the seed backward first: track from i0 using nearest white blob to last position
    track = []; last = None
    for i in range(i0, int(seed[0]) + 240):
        ok, f = cap.read(); t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000
        if i < int(seed[0]) and last is None: continue
        if last is None: last = (x, y)
        X0, Y0 = int(last[0]) - 90, int(last[1]) - 90
        X0, Y0 = max(X0, 0), max(Y0, 0)
        m = white(f[Y0:Y0 + 180, X0:X0 + 180])
        n, lab, st, cen = cv2.connectedComponentsWithStats(m)
        best = None
        for k in range(1, n):
            if st[k][4] > 800:
                d = np.hypot(cen[k][0] + X0 - last[0], cen[k][1] + Y0 - last[1])
                if best is None or d < best[0]: best = (d, k)
        if best is None or best[0] > 60: break
        cs, _ = cv2.findContours((lab == best[1]).astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
        c = max(cs, key=len).reshape(-1, 2).astype(float)
        cy0 = c[:, 1].mean(); top = c[c[:, 1] < cy0 + 0.25 * np.ptp(c[:, 1])]  # drop the shaded bottom
        cx, cyy, rr = circ(top)
        cx += X0; cyy += Y0
        track.append((i, t, cx, cyy, rr)); last = (cx, cyy)
    res[r0] = track
    T = np.array(track)
    print(f"roll {r0}: {len(T)} frames, x {T[0,2]:.0f}->{T[-1,2]:.0f}, radius px median {np.median(T[:,4]):.1f} (sd {T[:,4].std():.1f})")
json.dump({str(k): v for k, v in res.items()}, open(S + "rf_tracks.json", "w"))
