"""Live readout validation (Milestone 6, 2026-12-22): live 8'->6' times vs iPhone 240 fps slow motion.

Rule (set before, 2026-12-20): live 8'->6' within 2% of the iPhone on >= 8 fresh putts past 6'.
Clips: overhead 2026-12-22T041016Z_live-putts (recorded while the live readout ran), live log
data/live/2026-12-22T041008Z_putts.csv, iPhone data/clips/live_putts.mov, calibration card clip 035438Z.

Method as lab/iphone_check/pu2_cmp.py: phone pose from the 6 tick points (solvePnP, f in 1400/1460/1550 px);
for each putt, the overhead crossing point of 8' and 6' (from putt-check --local --subpixel vpeak positions) is
projected 21.3 mm up (ball centre) into the iPhone picture; iPhone time = when the ball's image centre passes that
column (quadratic over nearby samples). Clock offset iPhone - camera fitted on the 8' crossings (slope and offset).
"""
import csv, json, re, sys
sys.path.insert(0, "lab")
import numpy as np, cv2
from ballmm import ball_on_mat_mm
from matcal import pixels_to_mat_mm
S = "lab/out/live_val/"
cal = json.load(open("lab/out/2026-12-22T035438Z_card/matcal.json"))
pts0 = float(open("data/clips/2026-12-22T041016Z_live-putts.frames.csv").readlines()[1].split(",")[2])
txt = open(S + "puttcheck_local.txt").read()
lines = {}
for m in re.finditer(r"(\d)' x [\d.]+ \(top ([\d.]+),([\d.]+) bottom ([\d.]+),([\d.]+)\)", txt):
    lines[int(m.group(1))] = pixels_to_mat_mm(cal, np.array([[float(m.group(2)), float(m.group(3))],
                                                             [float(m.group(4)), float(m.group(5))]]))
pc = [dict(a=int(m.group(1)), b=int(m.group(2)), dt=None if m.group(3) == "-" else float(m.group(3)))
      for m in re.finditer(r"frames (\d+)-(\d+) .*?8'->6' (\S+) s", txt)]
live = list(csv.DictReader(open("data/live/2026-12-22T041008Z_putts.csv")))
dump = np.loadtxt(S + "local_vpeak.csv", delimiter=",")
fr = dump[:, 0].astype(int); P = ball_on_mat_mm(cal, dump[:, 1:3])
along = lines[5].mean(0) - lines[8].mean(0); along /= np.linalg.norm(along)

def crossing_point(a, b, ft):
    s_ = (fr >= a) & (fr <= b); Q = P[s_]
    ln = lines[ft]; u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0]); n = np.array([u[1], -u[0]]); n *= np.sign(n @ along)
    d = (Q - ln[0]) @ n; j = np.nonzero((d[:-1] < 0) & (d[1:] >= 0))[0]
    if not len(j): return None
    j = j[0]; f = -d[j] / (d[j + 1] - d[j]); return Q[j] + f * (Q[j + 1] - Q[j])

tk = np.load(S + "iph_ticks.npy", allow_pickle=True).item()
obj, img = [], []
for ft in (8, 7, 6):
    for j, side in [(1, "near"), (0, "far")]:  # phone on the carpet side = bottom of the overhead picture
        obj.append([*lines[ft][j], 0.0]); img.append(tk[f"{ft}' {side}"])
obj = np.array(obj, float); img = np.array(img, float)
R_MM = 42.67 / 2
def pose(f):
    K = np.array([[f, 0, 960], [0, f, 540], [0, 0, 1.0]])
    ok, rv, tv = cv2.solvePnP(obj, img, K, None, flags=cv2.SOLVEPNP_IPPE)
    ok, rv, tv = cv2.solvePnP(obj, img, K, None, rv, tv, True, cv2.SOLVEPNP_ITERATIVE)
    e = cv2.projectPoints(obj, rv, tv, K, None)[0].reshape(-1, 2) - img
    R = cv2.Rodrigues(rv)[0]; C = -R.T @ tv.ravel()
    return K, rv, tv, e, C, np.sign(C[2])
def column(f, p):
    K, rv, tv, e, C, up = pose(f)
    return float(cv2.projectPoints(np.array([[*p, up * R_MM]]), rv, tv, K, None)[0].reshape(-1)[0])

a = np.load(S + "iph_ball.npy"); it = a[:, 1]; icx = a[:, 2] + a[:, 4] / 2
def iph_cross(t_lo, t_hi, xq):
    s_ = (it > t_lo) & (it < t_hi); T, X = it[s_], icx[s_]
    j = np.nonzero((X[:-1] < xq) & (X[1:] >= xq))[0]
    if not len(j): return None
    j = j[0]
    if T[j + 1] - T[j] > 0.02: return None  # ball not seen right at the line
    w = slice(max(0, j - 6), j + 8)
    if len(T[w]) < 8 or T[w][-1] - T[w][0] > 0.1: return None
    c = np.polyfit(T[w], X[w], 2); r = np.roots(c - [0, 0, xq]); r = r[np.isreal(r)].real
    return float(r[np.argmin(abs(r - T[j]))])

for f in (1400, 1460, 1550):
    K, rv, tv, e, C, up = pose(f)
    print(f"f {f}: tick residual max {np.abs(e).max():.2f} px, phone at {np.round(C, 0)} mm (mat frame)")

# clock: iPhone time ~ camera time + OFF; start from the file creation times (16 s), then fit on 8' crossings
OFF0 = 16.0
rows = []
for k, (p, lv) in enumerate(zip(pc, live)):
    t8 = float(lv["cross_8ft_s"]) - pts0 if lv["cross_8ft_s"] else None
    t6 = float(lv["cross_6ft_s"]) - pts0 if lv["cross_6ft_s"] else None
    p8, p6 = crossing_point(p["a"], p["b"], 8), crossing_point(p["a"], p["b"], 6)
    rows.append(dict(n=k + 1, t8=t8, t6=t6, live=float(lv["time_8to6_s"]) if lv["time_8to6_s"] else None,
                     pc=p["dt"], p8=p8, p6=p6))
c8 = [(r["t8"], iph_cross(r["t8"] + OFF0 - 1.5, r["t8"] + OFF0 + 1.5, column(1460, r["p8"]))) for r in rows if r["p8"] is not None]
c8 = np.array([q for q in c8 if q[1] is not None])
cl = np.polyfit(c8[:, 0], c8[:, 1], 1)
print(f"clock: iPhone = {cl[0]:.6f} x camera + {cl[1]:.3f} s; 8' residuals ms "
      f"{np.round((c8[:, 1] - np.polyval(cl, c8[:, 0])) * 1000, 1).tolist()}")
print()
print("putt  speed@8'  live 8'->6'  putt-check  iPhone (f1460)   live vs iPhone: f1400   f1460   f1550")
worst, n_ok, n_scored = 0.0, 0, 0
out = []
for r in rows:
    if r["live"] is None or r["p6"] is None:
        print(f"{r['n']:4d}   live: not timed (stopped before 6')"); continue
    ip = {}
    for f in (1400, 1460, 1550):
        ts = np.polyval(cl, r["t8"])
        i8 = iph_cross(ts - 0.3, ts + 0.3, column(f, r["p8"]))
        i6 = iph_cross(ts - 0.1, ts + 2.5, column(f, r["p6"]))
        ip[f] = (i6 - i8) / cl[0] if i8 and i6 else None
    if ip[1460] is None:
        print(f"{r['n']:4d}   live {r['live']:.4f}  iPhone: ball not seen at 8' or 6'"); continue
    d = {f: (r["live"] - v) / v * 100 if v else None for f, v in ip.items()}
    n_scored += 1; ok = all(v is not None and abs(v) <= 2 for v in d.values()); n_ok += ok
    worst = max(worst, max(abs(v) for v in d.values() if v is not None))
    sp = [l for l in live if l][r["n"] - 1]["speed_at_8ft_mps"]
    print(f"{r['n']:4d}   {float(sp):5.2f}    {r['live']:.4f}      {r['pc']:.4f}     {ip[1460]:.4f}          "
          + "  ".join(f"{d[f]:+6.2f}%" if d[f] is not None else "   -   " for f in (1400, 1460, 1550)))
    out.append(dict(putt=r["n"], live=r["live"], puttcheck=r["pc"], iphone=ip, diff_pct=d))
print()
print(f"scored {n_scored} putts past 6'; within 2% at all three focal lengths: {n_ok}; worst {worst:.2f}%")
print("rule: >= 8 putts, every one within 2% ->", "PASS" if n_scored >= 8 and n_ok == n_scored else "FAIL")
json.dump(out, open(S + "compare.json", "w"), indent=1, default=float)
