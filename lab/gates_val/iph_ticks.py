"""Milestone 7 live gate validation (2026-12-24): tick/line crossing points in the iPhone side view (putts_gate.mov),
method of lab/live_val/iph_ticks.py. Boxes read off zoomed crops of the empty-mat median. 9' near is cut off at
the picture's left edge (not used); 7' is behind the webcam tripod pole."""
import sys
import cv2, numpy as np
S = sys.argv[1] if len(sys.argv) > 1 else "lab/out/gates_live/"  # session folder (part 2: lab/out/gates_live/part2/)
med = np.load(S + "iph_med.npy")
g = cv2.cvtColor(med, cv2.COLOR_BGR2GRAY)
th = cv2.subtract(g, cv2.morphologyEx(g, cv2.MORPH_OPEN, np.ones((15, 15), np.uint8)))
def fitline(x0, x1, y0, y1):
    sub = th[y0:y1, x0:x1].astype(float)
    t = np.percentile(sub, 85)
    ys, xs = np.nonzero(sub > max(t, 25))
    xs = xs + x0; ys = ys + y0; w = th[ys, xs].astype(float)
    m = np.array([np.average(xs, weights=w), np.average(ys, weights=w)])
    C = np.cov(np.c_[xs - m[0], ys - m[1]].T, aweights=w)
    return m, np.linalg.eigh(C)[1][:, -1], len(xs)
def inter(a, b):
    (p, u), (q, v) = a[:2], b[:2]
    s = np.linalg.solve(np.c_[u, -v], q - p)
    return p + s[0] * u
T = {  # name: (tick box x0,x1,y0,y1), (line box beside the tick)
 "9' far":  ((88, 132, 553, 592), (140, 470, 560, 582)),
 "8' far":  ((482, 516, 546, 582), (540, 700, 550, 570)),
 "8' near": ((420, 462, 620, 665), (470, 700, 628, 650)),
 "6' far":  ((1255, 1283, 525, 560), (1300, 1500, 530, 548)),
 "6' near": ((1293, 1325, 595, 632), (1340, 1500, 600, 620)),
 "5' far":  ((1640, 1685, 518, 550), (1450, 1630, 527, 543)),
 "5' near": ((1715, 1780, 585, 625), (1500, 1700, 596, 614)),
}
T2 = {  # part 2 (putts_gate2.mov): the phone had moved; 9' near hidden by something dark at the left edge
 "9' far":  ((50, 102, 550, 588), (120, 400, 565, 585)),
 "8' far":  ((415, 458, 566, 600), (475, 640, 578, 596)),
 "8' near": ((342, 395, 620, 660), (410, 560, 633, 652)),
 "6' far":  ((1150, 1176, 588, 625), (1190, 1500, 600, 626)),
 "6' near": ((1166, 1196, 645, 685), (1220, 1500, 660, 682)),
 "5' far":  ((1510, 1556, 604, 636), (1580, 1840, 616, 636)),
 "5' near": ((1572, 1625, 662, 700), (1640, 1840, 680, 698)),
}
T3 = {  # part 3 (putts_gate3.mov, live gates mode): phone moved again; 5' near cut off at the right edge; a white
       # cable crosses the near line just right of 9' (its line box starts past the cable)
 "9' far":  ((322, 368, 550, 588), (385, 660, 562, 580)),
 "9' near": ((230, 292, 612, 652), (355, 620, 628, 644)),
 "8' far":  ((675, 710, 550, 588), (720, 880, 558, 575)),
 "8' near": ((620, 665, 612, 655), (680, 880, 625, 642)),
 "6' far":  ((1405, 1442, 543, 582), (1470, 1800, 553, 570)),
 "6' near": ((1443, 1485, 608, 655), (1520, 1850, 621, 638)),
 "5' far":  ((1795, 1852, 540, 580), (1500, 1780, 554, 570)),
}
if "part2" in S:
    T = T2
elif "part3" in S:
    T = T3
out = {}
for k, (tb, lb) in T.items():
    tk = fitline(*tb); ln = fitline(*lb)
    p = inter(tk, ln); out[k] = p
    print(f"{k}: ({p[0]:7.1f}, {p[1]:6.1f})  tick px {tk[2]}, line px {ln[2]}")
np.save(S + "iph_ticks.npy", out, allow_pickle=True)
vis = med.copy()
for k, p in out.items(): cv2.circle(vis, (int(round(p[0])), int(round(p[1]))), 7, (0, 0, 255), 2)
cv2.imwrite(S + "iph_ticks.jpg", vis[480:720, 0:1920])
