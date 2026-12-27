"""Roll distance estimate from speed at 1 ft (Milestone 10, Dance Floor; 2026-12-26).

Model: after the 1 ft gate the ball slows at a steady rate a (m/s^2), so it rolls v1^2 / (2 a) more:
    distance from start = 0.3048 + v1^2 / (2 a)
A green's speed is given as a Stimpmeter reading S (feet): a ball leaving the Stimpmeter at V_STIMP rolls S feet, so
    a = V_STIMP^2 / (2 * S * 0.3048)
V_STIMP = 1.83 m/s (6.0 ft/s), the commonly published Stimpmeter release speed (not measured here).
On a real green this is an ESTIMATE (no skid phase, no slope, slowing taken as steady).

Mat check (rule in CHANGELOG, set before the validation data): fit the mat's own a on dev putt logs (putts that stop
in view, with a speed at 1 ft), then predict where validation putts stop from their speed at 1 ft.

    lab/.venv/bin/python -I lab/rollcheck.py fit <putt_log.csv> [...]
    lab/.venv/bin/python -I lab/rollcheck.py check --decel A <putt_log.csv> [...] [--limit-pct 10] [--need 8]
"""
import argparse, csv, sys

FT = 0.3048
V_STIMP = 1.83
GATE1_M = FT
MAX_TRAVEL_M = 1.30   # beyond this the ball may have left the tracked area (~1.43 m at the phone's current mount;
                      # use only logs from a mount whose tracked area reaches past this)
MIN_TRAVEL_M = GATE1_M + 0.10  # the speed at 1 ft is a fit over +/-0.15 s: the ball must still be rolling well past 1 ft


def decel_for_stimp(stimp_ft):
    return V_STIMP ** 2 / (2 * stimp_ft * FT)


def stimp_for_decel(a):
    return V_STIMP ** 2 / (2 * a * FT)


GATE2_M = 3 * FT


def distance_from_start_m(v1, a, gate1_m=GATE1_M):
    return gate1_m + v1 * v1 / (2 * a)


MAX_FREE_DECEL = 2.0  # m/s^2 after the 1 ft gate. Real putts here: 0.4-0.74 (lab/speed1_eval.py dev clips); runs from a
                      # foot or a hand-stopped ball implied 3.9-7.4 (phone logs 2026-12-27T042040Z/042402Z). 2026-12-26.


def free_roll(v1, travel_m, gate1_m=GATE1_M):
    """False if the run stopped too soon for a free-rolling ball with speed v1 at 1 ft (a foot, a hand, a catch).
    Runs leaving the view also pass (their travel is a lower bound, so the implied slowing only gets smaller)."""
    if v1 is None:
        return True
    past = travel_m - gate1_m
    return past > 0 and v1 * v1 / (2 * past) <= MAX_FREE_DECEL


def estimate_m(v1, v2, a):
    """The Dance Floor's estimate (2026-12-26): from the speed at 3 ft when measured (firm putts still slide at 1 ft
    and roll by 3 ft), else from the speed at 1 ft."""
    if v2 is not None:
        return distance_from_start_m(v2, a, GATE2_M)
    return None if v1 is None else distance_from_start_m(v1, a)


def stopped_putts(paths):
    """(speed at 1 ft m/s, travel m) for putts that passed 1 ft, have a speed, and stopped in view."""
    out = []
    for p in paths:
        for r in csv.DictReader(open(p)):
            if not r.get("speed_at_1ft_mps") or not r.get("cross_1ft_s"):
                continue
            travel = float(r["travel_mm"]) / 1000
            if travel > MAX_TRAVEL_M or travel < MIN_TRAVEL_M:
                continue
            v2 = r.get("speed_at_3ft_mps") or None
            out.append((float(r["speed_at_1ft_mps"]), travel, p, r["wall_time"], float(v2) if v2 else None))
    return out


def fit(paths):
    pts = stopped_putts(paths)
    if not pts:
        sys.exit("no stopped putts with a speed at 1 ft")
    # least squares for 1/(2a): (travel - gate1) = k * v1^2
    num = sum(v * v * (t - GATE1_M) for v, t, *_ in pts)
    den = sum(v ** 4 for v, t, *_ in pts)  # fit from 1 ft speeds (dev putts stopped before 3 ft)
    k = num / den
    a = 1 / (2 * k)
    for v, t, p, w, _ in pts:
        print(f"{w}  v1 {v:.3f} m/s  travel {t*1000:.0f} mm  a {v*v/(2*(t-GATE1_M)):.3f} m/s^2")
    print(f"{len(pts)} putts: mat deceleration {a:.4f} m/s^2 (= Stimp {stimp_for_decel(a):.1f} ft)")
    return a


def check(paths, a, limit_pct, need):
    pts = stopped_putts(paths)
    bad = 0
    for v, t, p, w, v2 in pts:
        pred = estimate_m(v, v2, a)
        e = 100 * (pred / t - 1)
        ok = abs(e) <= limit_pct
        bad += not ok
        print(f"{w}  v1 {v:.3f}  measured {t*1000:.0f} mm  predicted {pred*1000:.0f} mm  {e:+.1f}%{'' if ok else '  FAIL'}")
    n = len(pts)
    verdict = "PASS" if n >= need and bad == 0 else ("INCOMPLETE" if bad == 0 else "FAIL")
    print(f"{n} stopped putts (need {need}); {bad} outside {limit_pct}%: {verdict}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("mode", choices=["fit", "check"])
    ap.add_argument("logs", nargs="+")
    ap.add_argument("--decel", type=float)
    ap.add_argument("--limit-pct", type=float, default=10.0)
    ap.add_argument("--need", type=int, default=8)
    a = ap.parse_args()
    if a.mode == "fit":
        fit(a.logs)
    else:
        if a.decel is None:
            sys.exit("--decel required")
        check(a.logs, a.decel, a.limit_pct, a.need)


if __name__ == "__main__":
    main()
