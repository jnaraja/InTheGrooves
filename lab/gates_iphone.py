"""No-paint gate timing (lab/gates.py) vs iPhone 240 fps slow motion, Milestone 7 step 2 (dev data: the two putt
sessions of Milestone 5, 043522Z + putts_iphone.mov and 050035Z + putts_iphone2.mov, calibration 043201Z).

Rule (set in the plan, 2026-12-22): gate 1'->3' time within 2% of the iPhone on every scoreable putt (the 7 putts
of Milestone 5, and any others that reach 3 ft). Method of lab/live_val/compare.py: phone pose from the 8'/7'/6'
tick points (checker only; the gate timing never uses the paint); each gate point from the overhead is projected
21.3 mm up into the iPhone picture; iPhone time = when the ball's image centre passes that column (either way);
clock slope and offset fitted on the 1' gate crossings.
"""
import csv, json, sys
sys.path.insert(0, "lab")
import numpy as np, cv2
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times
from gates import putts, GATES_MM
S = "lab/out/iphone_check/"
cal = json.load(open("lab/out/2026-12-20T043201Z_card-val/matcal.json"))
SESSIONS = [("2026-12-20T043522Z_putts-iphone", "pu", 13.3), ("2026-12-20T050035Z_putts-iphone2", "pu2", 5.3)]
R_MM = 42.67 / 2
G1, G2 = GATES_MM
FOCALS = (1400, 1460, 1550)
all_d, scored, ok_n = [], 0, 0
for clip, tag, off0 in SESSIONS:
    times, _, _ = steady_times(load_pts(f"data/clips/{clip}.frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{clip}/detections_vpeak.csv")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    pp = putts(rows, times)
    lines = [np.array(l) for l in json.load(open(S + f"{tag}_lines.json"))["lines"]]
    tk = np.load(S + f"ticks_{tag}.npy", allow_pickle=True).item()
    obj, img = [], []
    for k, nm in [(1, "8'"), (2, "7'"), (3, "6'")]:
        for j, side in [(1, "near"), (0, "far")]:
            obj.append([*lines[k][j], 0.0]); img.append(tk[f"{nm} {side}"])
    obj = np.array(obj, float); img = np.array(img, float)
    def column(f, p):
        K = np.array([[f, 0, 960], [0, f, 540], [0, 0, 1.0]])
        ok, rv, tv = cv2.solvePnP(obj, img, K, None, flags=cv2.SOLVEPNP_IPPE)
        ok, rv, tv = cv2.solvePnP(obj, img, K, None, rv, tv, True, cv2.SOLVEPNP_ITERATIVE)
        up = np.sign((-cv2.Rodrigues(rv)[0].T @ tv.ravel())[2])
        return float(cv2.projectPoints(np.array([[*p, up * R_MM]]), rv, tv, K, None)[0].reshape(-1)[0])
    a = np.load(S + f"{tag}_ball.npy"); it = a[:, 1]; icx = a[:, 2] + a[:, 4] / 2
    def iph_cross(t_lo, t_hi, xq):
        s_ = (it > t_lo) & (it < t_hi); T, X = it[s_], icx[s_]
        j = np.nonzero(((X[:-1] < xq) & (X[1:] >= xq)) | ((X[:-1] > xq) & (X[1:] <= xq)))[0]
        if not len(j): return None
        j = j[0]
        if T[j + 1] - T[j] > 0.02: return None
        w = slice(max(0, j - 6), j + 8)
        if len(T[w]) < 8 or T[w][-1] - T[w][0] > 0.1: return None
        c = np.polyfit(T[w], X[w], 2); r = np.roots(c - [0, 0, xq]); r = r[np.isreal(r)].real
        return float(r[np.argmin(abs(r - T[j]))])
    t0 = times[0]
    c1 = [(p["cross"][G1] - t0, iph_cross(p["cross"][G1] - t0 + off0 - 1.5, p["cross"][G1] - t0 + off0 + 1.5,
                                          column(1460, p["points"][G1]))) for p in pp if G1 in p["cross"]]
    c1 = np.array([q for q in c1 if q[1] is not None])
    cl = np.polyfit(c1[:, 0], c1[:, 1], 1)
    res = c1[:, 1] - np.polyval(cl, c1[:, 0])
    print(f"== {clip}: clock iPhone = {cl[0]:.6f} x overhead + {cl[1]:.3f} s; 1' gate residuals ms "
          f"{np.round(res * 1000, 1).tolist()}")
    for k, p in enumerate(pp):
        if p["dt"] is None:
            continue
        ip = {}
        for f in FOCALS:
            ts = np.polyval(cl, p["cross"][G1] - t0)
            i1 = iph_cross(ts - 0.3, ts + 0.3, column(f, p["points"][G1]))
            i2 = iph_cross(ts - 0.1, ts + 2.5, column(f, p["points"][G2]))
            ip[f] = (i2 - i1) / cl[0] if i1 and i2 else None
        dirn = "back" if p["points"][G2][1] < p["points"][G1][1] and abs(p["points"][G2][1] - p["points"][G1][1]) > abs(p["points"][G2][0] - p["points"][G1][0]) else ""
        if ip[1460] is None:
            print(f"  putt {k + 1:2d} (frame {p['first']}): 1'->3' {p['dt']:.4f} s; iPhone: ball not seen at a gate"); continue
        d = {f: 100 * (p["dt"] / v - 1) for f, v in ip.items() if v}
        scored += 1; ok = all(abs(v) <= 2 for v in d.values()) and len(d) == 3; ok_n += ok
        all_d += list(d.values())
        print(f"  putt {k + 1:2d} (frame {p['first']}): gates {p['dt']:.4f} s  iPhone {ip[1460]:.4f} s  "
              + "  ".join(f"f{f} {d[f]:+.2f}%" for f in FOCALS if f in d) + f"  speed at 1' {p['v1'] or float('nan'):.2f}"
              + (f"  start ({p['start_mm'][0]:.0f}, {p['start_mm'][1]:.0f}) mm" ))
print()
print(f"scored {scored} putts; within 2% at all three focal lengths: {ok_n}; worst {max(abs(v) for v in all_d):.2f}%")
print("rule: every scoreable putt within 2% ->", "PASS" if scored >= 7 and ok_n == scored else "FAIL")
