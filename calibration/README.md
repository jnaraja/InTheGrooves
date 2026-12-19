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

## Clip 1: lens board (about 60 s)

Scene `lens-board`. Move slowly; pause about one second at each spot.

1. **Flat on the mat, all over the picture**: about 12 spots covering the middle, the four corners and the edges
   of the camera's view. The corners matter most, because that's where the lens bends the most. It's fine if
   part of the board is outside the view.
2. **Tilted**: hold it up at 8 or more spots, tilted 20-35 degrees, in different directions (top toward the camera,
   bottom toward the camera, left, right). The tests showed a flat-only board leaves up to 9 px of bending.
3. Keep fingers off the black-and-white squares, and avoid fast moves: motion blur hides corners.

Then: `lab/.venv/bin/python -I lab/lenscal.py data/clips/<clip>.mov --camera "OBSBOT Meet 2"`. It warns if too
few views were tilted or the edges were not covered.

## Clip 2: lens board again (validation)

Do the same again in a fresh recording, with different spots. Mark it `validation` in the manifest. It checks the
profile from clip 1 on views that weren't used to make it.

## Clip 3: floor card (about 10 s)

Scene `card`. Card flat on the mat in the middle of the view, tags up, no ball on it; then the same after
nudging the card to another spot. The card reader uses the lens profile from clip 1.

## Also useful

A tape-measured distance between two painted foot marks on the mat (e.g. 8' to 6'). `lab/matmarks.py` finds the
marks in the picture, so this gives an independent check of the card's millimetres.
