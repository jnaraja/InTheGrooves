"""Milestone 7 live gate validation (2026-12-24): ball centre in every frame of the iPhone 240 fps side view
(data/clips/putts_gate.mov), method of lab/live_val/iph_track.py: difference from the empty-mat median, white,
round, on the mat strip, except that the background is the frame 0.5 s earlier (the light on the mat drifts during
the session, and balls rest at the start and near 5' long enough to spoil a median or percentile picture; a ball
moving at a gate is always clear of where it was 0.5 s before). The webcam tripod (pole and legs) stands between the phone and the mat around 7', so the
ball is hidden there; 8' and 6' are clear."""
import cv2, numpy as np
S = "lab/out/gates_live/"
cap = cv2.VideoCapture("data/clips/putts_gate.mov")
Y0, Y1 = 440, 720
LAG = 120  # frames (0.5 s at 240 fps)
ring = []
out = []; i = 0
while True:
    ok, f = cap.read()
    if not ok: break
    t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0
    c = f[Y0:Y1].astype(np.int16)
    ring.append(c)
    if len(ring) <= LAG:
        i += 1; continue
    m = ring.pop(0)
    d = np.abs(c - m).max(axis=2)
    mask = ((d > 35) & (c.min(axis=2) > 110)).astype(np.uint8)
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    n, lab, st, cen = cv2.connectedComponentsWithStats(mask)
    best = None
    for k in range(1, n):
        x, y, w, h, a = st[k]
        cyf = y + Y0 + h / 2
        if a > 400 and 30 < w < 110 and 30 < h < 110 and 0.7 < w / h < 1.5 and 500 < cyf < 680 and a > 0.55 * w * h \
                and (best is None or a > best[4]):
            best = (x, y + Y0, w, h, a)
    if best: out.append([i, t, *map(float, best)])
    i += 1
np.save(S + "iph_ball.npy", np.array(out)); print(i, "frames,", len(out), "with ball")
