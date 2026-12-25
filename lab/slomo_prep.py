"""Sidecar files for an iPhone Camera-app clip (e.g. Slo-Mo 240 fps), so the lab tools can read it like a Groove Lab
clip (2026-12-24). Writes <clip>.frames.csv (frame times from the file's own timestamps) and <clip>.json
(size, rate, mat area given by hand with --roi x,y,w,h).

    lab/.venv/bin/python -I lab/slomo_prep.py <clip.mov> --roi x,y,w,h
"""
import argparse, csv, json, os
import cv2
import numpy as np


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip")
    ap.add_argument("--roi", required=True)
    a = ap.parse_args()
    cap = cv2.VideoCapture(a.clip)
    w, h = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    ts = []
    while cap.grab():
        ts.append(cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0)
    ts = np.array(ts)
    base = os.path.splitext(a.clip)[0]
    with open(base + ".frames.csv", "w", newline="") as f:
        wr = csv.writer(f)
        wr.writerow(["frame", "written", "pts_s", "t_rel_s", "arrival_s"])
        for i, t in enumerate(ts):
            wr.writerow([i, 1, f"{t:.6f}", f"{t - ts[0]:.6f}", ""])
    x, y, rw, rh = (int(v) for v in a.roi.split(","))
    d = np.diff(ts)
    meta = {"clipID": os.path.basename(base), "source": "iPhone Camera app", "width": w, "height": h,
            "framesWritten": len(ts), "meanFPS": float((len(ts) - 1) / (ts[-1] - ts[0])),
            "matRegion": {"x": x, "y": y, "width": rw, "height": rh}}
    with open(base + ".json", "w") as f:
        json.dump(meta, f, indent=2)
    print(f"{meta['clipID']}: {len(ts)} frames, {meta['meanFPS']:.3f} fps, steps {d.min()*1000:.3f}-{d.max()*1000:.3f} ms "
          f"(median {np.median(d)*1000:.3f}); steps over 1.5x median: {int((d > 1.5 * np.median(d)).sum())}")


if __name__ == "__main__":
    main()
