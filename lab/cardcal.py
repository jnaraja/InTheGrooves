"""Calibration card reader, Milestone 3 (lab bench, offline only).

Finds the AprilTag 36h11 tags of calibration card v1 in a frame and computes the homography from image pixels to
the card plane in millimetres (origin at tag 0's centre, x toward tag 1, y toward tag 2, as printed).

Assumes an undistorted image. The OBSBOT's wide lens bends lines near the frame edges; lens calibration comes later
and will undistort frames before this step. Until then, expect larger errors far from the card.
"""
import json
import os
from dataclasses import dataclass

import cv2
import numpy as np

CARD_JSON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "calibration", "card-v1.json")


def load_card(path=CARD_JSON):
    with open(path) as f:
        spec = json.load(f)
    s = spec["tag_size_m"] * 1000 / 2
    # Corner order matches OpenCV's detector: top-left, top-right, bottom-right, bottom-left of the printed tag.
    corners = {}
    for tid, (cx, cy) in spec["tag_centres_m"].items():
        cx, cy = cx * 1000, cy * 1000
        corners[int(tid)] = np.array([[cx - s, cy - s], [cx + s, cy - s], [cx + s, cy + s], [cx - s, cy + s]], np.float64)
    return spec, corners


@dataclass
class CardFit:
    H: np.ndarray            # 3x3, image pixels -> card mm
    tags_found: list         # tag ids used
    rms_error_px: float      # tag corners: detected vs card model mapped back into the image
    max_error_px: float
    mm_per_px: float         # local scale at the card centre (mean of x and y)


REFINE = cv2.aruco.CORNER_REFINE_SUBPIX


def detect_tags(gray, refine=None):
    dictionary = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_APRILTAG_36h11)
    params = cv2.aruco.DetectorParameters()
    params.cornerRefinementMethod = REFINE if refine is None else refine
    corners, ids, _ = cv2.aruco.ArucoDetector(dictionary, params).detectMarkers(gray)
    if ids is None:
        return {}
    return {int(i): c.reshape(4, 2).astype(np.float64) for i, c in zip(ids.ravel(), corners)}


def fit_card(gray, card_corners=None, min_tags=3):
    """Returns a CardFit, or None when fewer than min_tags card tags are visible."""
    if card_corners is None:
        _, card_corners = load_card()
    found = {t: c for t, c in detect_tags(gray).items() if t in card_corners}
    if len(found) < min_tags:
        return None
    ids = sorted(found)
    img = np.vstack([found[t] for t in ids])
    card = np.vstack([card_corners[t] for t in ids])
    H, _ = cv2.findHomography(img, card, 0)  # plain least squares: every corner counts, no outlier rejection
    back = cv2.perspectiveTransform(card.reshape(-1, 1, 2), np.linalg.inv(H)).reshape(-1, 2)
    err = np.linalg.norm(back - img, axis=1)
    centre = np.mean([card_corners[t].mean(0) for t in ids], axis=0)
    c_img = cv2.perspectiveTransform(centre.reshape(1, 1, 2), np.linalg.inv(H)).reshape(2)
    probe = cv2.perspectiveTransform(np.array([[c_img, c_img + [1, 0], c_img + [0, 1]]], np.float64), H)[0]
    mm_per_px = (np.linalg.norm(probe[1] - probe[0]) + np.linalg.norm(probe[2] - probe[0])) / 2
    return CardFit(H, ids, float(np.sqrt(np.mean(err ** 2))), float(err.max()), float(mm_per_px))


def pixels_to_card_mm(H, pts):
    pts = np.asarray(pts, np.float64).reshape(-1, 1, 2)
    return cv2.perspectiveTransform(pts, H).reshape(-1, 2)
