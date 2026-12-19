# Sound Check probe (Milestone 1A)

Status: **In development. Written but not yet compiled or run on a Mac.**

Lists your cameras and every format they report, then measures what a chosen format
actually delivers: real frame rate, frame-timing jitter, missed frames, and
capture-to-callback lag. It does not detect balls and has no preview window yet (that is Milestone 1B).

## 1. Build

```bash
cd ~/Developer/InTheGrooves/tools/soundcheck
swift build
```

The first build can take a minute. If it prints errors, copy the full text to me. Because this
was written without access to a Mac, a small compile fix is likely.

## 2. List cameras and formats

```bash
swift run soundcheck list
```

macOS will ask whether Terminal may use the camera. Click Allow. (If you use another terminal
app, that app asks instead.) Copy the whole output to me. Find the line for your OBSBOT at
1920 x 1080 with a frame-rate list that includes 60. Note its format number.

## 3. Prepare the camera

1. In OBSBOT Center, turn **AI auto framing off** and zoom to 1x. Set focus to manual if offered.
2. Quit OBSBOT Center, so only one program controls the camera.
3. Mount the camera above the mat looking straight down, long side of the image along the mat.
   A starting height of about 25 inches should show roughly 3 feet of the mat. This is an
   estimate from the published field of view, which we will check, not a measured result.
4. Put a plain white ball on the mat and leave the scene still during each run.

## 4. Measure (three runs)

Replace `N` with the format number from step 2.

```bash
swift run soundcheck measure --device obsbot --format 3 --fps 60 --seconds 30 --label room-light
swift run soundcheck measure --device obsbot --format 3 --fps 60 --seconds 30 --label dim
swift run soundcheck measure --device obsbot --format 3 --fps 60 --seconds 30 --label bright
```

Use your normal room light for the first run, then dim the light for the second, then raise it
(add a lamp) for the third. The device number is the `[n]` shown by `list`.

Each run saves a `.csv` (every frame) and a `.json` (summary) in `probe-output/`. Send me the
three `.json` files, or paste the printed summary for each.

## What the numbers mean

| Output | Meaning |
| --- | --- |
| Mean rate | Frames per second the camera really delivered, versus what was requested |
| Interval mean, std, p99, max | Time between frames. Large spread means speed measurements will be noisy |
| Late intervals, missed frames | Gaps longer than 1.5 frames. Drops here show up as gaps in the ball track |
| Callback lag | Time from the camera's frame timestamp to our code receiving it. Not the full delay you would see on screen |

A dim-light run that delivers noticeably fewer frames than the bright run is the exposure
problem described in the foundation doc.

## Known limits

- The exposure and focus support lines in `list` may not compile on every macOS version. If
  they do not, the comment above `printControlSupport` says what to delete.
- The probe cannot change exposure or focus. It only reports whether locking is supported.
- Pixel formats are the camera's own; delivered buffers are decoded, so the delivered format can
  differ from the requested one.
