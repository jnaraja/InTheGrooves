import cv2, numpy as np, sys, json
cap = cv2.VideoCapture("data/clips/Iphone_check.mov")
med = np.load("lab/out/iphone_check/iph_strip_med.npy").astype(np.int16)  # rows 440:680
Y0, Y1 = 500, 660
m = med[Y0-440:Y1-440]
out = []
i = 0
while True:
    ok, f = cap.read()
    if not ok: break
    t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0
    c = f[Y0:Y1].astype(np.int16)
    d = np.abs(c - m).max(axis=2)
    bright = c.min(axis=2) > 120  # whitish
    mask = ((d > 40) & bright).astype(np.uint8)
    n, lab, st, cen = cv2.connectedComponentsWithStats(mask)
    best = None
    for k in range(1, n):
        x, y, w, h, a = st[k]
        if a > 300 and 25 < w < 120 and 20 < h < 120:
            if best is None or a > best[4]: best = (x, y, w, h, a, cen[k][0], cen[k][1])
    if best: out.append([i, t, *[float(v) for v in best]])
    i += 1
np.save("lab/out/iphone_check/iph_ball.npy", np.array(out))
print(i, "frames,", len(out), "with ball")
