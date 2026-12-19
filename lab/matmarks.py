"""Mat foot-mark finder (lab bench). An independent distance check for the calibration card.

The putting mat has short painted ticks crossing its two long lines at each foot mark (9', 8', 7', ...). This finds
them and reports where each foot-mark line crosses the middle of the mat, in pixels. Mapped through the card's
pixel->mm homography, neighbouring marks should be 304.8 mm apart, IF the mat is printed accurately: measure a few
marks with a tape measure before treating them as ground truth.

    lab/.venv/bin/python -I lab/matmarks.py data/clips/<clip>.mov [--roi x,y,w,h] [--out lab/out]

Built on dev clips only.
"""
import argparse
import json
import os

import cv2
import numpy as np


def clean_mat(clip, n=40):
    """Per-pixel median of n frames spread over the clip: removes a ball or hand that moves around."""
    cap = cv2.VideoCapture(clip)
    total = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    frames = []
    for i in np.linspace(0, total - 1, n).astype(int):
        cap.set(cv2.CAP_PROP_POS_FRAMES, int(i))
        ok, f = cap.read()
        if ok:
            frames.append(cv2.cvtColor(f, cv2.COLOR_BGR2GRAY))
    cap.release()
    return np.median(np.stack(frames), axis=0).astype(np.uint8)


def find_marks(gray, roi, tick_share=0.17, pair_px=None):
    """Foot-mark lines inside the mat area.

    tick_share: a vertical stroke must be at least this share of the mat's width (the roi height) to count as a
    tick. Ticks measured ~0.24 of the mat width on the dev clip, numerals ~0.11, so 0.17 sits between them and
    scales with camera height.
    Returns a list of marks, left to right: {x_mid, top: (x, y), bottom: (x, y)} in full-res pixels.
    """
    x, y, w, h = roi
    sub = gray[y:y + h, x:x + w]
    # White paint on green: subtract a local background that has the thin marks removed.
    k = max(15, int(h * 0.15)) | 1
    bg = cv2.morphologyEx(sub, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (k, k)))
    tophat = cv2.subtract(sub, bg)
    _, white = cv2.threshold(tophat, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    L = max(9, int(h * tick_share))
    vertical = cv2.morphologyEx(white, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (1, L)))
    n, labels, stats, _ = cv2.connectedComponentsWithStats(vertical, connectivity=8)
    ticks = []
    for i in range(1, n):
        bx, by, bw, bh, area = stats[i]
        # A tick is a short, thin stroke: on the dev clip ticks were 0.21-0.24 of the mat width tall and at most
        # 0.025 wide. The mat's own edge (0.61 tall, 0.055 wide) must not count.
        if bh > h * 0.35 or bw > h * 0.04:
            continue
        ys, xs = np.nonzero(labels == i)
        wts = tophat[ys, xs].astype(np.float64)
        ticks.append({"x": float((xs * wts).sum() / wts.sum()) + x, "y": float((ys * wts).sum() / wts.sum()) + y,
                      "height": int(bh), "width": int(bw)})
    # Pair an upper tick with a lower tick at about the same x: one foot-mark line.
    pair_px = pair_px or h * 0.1
    mid_y = y + h / 2
    upper = sorted([t for t in ticks if t["y"] < mid_y], key=lambda t: t["x"])
    lower = sorted([t for t in ticks if t["y"] >= mid_y], key=lambda t: t["x"])
    marks = []
    pairs = sorted((abs(l["x"] - u["x"]), i, j) for i, u in enumerate(upper) for j, l in enumerate(lower))
    used_u, used_l, chosen = set(), set(), []
    for dist, i, j in pairs:  # closest pairs first, each tick used once
        if dist <= pair_px and i not in used_u and j not in used_l:
            used_u.add(i); used_l.add(j); chosen.append((upper[i], lower[j]))
    for u, best in sorted(chosen, key=lambda p: p[0]["x"]):
        # Where the line through both tick centres crosses the mat's middle row.
        t = (mid_y - u["y"]) / (best["y"] - u["y"])
        marks.append({"x_mid": u["x"] + t * (best["x"] - u["x"]), "y_mid": mid_y,
                      "top": (u["x"], u["y"]), "bottom": (best["x"], best["y"]),
                      "lean_px": best["x"] - u["x"]})
    return marks, ticks


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clip")
    ap.add_argument("--roi", help="x,y,w,h; default: matRegion in the clip .json")
    ap.add_argument("--out", default="lab/out")
    args = ap.parse_args()
    if args.roi:
        roi = tuple(int(v) for v in args.roi.split(","))
    else:
        with open(args.clip[:-4] + ".json") as f:
            m = json.load(f)["matRegion"]
        roi = (m["x"], m["y"], m["width"], m["height"])
    gray = clean_mat(args.clip)
    marks, ticks = find_marks(gray, roi)

    name = os.path.splitext(os.path.basename(args.clip))[0]
    out_dir = os.path.join(args.out, name)
    os.makedirs(out_dir, exist_ok=True)
    vis = cv2.cvtColor(gray, cv2.COLOR_GRAY2BGR)
    cv2.rectangle(vis, (roi[0], roi[1]), (roi[0] + roi[2], roi[1] + roi[3]), (0, 255, 0), 2)
    for t in ticks:
        cv2.circle(vis, (int(t["x"]), int(t["y"])), 6, (0, 255, 255), 2)
    for mk in marks:
        p0 = tuple(int(v) for v in mk["top"]); p1 = tuple(int(v) for v in mk["bottom"])
        cv2.line(vis, p0, p1, (0, 0, 255), 2)
        cv2.circle(vis, (int(mk["x_mid"]), int(mk["y_mid"])), 8, (0, 0, 255), -1)
    cv2.imwrite(os.path.join(out_dir, "matmarks.jpg"), cv2.resize(vis, None, fx=0.5, fy=0.5))
    with open(os.path.join(out_dir, "matmarks.json"), "w") as f:
        json.dump({"clip": name, "roi": roi, "marks": marks, "ticks": ticks}, f, indent=2)

    print(f"{name}: {len(ticks)} ticks, {len(marks)} foot-mark lines")
    for i, mk in enumerate(marks):
        gap = f"   gap to previous {mk['x_mid'] - marks[i - 1]['x_mid']:7.1f} px" if i else ""
        print(f"  mark {i + 1}: crosses the mat middle at x = {mk['x_mid']:7.1f} px{gap}   "
              f"lean (bottom minus top tick) {mk['lean_px']:+6.1f} px")
    print(f"Overlay: {out_dir}/matmarks.jpg")


if __name__ == "__main__":
    main()
