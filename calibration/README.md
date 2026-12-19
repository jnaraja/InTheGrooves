# Calibration: what to print and record

Two printed sheets, both US Letter at **100% / Actual size** (never "fit to page"):

| File | What it is | Check after printing |
|---|---|---|
| `card-v1.pdf` | Floor card: four AprilTags that lie flat on the mat and tie camera pixels to millimetres on the mat | 100 mm line = 100 mm; tag 0 = 50 mm wide |
| `board-v1.pdf` | Lens board: a ChArUco checkerboard that measures how the camera's lens bends the picture | Full board width = 175.0 mm |

Write the measured numbers on the sheets and send them over: they show whether the printer scaled the page.

## Before recording

- Tape the board to something flat and stiff (clipboard, foam board, a hardcover book). A bent board ruins the
  lens profile.
- Same camera, mount and resolution as for normal use (OBSBOT, 1080p60). The lens profile is only valid for that
  resolution and for the focus and zoom used while recording. If the OBSBOT software offers a manual or locked
  focus, use it and leave it there. (Not checked yet whether the Meet 2 refocuses on its own.)
- Room light, as for the ball clips.

## Clip 1: lens board (about 90 s)

Scene `lens-board`. Hold each spot still for about one second.

1. **The whole picture, not just the mat.** Put the board flat on the floor above the mat, on the rug below it,
   and in all four corners of the camera's view, as well as on the mat. Partly outside the view is fine.
   (2026-12-19: the board only went along the mat, 48% of the picture, and the lens could not be pinned down.)
2. **Different heights.** Hold it level at about half the way up to the camera, and at a quarter of the way,
   at several spots across the picture. Different distances are what fix the focal length.
3. **Tilted**: at 8 or more spots, tilt it 20-35 degrees in different directions (top toward the camera, bottom,
   left, right).
4. Keep fingers off the black-and-white squares.

Then: `lab/.venv/bin/python -I lab/lenscal.py data/clips/<clip>.mov --camera "OBSBOT Meet 2"`. It warns if too
few views were tilted or the edges were not covered.

## Clip 2: lens board again (validation)

Do the same again in a fresh recording, with different spots. Mark it `validation` in the manifest. It checks the
profile from clip 1 on views that weren't used to make it.

## Clip 3: mat calibration card clip (about 90 s)

Scene `card_dev` or `card_val`. The small card (card-v1.pdf, four tags), not the board, flat on the green mat, tags
up. Start with the card at one END of the mat, so its edge is at the mat's end and the end foot line is under or
beside the card; hold still 3-4 s with your hand out of view. Slide it about a hand's width along the mat, hold
still again, and so on to the other END (15-20 still spots). Read by `lab/matcal.py`; checked by
`lab/matcal_check.py`, which marks the clip INCOMPLETE if any foot line in view lies beyond the card's reach.
No lens profile is needed.

## Also useful

A tape-measured distance between two painted foot marks on the mat (e.g. 8' to 6'). `lab/matmarks.py` finds the
marks in the picture, so this gives an independent check of the card's millimetres.
