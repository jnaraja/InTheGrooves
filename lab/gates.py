"""No-paint putt timing (Milestone 7, 2026-12-22): virtual gates measured from where the ball started.

Gates are distances from the ball's rest point before the putt (default 1 ft and 3 ft, Jonathan 2026-12-22), in mat
millimetres from the card calibration; the painted foot lines are not used. Distance = straight line from the start
point to the ball's contact point (ball-height corrected), so the putt may go in any direction. Reported per putt:
time from gate 1 to gate 2 and speed at gate 1 (quadratic of distance vs time over +/-0.15 s), both measured.

    lab/.venv/bin/python -I lab/gates.py <clip.mov> --cal <matcal.json> [--det detections_vpeak.csv]

Positions come from the ball finder's detections (run_ballfinder.py; the live readout uses --subpixel vpeak).
"""
import argparse, csv, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np

GATES_MM = (304.8, 914.4)
MOVING_MM = 2.0      # per frame, as the foot-line timing
MAX_GAP = 3          # frames
MIN_FRAMES = 6
MIN_TRAVEL_MM = 200  # a putt must get this far from its start
MAX_STEP_MM = 100.0  # per frame (6 m/s at 60 fps, faster than any putt): a point that far from the last kept point
                     # is a false pick and is dropped like a missed frame. Added 2026-12-24 after a one-frame pick on
                     # a foot, 740 mm away, pulled a 3' crossing ~2% (validation clip slomo-putts-val, putt 2)
REST_S = 0.5         # rest point: positions in this time before the putt starts ...
REST_TOL_MM = 4.0    # ... within this of their median
REST_MIN = 5
FIT_HALF_S = 0.084   # speed at a gate: quadratic over +/- this (+/-5 frames at 60 fps). Was 0.15 until 2026-12-26: on firm
                     # putts the ball still slides at 1 ft (slowing 3-4.5 m/s^2, then ~0.5 rolling), and a +/-0.15 s
                     # quadratic straddling that change read -3..+4.4% vs a +/-0.04 s 240 fps fit (lab/speed1_eval.py)
SPEED_MIN = 8
CROSS_HALF_S = 0.1   # gate time from a quadratic of distance vs time over +/-0.1 s (about 12 frames), not just
                     # the two frames either side: one noisy centre right at a gate moved the time ~0.4% (2026-12-22)
CROSS_MIN = 7
TAIL_FRAMES = 60     # how far it rolled also counts the 1 s after the moving run ends (the slow creep to a stop,
                     # where jitter can end the run early: synthetic, 1 mm noise, stops at 1102 mm read as ~1000)
PAST_LAST_MM = 100   # a putt is timed only if it rolled this far past the last gate: near its stop the ball is
                     # slow and a 1 mm start error moves the gate time by ms (043522Z frame 4783 stopped 5-17 mm past
                     # 3 ft: 0.34% between searches, +1.05% vs iPhone). Chosen after seeing it (Jonathan, 2026-12-22).


def drop_jumps(rows, max_step=MAX_STEP_MM, max_gap=MAX_GAP):
    """Drop points that jump more than max_step per frame from the last kept point (false picks). After more than
    max_gap frames without a kept point, the next point is kept whatever its place (the ball was picked up and set
    down, or the first pick was the false one). Streaming: the live tracker does the same frame by frame."""
    out = []
    for r in rows:
        if out:
            q = out[-1]; df = r[0] - q[0]
            if df <= max_gap and np.hypot(r[1] - q[1], r[2] - q[2]) > max_step * df:
                continue
        out.append(r)
    return out


def moving_runs(rows):
    """rows: (frame, x_mm, y_mm) in frame order -> runs (lists of rows) moving > MOVING_MM/frame, gaps <= MAX_GAP."""
    out, cur = [], []
    for a, b in zip(rows, rows[1:]):
        df = b[0] - a[0]
        if df <= MAX_GAP and np.hypot(b[1] - a[1], b[2] - a[2]) / df > MOVING_MM:
            if not cur:
                cur.append(a)
            cur.append(b)
        else:
            if len(cur) >= MIN_FRAMES:
                out.append(cur)
            cur = []
    if len(cur) >= MIN_FRAMES:
        out.append(cur)
    return out


def rest_point(rows, first_frame, times):
    """Median contact point while the ball sat still just before `first_frame`; None if it was not seen at rest."""
    t1 = times[first_frame]
    P = np.array([[r[1], r[2]] for r in rows if r[0] < first_frame and t1 - times[r[0]] <= REST_S])
    if len(P) < REST_MIN:
        return None
    m = np.median(P, 0)
    near = P[np.hypot(*(P - m).T) <= REST_TOL_MM]
    return np.median(near, 0) if len(near) >= REST_MIN else None


def smooth_crossing(t, d, g, tl):
    """Time distance d reaches g, from a quadratic of d vs time over +/-CROSS_HALF_S around the first guess tl
    (frames on both sides needed; else tl)."""
    w = np.abs(t - tl) <= CROSS_HALF_S
    if w.sum() < CROSS_MIN or t[w].min() > tl - 0.5 * CROSS_HALF_S or t[w].max() < tl + 0.5 * CROSS_HALF_S:
        return tl
    c = np.polyfit(t[w] - tl, d[w], 2)
    r = np.roots(c - [0, 0, g]); r = r[np.isreal(r)].real
    if not len(r):
        return tl
    x = r[np.argmin(np.abs(r))]
    return float(tl + x) if abs(x) <= CROSS_HALF_S else tl


def measure(run, p0, times, gates=GATES_MM, tail=()):
    """Gate crossing times (steady s), time between the first two gates, speed at the first gate (m/s)."""
    fr = np.array([q[0] for q in run]); P = np.array([[q[1], q[2]] for q in run]); t = times[fr]
    d = np.hypot(*(P - p0).T)
    cross, points = {}, {}
    for g in gates:
        j = np.nonzero((d[:-1] < g) & (d[1:] >= g))[0]
        if len(j):
            j = j[0]; f = (g - d[j]) / (d[j + 1] - d[j])
            tl = float(t[j] + f * (t[j + 1] - t[j]))  # straight line between the two frames: the first guess
            cross[g] = smooth_crossing(t, d, g, tl)
            points[g] = (P[j] + f * (P[j + 1] - P[j])).tolist()
    g1, g2 = gates[0], gates[1]
    T = np.array([[q[1], q[2]] for q in tail])
    travel = float(max(d.max(), np.hypot(*(T - p0).T).max() if len(T) else 0.0))
    near_stop = g2 in cross and travel < g2 + PAST_LAST_MM
    dt = cross[g2] - cross[g1] if g1 in cross and g2 in cross and not near_stop else None

    def speed_at(g):
        if g not in cross:
            return None
        w = np.abs(t - cross[g]) <= FIT_HALF_S
        if w.sum() >= SPEED_MIN and t[w].min() <= cross[g] - 0.8 * FIT_HALF_S and t[w].max() >= cross[g] + 0.8 * FIT_HALF_S:
            return float(np.polyfit(t[w] - cross[g], d[w], 2)[1] / 1000)
        return None

    v1 = speed_at(g1)
    v2 = speed_at(g2) if dt is not None else None  # at 3 ft, where firm putts roll; only on timed putts (not near a stop)
    return dict(first=int(fr[0]), last=int(fr[-1]), start_mm=p0.tolist(), cross=cross, points=points, dt=dt, v1=v1,
                v2=v2, travel_mm=travel, stopped_near_last=near_stop)


def toward_mm(cal, toward="right"):
    """Unit vector on the mat (mm) for "toward the right (or left) of the picture", from the calibration: the
    golfer's putting direction setting (Jonathan 2026-12-22). Rolls that go the other way are not putts."""
    from matcal import pixels_to_mat_mm
    w, h = cal["size"]; c = np.array([(w - 1) / 2, (h - 1) / 2])
    a, b = pixels_to_mat_mm(cal, np.array([c - [50, 0], c + [50, 0]]))
    u = (b - a) / np.linalg.norm(b - a)
    return u if toward == "right" else -u


def putts(rows, times, gates=GATES_MM, forward=None):
    """All putts in a clip: rows (frame, x_mm, y_mm) of ball contact points, times = steady time per frame.
    forward: unit vector (toward_mm); a roll counts only if its farthest point lies that way from the start."""
    out = []
    rows = drop_jumps(rows)
    for run in moving_runs(rows):
        p0 = rest_point(rows, run[0][0], times)
        if p0 is None:
            continue  # no rest seen before it: not a putt from a placed ball (or the ball was hidden)
        P = np.array([[q[1], q[2]] for q in run])
        dist = np.hypot(*(P - p0).T)
        if dist.max() < MIN_TRAVEL_MM:
            continue
        if forward is not None and (P[dist.argmax()] - p0) @ forward <= 0:
            continue  # rolled back toward the golfer
        last = run[-1][0]
        out.append(measure(run, p0, times, gates, tail=[r for r in rows if last < r[0] <= last + TAIL_FRAMES]))
    return out


def main():
    from ballmm import ball_on_mat_mm
    from frametiming import load_pts, steady_times
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--cal", required=True)
    ap.add_argument("--det", default="detections_vpeak.csv")
    ap.add_argument("--toward", choices=["right", "left", "any"], default="right",
                    help="putting direction in the picture (default right); any = count rolls either way")
    a = ap.parse_args()
    cal = json.load(open(a.cal))
    base = os.path.splitext(a.clip)[0]
    times, _, _ = steady_times(load_pts(base + ".frames.csv"))
    det = [r for r in csv.DictReader(open(f"lab/out/{os.path.basename(base)}/{a.det}")) if r["x_px"]]
    mm = ball_on_mat_mm(cal, np.array([[float(r["x_px"]), float(r["y_px"])] for r in det]))
    rows = [(int(r["frame"]), *m) for r, m in zip(det, mm)]
    g1, g2 = GATES_MM
    fwd = None if a.toward == "any" else toward_mm(cal, a.toward)
    for k, p in enumerate(putts(rows, times, forward=fwd)):
        print(f"putt {k + 1}: frames {p['first']}-{p['last']}  rolled {p['travel_mm']:.0f} mm  "
              f"1'->3' {p['dt']:.4f} s" if p["dt"] else f"putt {k + 1}: frames {p['first']}-{p['last']}  "
              f"rolled {p['travel_mm']:.0f} mm  1'->3' -", end="")
        print(f"  speed at 1' {p['v1']:.3f} m/s" if p["v1"] else "  speed at 1' -")


if __name__ == "__main__":
    main()
