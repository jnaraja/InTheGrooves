"""Milestone 11 check: the phone's target-game scoring vs a recalculation from its own putt log (2026-12-26).
For every scored putt (Flat, and Undulation since Milestone 12: points from the logged from_hole_ft): estimate (rollcheck.estimate_m at the logged Stimp, from the logged speeds at 1 and 3 ft)
within 0.001 ft of the logged estimate_ft, and the same points (tiers: <= 0.5 ft 3, <= 1 ft 2, <= 2 ft 1, else 0).
Also prints the total score and best groove streak (putts in a row with >= 2 points).

    lab/.venv/bin/python -I lab/score_check.py <gates.csv> [...]
"""
import csv, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rollcheck

FT = 0.3048


def points(miss_ft):
    m = abs(miss_ft)
    return 3 if m <= 0.5 else 2 if m <= 1.0 else 1 if m <= 2.0 else 0


def main():
    bad = n = 0
    for path in sys.argv[1:]:
        score = streak = best = 0
        for r in csv.DictReader(open(path)):
            if not r.get("points") and not r.get("speed_at_1ft_mps"):
                continue
            v1 = float(r["speed_at_1ft_mps"]) if r["speed_at_1ft_mps"] else None
            v2 = float(r["speed_at_3ft_mps"]) if r["speed_at_3ft_mps"] else None
            if not rollcheck.free_roll(v1, float(r["travel_mm"]) / 1000):
                print(f"{r['wall_time']}  not a free roll (v1 {v1}, travel {r['travel_mm']} mm): phone points {r['points']}"
                      + ("" if r["points"] in ("", "x") else "  MISMATCH (should not score)"))
                bad += r["points"] not in ("", "x"); n += 1
                continue
            a = rollcheck.decel_for_stimp(float(r["stimp_ft"]))
            est = rollcheck.estimate_m(v1, v2, a) / FT
            und = r.get("mode") == "undulation"
            # Undulation (M12): scored by the simulated distance from the hole (the roll itself is Swift PuttSim,
            # checked by GrooveCore PuttSimTests); here: the estimate feeding it and the tier from the logged distance.
            pts = points(float(r["from_hole_ft"])) if und else points(est - float(r["target_ft"]))
            ok = abs(est - float(r["estimate_ft"])) <= 0.001 and pts == int(r["points"])
            n += 1; bad += not ok
            score += pts; streak = streak + 1 if pts >= 2 else 0; best = max(best, streak)
            print(f"{r['wall_time']}  target {r['target_ft']}  est {est:.2f} (phone {float(r['estimate_ft']):.2f})  "
                  f"points {pts} (phone {r['points']}){'' if ok else '  MISMATCH'}")
        print(f"{os.path.basename(path)}: score {score}, best groove streak {best}")
    print(f"{n} scored putts, {bad} mismatches: " + ("PASS" if n and not bad else "FAIL" if bad else "NO DATA"))


if __name__ == "__main__":
    main()
