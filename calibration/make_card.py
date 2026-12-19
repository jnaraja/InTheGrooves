"""Generates the InTheGrooves calibration card v1 as a vector PDF (US Letter, print at 100% / Actual size).

    lab/.venv/bin/python -I calibration/make_card.py

Four AprilTag 36h11 tags (ids 0-3), each 50.0 mm black edge to black edge, centres on a 140 x 190 mm rectangle,
plus a 100 mm ruler and a 4 inch ruler for checking the print scale. Tag cells are drawn as exact vector squares.
Also writes card-v1.json: the card's geometry in metres, the reference the calibration code uses.
"""
import json
import os

import cv2

HERE = os.path.dirname(os.path.abspath(__file__))
MM = 72 / 25.4                      # PDF points per millimetre
PAGE_W, PAGE_H = 215.9, 279.4       # US Letter, mm
TAG_MM = 50.0                       # black edge to black edge
CELLS = 8                           # 36h11: 6x6 data + 1-cell black border each side
DX, DY = 140.0, 190.0               # tag centre spacing, mm
CX0, CY0 = PAGE_W / 2 - DX / 2, PAGE_H / 2 - DY / 2   # tag 0 centre, from the page's top-left
LAYOUT = {0: (0, 0), 1: (DX, 0), 2: (0, DY), 3: (DX, DY)}  # tag id -> centre offset from tag 0, mm

dictionary = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_APRILTAG_36h11)


def tag_bits(tag_id):
    img = cv2.aruco.generateImageMarker(dictionary, tag_id, CELLS)  # one pixel per cell
    assert img.shape == (CELLS, CELLS)
    return img < 128  # True = black


ops = []


def rect(x_mm, y_mm, w_mm, h_mm):
    """Filled black rectangle; x, y from the page's top-left in mm."""
    ops.append(f"{x_mm * MM:.3f} {(PAGE_H - y_mm - h_mm) * MM:.3f} {w_mm * MM:.3f} {h_mm * MM:.3f} re f")


def text(x_mm, y_mm, size_pt, s):
    s = s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    ops.append(f"BT /F1 {size_pt} Tf {x_mm * MM:.3f} {(PAGE_H - y_mm) * MM:.3f} Td ({s}) Tj ET")


cell = TAG_MM / CELLS
for tid, (ox, oy) in LAYOUT.items():
    x0, y0 = CX0 + ox - TAG_MM / 2, CY0 + oy - TAG_MM / 2
    bits = tag_bits(tid)
    # All black cells of a tag go into ONE path filled once, so the renderer fills their union: no seams.
    path = []
    for r in range(CELLS):
        for c in range(CELLS):
            if bits[r, c]:
                x, y = x0 + c * cell, y0 + r * cell
                path.append(f"{x * MM:.3f} {(PAGE_H - y - cell) * MM:.3f} {cell * MM:.3f} {cell * MM:.3f} re")
    ops.append("\n".join(path) + " f")
    text(x0, y0 + TAG_MM + 5, 9, f"tag {tid}")

# Everything else sits in the middle band, clear of the tags (tags span y 19.7-69.7 and 209.7-259.7 mm).
tx = PAGE_W / 2 - 60
text(tx, 92, 13, "InTheGrooves calibration card v1")
text(tx, 100, 9, "AprilTag 36h11, tags 0-3. Tags 50.0 mm edge to edge; centres 140.0 x 190.0 mm.")
text(tx, 107, 9, "Print at 100% / Actual size (not 'fit to page'). Lay flat on the mat, tags up.")
text(tx, 114, 9, "Keep it flat and uncreased. Do not write on or near the tags.")

# Rulers: 100 mm with 10 mm ticks, 4 in with 1 in ticks.
rx, ry = PAGE_W / 2 - 50, PAGE_H / 2 - 2
rect(rx, ry, 100, 0.4)
for i in range(11):
    rect(rx + i * 10 - 0.2, ry - (4 if i % 5 == 0 else 2), 0.4, 4 if i % 5 == 0 else 2)
text(rx, ry + 5, 8, "100 mm: measure this line. It must be 100 mm (and each tag 50 mm).")
ix, iy = PAGE_W / 2 - 2 * 25.4, PAGE_H / 2 + 22
rect(ix, iy, 4 * 25.4, 0.4)
for i in range(5):
    rect(ix + i * 25.4 - 0.2, iy - 4, 0.4, 4)
text(ix, iy + 5, 8, "4 inches")

text(tx, PAGE_H / 2 + 45, 8, "Measured on your print (write here):  100 mm line = ______ mm    tag 0 width = ______ mm")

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
with open(os.path.join(HERE, "card-v1.pdf"), "wb") as f:
    f.write(pdf)

spec = {
    "name": "InTheGrooves calibration card v1",
    "tag_family": "AprilTag 36h11",
    "tag_size_m": TAG_MM / 1000,
    "units": "metres; card frame origin at tag 0 centre, x toward tag 1, y toward tag 2, z out of the card",
    "tag_centres_m": {str(t): [ox / 1000, oy / 1000] for t, (ox, oy) in LAYOUT.items()},
    "corner_order": "OpenCV ArucoDetector order: top-left, top-right, bottom-right, bottom-left of the printed tag",
    "page": "US Letter, printed at 100%",
}
with open(os.path.join(HERE, "card-v1.json"), "w") as f:
    json.dump(spec, f, indent=2)
print("wrote calibration/card-v1.pdf and calibration/card-v1.json")
