import cv2, numpy as np
S = "lab/out/ramp_foot/"
cap = cv2.VideoCapture("data/clips/ramp_foot_iphone.mov")
prev = []; out = []; i = 0
while True:
    ok, f = cap.read()
    if not ok: break
    t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000
    hsv = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)
    white = ((hsv[..., 2] > 170) & ((hsv[..., 1] < 40) | ((hsv[..., 1] < 140) & (hsv[..., 0] > 90) & (hsv[..., 0] < 125)))).astype(np.uint8)
    g = cv2.cvtColor(f, cv2.COLOR_BGR2GRAY)
    if len(prev) == 6:
        mv = (cv2.absdiff(g, prev[0]) > 25).astype(np.uint8)
        m = cv2.morphologyEx(white & cv2.dilate(mv, np.ones((9, 9), np.uint8)), cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
        n, lab, st, cen = cv2.connectedComponentsWithStats(m)
        for k in range(1, n):
            x, y, w, h, a = st[k]
            if 45 < w < 130 and 45 < h < 130 and a > 0.5 * w * h and 0.6 < w / h < 1.7:
                out.append([i, t, x, y, w, h, a])
        prev.pop(0)
    prev.append(g); i += 1
np.save(S + "rf_ball.npy", np.array(out, float)); print(i, "frames", len(out), "blobs")
