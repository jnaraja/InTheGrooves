"""Milestone 7 live gate validation (2026-12-24): gate 1'->3' times vs iPhone 240 fps slow motion.

Rule (set in the Milestone 7 plan, 2026-12-22): live 1'->3' within 2% of the iPhone on >= 8 putts that reach
3 ft + 10 cm and are seen at both gates.
Clips: overhead 2026-12-25T035743Z_putts-gate (OBSBOT 1080p60), iPhone data/clips/putts_gate.mov, calibration from
card clip 2026-12-25T034246Z. The live readout ran in painted-lines mode during this session, so the gate times
here come from live-sim (the recording fed through LivePuttTimer in gates mode: the live code, not live capture).

Method of lab/live_val/compare.py: phone pose from 7 tick points (solvePnP, f in 1400/1460/1550 px); each gate
point (where the overhead positions cross 304.8 / 914.4 mm from the start) projected 21.3 mm up into the iPhone
picture; iPhone time = when the ball's image centre passes that column (quadratic over nearby samples). Clock:
offset found from all 1' crossings (most common difference), then slope and offset fitted on them.
"""
import json, re, sys
sys.path.insert(0, "lab")
import numpy as np, cv2
from ballmm import ball_on_mat_mm
from matcal import pixels_to_mat_mm

S = sys.argv[1] if len(sys.argv) > 1 else "lab/out/gates_live/"  # session folder; part 2: lab/out/gates_live/part2/
cal = json.load(open("lab/out/2026-12-25T034246Z_card/matcal.json"))
G1, G2 = 304.8, 914.4
R_MM = 42.67 / 2
FOCALS = (1400, 1460, 1550)

# overhead foot lines (checker only). putt-check found 7' twice (x 972 and 977), so its labels from 6' on are one
# foot off: the lines labelled 5' and 4' are really 6' and 5' (x 1414, 1864; the picture ends just past 5').
txt = open(S + "puttcheck_local.txt").read()
found = {}
for m in re.finditer(r"(\d)' x [\d.]+ \(top ([\d.]+),([\d.]+) bottom ([\d.]+),([\d.]+)\)", txt):
    found[int(m.group(1))] = pixels_to_mat_mm(cal, np.array([[float(m.group(2)), float(m.group(3))],
                                                             [float(m.group(4)), float(m.group(5))]]))
# part 2 (2026-12-25T044316Z): lines found correctly, 9' to 5'
lines = {9: found[9], 8: found[8], 6: found[5], 5: found[4]} if 4 in found else {k: found[k] for k in (9, 8, 6, 5)}

live = []
for m in re.finditer(r"gate putt (\d+): frames (\d+)-(\d+)\s+rolled (\d+) mm\s+1'->3' (\S+) s", open(S + "livesim.txt").read()):
    live.append(dict(n=int(m.group(1)), a=int(m.group(2)), b=int(m.group(3)), rolled=int(m.group(4)),
                     dt=None if m.group(5) == "-" else float(m.group(5))))
pc = {}
for m in re.finditer(r"gate putt (\d+): frames (\d+)-(\d+) .*?1' at (\S+) s\s+1'->3' (\S+) s.*?start ([-\d.]+),([-\d.]+) mm", txt):
    pc[int(m.group(2))] = dict(t1=None if m.group(4) == "-" else float(m.group(4)),
                               dt=None if m.group(5) == "-" else float(m.group(5)),
                               start=np.array([float(m.group(6)), float(m.group(7))]))
if len(sys.argv) > 3:  # part 3: the live readout's own gates log (argv[2]) and the overhead clip's frames.csv (argv[3])
    import csv
    pts0 = float(open(sys.argv[3]).readlines()[1].split(",")[2])
    live = []
    for k, row in enumerate(csv.DictReader(open(sys.argv[2]))):
        t1 = float(row["cross_1ft_s"]) - pts0
        m = [a_ for a_, q in pc.items() if q["t1"] is not None and abs(q["t1"] - t1) < 0.05]
        if not m:
            print(f"live putt {k + 1}: no matching putt in the recording (1' at {t1:.3f} s)"); continue
        live.append(dict(n=k + 1, a=m[0], b=m[0] + 200, rolled=int(float(row["travel_mm"])),
                         dt=float(row["time_1to3_s"]) if row["time_1to3_s"] else None))
    print(f"live log: {len(live)} putts matched to the recording")
dump = np.loadtxt(S + "local_vpeak.csv", delimiter=",")
fr = dump[:, 0].astype(int); P = ball_on_mat_mm(cal, dump[:, 1:3])


def gate_point(a, b, p0, g):
    s_ = (fr >= a) & (fr <= b + 60); Q = P[s_]
    d = np.hypot(*(Q - p0).T); j = np.nonzero((d[:-1] < g) & (d[1:] >= g))[0]
    if not len(j): return None
    j = j[0]; f = (g - d[j]) / (d[j + 1] - d[j]); return Q[j] + f * (Q[j + 1] - Q[j])


tk = np.load(S + "iph_ticks.npy", allow_pickle=True).item()
obj, img = [], []
for ft in (9, 8, 6, 5):
    for j, side in [(1, "near"), (0, "far")]:  # phone on the webcam-tripod side = bottom of the overhead picture
        if f"{ft}' {side}" in tk:
            obj.append([*lines[ft][j], 0.0]); img.append(tk[f"{ft}' {side}"])
obj = np.array(obj, float); img = np.array(img, float)


def pose(f):
    K = np.array([[f, 0, 960], [0, f, 540], [0, 0, 1.0]])
    ok, rv, tv = cv2.solvePnP(obj, img, K, None, flags=cv2.SOLVEPNP_ITERATIVE)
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
    if not len(r): return None
    return float(r[np.argmin(abs(r - T[j]))])


def all_cross(xq):
    j = np.nonzero((icx[:-1] < xq) & (icx[1:] >= xq) & (np.diff(it) < 0.02))[0]
    return it[j]


for f in FOCALS:
    K, rv, tv, e, C, up = pose(f)
    print(f"f {f}: tick residual max {np.abs(e).max():.2f} px, phone at {np.round(C, 0)} mm (mat frame)")

rows = []
for lv in live:
    p = pc.get(lv["a"])
    if p is None or p["t1"] is None:
        continue
    rows.append(dict(lv, t1=p["t1"], pc=p["dt"], p1=gate_point(lv["a"], lv["b"], p["start"], G1),
                     p2=gate_point(lv["a"], lv["b"], p["start"], G2)))
# clock: most common (iPhone - camera) difference over all 1' crossings, then a line through the matched ones
diffs = np.concatenate([all_cross(column(1460, r["p1"])) - r["t1"] for r in rows if r["p1"] is not None])
hist, edges = np.histogram(diffs, bins=np.arange(diffs.min(), diffs.max() + 0.1, 0.05))
off0 = edges[hist.argmax()] + 0.025
c1 = [(r["t1"], iph_cross(r["t1"] + off0 - 0.2, r["t1"] + off0 + 0.2, column(1460, r["p1"]))) for r in rows
      if r["p1"] is not None]
c1 = np.array([q for q in c1 if q[1] is not None])
cl = np.polyfit(c1[:, 0], c1[:, 1], 1)
print(f"clock: first guess offset {off0:.3f} s ({hist.max()} of {len(rows)} putts agree); iPhone = {cl[0]:.6f} x camera "
      f"+ {cl[1]:.3f} s on {len(c1)} putts; 1' residuals ms {np.round((c1[:, 1] - np.polyval(cl, c1[:, 0])) * 1000, 1).tolist()}")
print()
print(("putt  rolled  live 1'->3'      putt-check" if len(sys.argv) > 3 else "putt  rolled  live-sim 1'->3'  putt-check")
      + "  iPhone (f1460)   live vs iPhone: f1400   f1460   f1550")
worst, n_ok, n_scored, out = 0.0, 0, 0, []
for r in rows:
    if r["dt"] is None:
        print(f"{r['n']:4d}   {r['rolled']:5d}   not timed (stopped before 3 ft + 10 cm)"); continue
    ip = {}
    for f in FOCALS:
        ts = np.polyval(cl, r["t1"])
        i1 = iph_cross(ts - 0.15, ts + 0.15, column(f, r["p1"]))
        i2 = iph_cross(ts + 0.1, ts + 3.0, column(f, r["p2"]))
        ip[f] = (i2 - i1) / cl[0] if i1 and i2 else None
    if ip[1460] is None:
        print(f"{r['n']:4d}   {r['rolled']:5d}   live {r['dt']:.4f}  iPhone: ball not seen at a gate"); continue
    d = {f: (r["dt"] - v) / v * 100 if v else None for f, v in ip.items()}
    n_scored += 1; ok = all(v is not None and abs(v) <= 2 for v in d.values()); n_ok += ok
    worst = max(worst, max(abs(v) for v in d.values() if v is not None))
    print(f"{r['n']:4d}   {r['rolled']:5d}      {r['dt']:.4f}       {r['pc']:.4f}      {ip[1460]:.4f}         "
          + "  ".join(f"{d[f]:+6.2f}%" if d[f] is not None else "   -   " for f in FOCALS))
    out.append(dict(putt=r["n"], live=r["dt"], puttcheck=r["pc"], iphone=ip, diff_pct=d))
print()
print(f"scored {n_scored} putts (reached 3 ft + 10 cm, seen at both gates); within 2% at all three focal lengths: "
      f"{n_ok}; worst {worst:.2f}%")
print("rule: >= 8 putts, every one within 2% ->",
      "PASS" if n_scored >= 8 and n_ok == n_scored else ("FAIL" if n_ok < n_scored else "INCOMPLETE (too few putts)"))
json.dump(out, open(S + "compare.json", "w"), indent=1, default=float)
