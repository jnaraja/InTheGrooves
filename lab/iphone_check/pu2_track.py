import cv2, numpy as np
S = "lab/out/iphone_check/"
cap = cv2.VideoCapture("data/clips/putts_iphone2.mov")
Y0, Y1 = 544, 764
m = np.load(S + "pu2_med.npy")[Y0:Y1].astype(np.int16)
out = []; i = 0
while True:
    ok, f = cap.read()
    if not ok: break
    t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0
    c = f[Y0:Y1].astype(np.int16)
    d = np.abs(c - m).max(axis=2)
    mask = ((d > 35) & (c.min(axis=2) > 110)).astype(np.uint8)
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    n, lab, st, cen = cv2.connectedComponentsWithStats(mask)
    best = None
    for k in range(1, n):
        x, y, w, h, a = st[k]
        cyf = y + Y0 + h / 2
        if a > 400 and 40 < w < 110 and 40 < h < 110 and 0.7 < w / h < 1.5 and 614 < cyf < 724 and a > 0.55 * w * h and (best is None or a > best[4]):
            best = (x, y + Y0, w, h, a)
    if best: out.append([i, t, *map(float, best)])
    i += 1
np.save(S + "pu2_ball.npy", np.array(out)); print(i, "frames,", len(out), "with ball")
