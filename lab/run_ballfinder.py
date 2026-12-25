"""Runs the stationary ball finder on one recorded clip.

    lab/.venv/bin/python lab/run_ballfinder.py data/clips/<clip>.mov [--out lab/out] [--every 1]

Writes to <out>/<clip>/:
    detections.csv   one row per analysed frame: best detection (or empty) and the number of candidates
    segments.json    periods where the ball is at rest, plus the parameters used
    overlay_*.jpg    one annotated frame from the middle of each rest segment, for checking by eye
Frame times come from the clip's .frames.csv (camera timestamps), not from the video container.
"""
import argparse
import csv
import json
import os
import sys
from dataclasses import asdict

import cv2

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ballfinder import Params, find_balls, rest_segments  # noqa: E402


def load_frame_times(movie_path):
    sidecar = movie_path[:-4] + ".frames.csv"
    with open(sidecar, newline="") as f:
        return [float(r["t_rel_s"]) for r in csv.DictReader(f) if r["written"] == "1"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clip")
    ap.add_argument("--out", default="lab/out")
    ap.add_argument("--every", type=int, default=1, help="analyse every Nth frame")
    ap.add_argument("--roi", help="mat area x,y,w,h in full-res pixels; default: matRegion from the clip's .json")
    ap.add_argument("--subpixel", default="none", help="ball centre method (ballfinder.subpixel_centre); not 'none' "
                    "writes detections_<method>.csv only")
    ap.add_argument("--size-scale", type=float, default=1.0, help="scale the ball size range (min/max diameter), "
                    "e.g. 0.667 for 720p clips; default 1 (the 1080p range)")
    args = ap.parse_args()

    roi = None
    if args.roi:
        roi = tuple(int(v) for v in args.roi.split(","))
    else:
        with open(args.clip[:-4] + ".json") as f:
            m = json.load(f).get("matRegion")
        if m:
            roi = (m["x"], m["y"], m["width"], m["height"])
    print("mat area:", roi if roi else "none (searching the whole frame)")

    p = Params(subpixel=args.subpixel)
    p.min_diameter_px *= args.size_scale
    p.max_diameter_px *= args.size_scale
    times = load_frame_times(args.clip)
    name = os.path.splitext(os.path.basename(args.clip))[0]
    out_dir = os.path.join(args.out, name)
    os.makedirs(out_dir, exist_ok=True)
    for old in (os.listdir(out_dir) if args.subpixel == "none" else []):  # overlays from an earlier run would be misleading
        if old.startswith("overlay_"):
            os.remove(os.path.join(out_dir, old))

    cap = cv2.VideoCapture(args.clip)
    used_t, best, rows, keep = [], [], [], {}
    i = 0
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if i % args.every == 0:
            if i >= len(times):
                sys.exit(f"video has more frames than {name}.frames.csv; stopping")
            dets = find_balls(frame, p, roi)
            d = dets[0] if dets else None
            used_t.append(times[i])
            best.append(d)
            rows.append([i, f"{times[i]:.4f}", len(dets)] +
                        ([f"{d.x:.1f}", f"{d.y:.1f}", f"{d.diameter:.1f}", f"{d.surround_cover:.3f}",
                          f"{d.contrast:.3f}"] if d else [""] * 5))
            keep[i] = None
        i += 1
    cap.release()
    if i != len(times):
        print(f"note: decoded {i} frames, frames.csv lists {len(times)}")

    det_name = "detections.csv" if args.subpixel == "none" else f"detections_{args.subpixel}.csv"
    with open(os.path.join(out_dir, det_name), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["frame", "t_s", "candidates", "x_px", "y_px", "diameter_px", "surround_cover", "contrast"])
        w.writerows(rows)
    if args.subpixel != "none":
        print(f"{name}: wrote {det_name}")
        return

    segs = rest_segments(used_t, best, p)
    with open(os.path.join(out_dir, "segments.json"), "w") as f:
        json.dump({"clip": name, "params": asdict(p), "roi": roi, "frames_analysed": len(used_t),
                   "frames_with_detection": sum(d is not None for d in best),
                   "segments": [asdict(s) for s in segs]}, f, indent=2)

    # Overlays: the middle frame of each segment, with every candidate drawn and the best one marked.
    cap = cv2.VideoCapture(args.clip)
    targets = {}
    for n, s in enumerate(segs):
        mid = (s.start_s + s.end_s) / 2
        targets[min(range(len(times)), key=lambda k: abs(times[k] - mid))] = n
    i = 0
    while targets:
        ok, frame = cap.read()
        if not ok:
            break
        if i in targets:
            n = targets.pop(i)
            if roi:
                cv2.rectangle(frame, (roi[0], roi[1]), (roi[0] + roi[2], roi[1] + roi[3]), (0, 255, 0), 3)
            for j, d in enumerate(find_balls(frame, p, roi)):
                color = (0, 0, 255) if j == 0 else (0, 255, 255)
                cv2.circle(frame, (int(d.x), int(d.y)), int(d.diameter / 2) + 6, color, 3)
            cv2.putText(frame, f"segment {n + 1}: {segs[n].start_s:.2f}-{segs[n].end_s:.2f} s", (30, 60),
                        cv2.FONT_HERSHEY_SIMPLEX, 1.6, (0, 0, 255), 3)
            cv2.imwrite(os.path.join(out_dir, f"overlay_{n + 1}.jpg"),
                        cv2.resize(frame, None, fx=0.5, fy=0.5), [cv2.IMWRITE_JPEG_QUALITY, 85])
        i += 1

    det = sum(d is not None for d in best)
    print(f"{name}: {len(used_t)} frames analysed, ball candidate in {det} ({100 * det / max(len(used_t), 1):.1f}%)")
    for n, s in enumerate(segs):
        print(f"  rest {n + 1}: {s.start_s:6.2f}-{s.end_s:6.2f} s  at ({s.x:7.1f}, {s.y:6.1f}) px  "
              f"diameter {s.diameter:5.1f} px  {s.frames} frames")
    print(f"Output: {out_dir}")


if __name__ == "__main__":
    main()
