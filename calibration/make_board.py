"""Generates the InTheGrooves lens calibration board v1 as a vector PDF (US Letter, print at 100% / Actual size).

    lab/.venv/bin/python -I calibration/make_board.py

A ChArUco board: 5 x 7 chessboard squares of 35.0 mm with an AprilTag 36h11 marker (26.0 mm) in each white square,
ids 10-26 so they can never be mistaken for the floor card's tags 0-3. 24 inner corners. Square and marker
positions are read from OpenCV's own CharucoBoard, so the print matches what the detector expects.
Also writes board-v1.json: the geometry the lens calibration code uses.
"""
import json
import os

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
MM = 72 / 25.4
PAGE_W, PAGE_H = 215.9, 279.4
COLS, ROWS = 5, 7
SQUARE_MM, MARKER_MM = 35.0, 26.0
FIRST_ID = 10
CELLS = 8  # 36h11: 6x6 data + 1-cell border each side

dictionary = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_APRILTAG_36h11)


def make_board():
    n_markers = (COLS * ROWS) // 2
    ids = np.arange(FIRST_ID, FIRST_ID + n_markers)
    return cv2.aruco.CharucoBoard((COLS, ROWS), SQUARE_MM / 1000, MARKER_MM / 1000, dictionary, ids)


def main():
    board = make_board()
    W, H = COLS * SQUARE_MM, ROWS * SQUARE_MM
    X0, Y0 = (PAGE_W - W) / 2, (PAGE_H - H) / 2  # board top-left on the page, mm

    ops = []

    def pdf_rect(x, y, w, h):  # x, y in mm from the page's top-left
        return f"{x * MM:.3f} {(PAGE_H - y - h) * MM:.3f} {w * MM:.3f} {h * MM:.3f} re"

    def text(x, y, size, s):
        s = s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        ops.append(f"BT /F1 {size} Tf {x * MM:.3f} {(PAGE_H - y) * MM:.3f} Td ({s}) Tj ET")

    # markers, from OpenCV's layout (board frame: origin top-left, x right, y down, metres)
    marker_squares = set()
    black = []
    cell = MARKER_MM / CELLS
    for mid, obj in zip(board.getIds().ravel(), board.getObjPoints()):
        tl = obj[0][:2] * 1000  # top-left corner, mm
        marker_squares.add((int(tl[0] // SQUARE_MM), int(tl[1] // SQUARE_MM)))
        bits = cv2.aruco.generateImageMarker(dictionary, int(mid), CELLS) < 128
        for r in range(CELLS):
            for c in range(CELLS):
                if bits[r, c]:
                    black.append(pdf_rect(X0 + tl[0] + c * cell, Y0 + tl[1] + r * cell, cell, cell))
    # chess squares: in a ChArUco board every square without a marker is black
    for sy in range(ROWS):
        for sx in range(COLS):
            if (sx, sy) not in marker_squares:
                black.append(pdf_rect(X0 + sx * SQUARE_MM, Y0 + sy * SQUARE_MM, SQUARE_MM, SQUARE_MM))
    ops.append("\n".join(black) + " f")  # one path, filled once: no seams between touching squares

    text(X0, Y0 - 9, 11, "InTheGrooves lens calibration board v1")
    text(X0, Y0 - 3.5, 7, f"ChArUco {COLS}x{ROWS}, squares {SQUARE_MM:.1f} mm, AprilTag 36h11 markers {MARKER_MM:.1f} mm, "
         f"ids {FIRST_ID}-{FIRST_ID + len(board.getIds()) - 1}. Print at 100% / Actual size.")
    text(X0, Y0 + H + 6, 7, f"Measure the board's full width (black edge to black edge): it must be {W:.1f} mm.  "
         "Measured: ______ mm")
    text(X0, Y0 + H + 11, 7, "Tape it to something flat and stiff (clipboard, foam board). It must not bend.")

    content = "\n".join(ops).encode()
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {PAGE_W * MM:.3f} {PAGE_H * MM:.3f}] "
        f"/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>".encode(),
        b"<< /Length " + str(len(content)).encode() + b" >>\nstream\n" + content + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    pdf = bytearray(b"%PDF-1.4\n")
    offsets = []
    for i, o in enumerate(objs, 1):
        offsets.append(len(pdf))
        pdf += f"{i} 0 obj\n".encode() + o + b"\nendobj\n"
    xref = len(pdf)
    pdf += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode()
    for off in offsets:
        pdf += f"{off:010d} 00000 n \n".encode()
    pdf += f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    with open(os.path.join(HERE, "board-v1.pdf"), "wb") as f:
        f.write(pdf)

    spec = {
        "name": "InTheGrooves lens calibration board v1",
        "type": "ChArUco",
        "tag_family": "AprilTag 36h11",
        "squares_x": COLS, "squares_y": ROWS,
        "square_m": SQUARE_MM / 1000, "marker_m": MARKER_MM / 1000,
        "marker_ids": [int(i) for i in board.getIds().ravel()],
        "board_top_left_on_page_mm": [round(X0, 3), round(Y0, 3)],
        "page": "US Letter, printed at 100%",
    }
    with open(os.path.join(HERE, "board-v1.json"), "w") as f:
        json.dump(spec, f, indent=2)
    print("wrote calibration/board-v1.pdf and calibration/board-v1.json")


if __name__ == "__main__":
    main()
