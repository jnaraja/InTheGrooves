"""Swift putt timing (putt-check) vs the Python rough-centre method. Milestone 6, 2026-12-20.

    lab/.venv/bin/python -I lab/putt_parity.py

Rules, set before the first run:
  (1) putt-check full search vs Python (Python detections.csv, same calibration file): every putt's 8'->6' time
      within 0.2%; the foot lines' tick centres within 1 px.
  (2) putt-check --local (the live following window) vs putt-check full search: 8'->6' times within 0.2%.
Reported only: speed at 8' (Swift vs Python), and the putts found by each.
"""
import csv, json, os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from ballmm import ball_on_mat_mm
from frametiming import load_pts, steady_times
from matcal import pixels_to_mat_mm
from matmarks import clean_mat, find_marks

TOOL = "apps/GrooveLab/.build/release/putt-check"
CLIPS = [("2026-12-20T043522Z_putts-iphone", "2026-12-20T043201Z_card-val"),
         ("2026-12-20T050035Z_putts-iphone2", "2026-12-20T043201Z_card-val"),
         ("2026-12-20T000904Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T002414Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T012216Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev"),
         ("2026-12-20T014813Z_exposure-set-to-1-500", "2026-12-19T233040Z_card-dev")]


SUB = sys.argv[sys.argv.index("--subpixel") + 1] if "--subpixel" in sys.argv else "none"
DET = "detections.csv" if SUB == "none" else f"detections_{SUB}.csv"
print("ball centre:", SUB)


def python_putts(clip, cal):
    times, _, _ = steady_times(load_pts(f"data/clips/{clip}.frames.csv"))
    r = json.load(open(f"data/clips/{clip}.json"))["matRegion"]
    marks, _ = find_marks(clean_mat(f"data/clips/{clip}.mov", n=40), (r["x"], r["y"], r["width"], r["height"]))
    first = 9 if marks[0]["x_mid"] < 150 else 8
    lines = {first - i: pixels_to_mat_mm(cal, np.array([m["top"], m["bottom"]], float)) for i, m in enumerate(marks)}
    ends = [lines[k].mean(0) for k in sorted(lines, reverse=True)]
    along = ends[-1] - ends[0]; along /= np.linalg.norm(along)
    det = [d for d in csv.DictReader(open(f"lab/out/{clip}/{DET}")) if d["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(d["x_px"]), float(d["y_px"])] for d in det]))
    rows = [(int(d["frame"]), *p) for d, p in zip(det, mm)]
    def signed(P, ln):
        u = (ln[1] - ln[0]) / np.linalg.norm(ln[1] - ln[0]); n = np.array([u[1], -u[0]]); n *= np.sign(n @ along)
        return (P - ln[0]) @ n
    out, cur = [], []
    def close():
        if len(cur) < 6: return
        fr = np.array([q[0] for q in cur]); P = np.array([[q[1], q[2]] for q in cur]); t = times[fr]
        if (P[-1] - P[0]) @ along < 300: return
        cr = {}
        for k, ln in lines.items():
            s = signed(P, ln); j = np.nonzero((s[:-1] < 0) & (s[1:] >= 0))[0]
            if len(j): j = j[0]; cr[k] = t[j] + (-s[j]) / (s[j + 1] - s[j]) * (t[j + 1] - t[j])
        v8 = None
        if 8 in cr:
            s = signed(P, lines[8]); w = np.abs(t - cr[8]) <= 0.15
            if w.sum() >= 10 and t[w].min() <= cr[8] - 0.12 and t[w].max() >= cr[8] + 0.12:
                v8 = np.polyfit(t[w] - cr[8], s[w], 2)[1] / 1000
        out.append(dict(first=int(fr[0]), c8=cr.get(8), c6=cr.get(6), v8=v8))
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= 3 and np.hypot(b[1] - a[1], b[2] - a[2]) / df > 2.0:
            if not cur: cur.append(a)
            cur.append(b)
        else:
            close(); cur = []
    close()
    return out, marks, times[0]


def swift_putts(clip, calpath, local):
    cmd = [TOOL, f"data/clips/{clip}.mov", "--cal", calpath] + (["--local"] if local else []) + ["--subpixel", SUB]
    txt = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    marks = [tuple(map(float, m)) for m in re.findall(r"top ([\d.]+),([\d.]+) bottom ([\d.]+),([\d.]+)", txt)]
    putts = []
    for m in re.finditer(r"frames (\d+)-\d+\s+8' at (\S+) s\s+6' at (\S+) s\s+8'->6' (\S+) s\s+speed at 8' (\S+)", txt):
        f = lambda v: None if v == "-" else float(v)
        putts.append(dict(first=int(m.group(1)), c8=f(m.group(2)), c6=f(m.group(3)), dt=f(m.group(4)), v8=f(m.group(5))))
    speed = re.search(r"ball search ([\d.]+) ms per frame", txt).group(1)
    return putts, marks, speed


ok1 = ok2 = True
worst1 = worst2 = worst_tick = 0.0
for clip, calname in CLIPS:
    calpath = f"lab/out/{calname}/matcal.json"
    cal = json.load(open(calpath))
    py, pmarks, t0 = python_putts(clip, cal)
    sw, smarks, ms_full = swift_putts(clip, calpath, False)
    lo, _, ms_local = swift_putts(clip, calpath, True)
    tick = max(max(abs(a - b) for a, b in zip((m["top"][0], m["top"][1], m["bottom"][0], m["bottom"][1]), s))
               for m, s in zip(pmarks, smarks)) if len(pmarks) == len(smarks) else float("inf")
    worst_tick = max(worst_tick, tick)
    ok1 &= tick <= 1.0
    print(f"== {clip}: foot lines {len(pmarks)} Python / {len(smarks)} Swift, ticks within {tick:.3f} px; "
          f"search {ms_full} ms full, {ms_local} ms following")
    pyd = [p for p in py if p["c8"] is not None and p["c6"] is not None]
    swd = {p["first"]: p for p in sw if p["dt"] is not None}
    lod = {p["first"]: p for p in lo if p["dt"] is not None}
    print(f"   putts with 8' and 6': Python {len(pyd)}, Swift full {len(swd)}, Swift following {len(lod)}")
    for p in pyd:
        dtp = p["c6"] - p["c8"]
        s = min(swd.values(), key=lambda q: abs(q["first"] - p["first"]), default=None)
        if s is None or abs(s["first"] - p["first"]) > 30:
            print(f"   Python putt at frame {p['first']}: no Swift match <-- FAIL"); ok1 = False; continue
        e1 = (s["dt"] - dtp) / dtp * 100; worst1 = max(worst1, abs(e1)); ok1 &= abs(e1) <= 0.2
        l = min(lod.values(), key=lambda q: abs(q["first"] - s["first"]), default=None)
        if l is None or abs(l["first"] - s["first"]) > 30:
            e2 = None; ok2 = False
        else:
            e2 = (l["dt"] - s["dt"]) / s["dt"] * 100; worst2 = max(worst2, abs(e2)); ok2 &= abs(e2) <= 0.2
        vp = f"{p['v8']:.3f}" if p["v8"] else "-"
        vs = f"{s['v8']:.3f}" if s["v8"] else "-"
        print(f"   frame {p['first']:5d}: 8'->6' Python {dtp:.4f} Swift {s['dt']:.4f} ({e1:+.3f}%)  following "
              + (f"{l['dt']:.4f} ({e2:+.3f}%)" if e2 is not None else "missing <-- FAIL") + f"  speed at 8' {vp} / {vs}")
print(f"(1) Swift full vs Python: worst {worst1:.3f}% (rule 0.2), ticks {worst_tick:.3f} px (rule 1) ->", "PASS" if ok1 else "FAIL")
print(f"(2) following window vs full search: worst {worst2:.3f}% (rule 0.2) ->", "PASS" if ok2 else "FAIL")
