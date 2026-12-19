# Changelog

## Unreleased
- Added Sound Check probe (tools/soundcheck): camera and format listing, frame timing measurement.
- 2026-12-18: soundcheck builds on macOS Tahoe 26.7.3 and `list` runs. OBSBOT Meet 2 (device number varies) advertises
  1920x1080 420v at up to 60 fps (format 3) and 3840x2160 at up to 30 fps. Locked focus and exposure are supported.
  Advertised modes only: frame timing not yet measured.
- 2026-12-18: soundcheck 0.2.0. Fixes found in the first measure runs:
  - Device numbers changed between runs (run 1 measured the FaceTime camera, not the OBSBOT). `--device` now
    also takes a name piece, e.g. `--device obsbot`. Results record the device's unique id.
  - The chosen format did not stick (FaceTime asked 1760x1328, got 1920x1080). The config lock is now held through
    startRunning, the output asks for the native size and pixel format, and the active format is read back.
  - Results now record time to first frame and warn on stalls, plus a plain verdict (rate OK / steady but slow / uneven).
  - Short check runs after the fix: FaceTime 1760x1328 at 29.98 fps; OBSBOT 1080p at 60.08 fps over 7.6 s,
    interval std 2.19 ms (min 9.6, max 23.4 ms), first frame 2.3 s after start. Not the full 30 s lighting runs.
  - The earlier 0.1.0 OBSBOT "room" run (steady 25 fps at 1080p60) is kept but its cause is unknown; rerun with 0.2.0.
- 2026-12-19: Milestone 1A Sound Check: Tested on his OBSBOT Meet 2, 1920x1080 420v at 60 fps, 30 s each, soundcheck 0.2.0.
  | Light | Mean fps | Interval std | Interval min-max | Missed (by count) | Driver drops | First frame |
  | room | 60.08 | 2.51 ms | 8.1-25.3 ms | 0 | 0 | 2.23 s |
  | dim | 60.08 | 2.57 ms | 8.2-25.0 ms | 0 | 0 | 2.21 s |
  | bright | 60.09 | 2.28 ms | 8.6-24.8 ms | 0 | 0 | 2.18 s |
  Frame timestamps sit up to 7-8.5 ms off an even 60 fps grid, while the frame count is exact. Whether that is real
  capture unevenness or timestamping noise is not known. Light levels were not measured (room/dim/bright are his labels).
- soundcheck: missed frames now counted from span vs frames received; the old per-interval count reported a false
  "1 missed" when a 25 ms interval was followed by an 8 ms one. Rechecked on the three runs above: 0 missed.
- Added repository skeleton: README, changelog, .gitignore, clip manifest header.
