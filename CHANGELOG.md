# Changelog

## Unreleased

- 2026-12-20: Swift putt timing (GrooveCore PuttTracker.swift: FootLineFinder (port of matmarks.find_marks),
  height-corrected contact points, putt runs, 8'/6' crossings on steady times (2 s look-ahead), speed at 8';
  BallFollower: small search window that follows the ball) + putt-check + lab/putt_parity.py, on 6 clips (2 putt
  sessions, 4 ramp sessions; 17 rolls crossing 8' and 6'). Rules set before:
  (1) full search vs Python rough-centre method: 8'->6' within 0.2%, foot-line ticks within 1 px.
  (2) following window vs full search: 8'->6' within 0.2%.
  (1) PASS: worst 0.108% (16 of 17 within 0.07%), ticks within 0.83 px; speed at 8' within 0.002 m/s.
  (2) FAIL: worst 0.285%; 3 of 17 over 0.2% (0.204, 0.271, 0.285%). Likely cause: the finder sets its brightness
  cut from the pixels it searches, so a small window can shift a centre by a step. Ball search: full 25 ms per
  frame (too slow for every frame at 60 fps), following window 6-16 ms on average (one run at 49 ms while the
  machine was busy). Output: lab/out/putt_check/putt_parity_run1.txt.
- 2026-12-20: Tried reusing the full search's brightness levels in the following window (lab/out/putt_check/
  putt_parity_run2.txt): worse (worst 0.330%, one putt lost). Reverted. Frame-by-frame on 000904Z: the window and the
  full search differ only by single 2 px steps of the rough centre, in both directions (the finder's half-size grid).
  So rule (2) at 0.2% is at the size of the finder's own step; neither search is the truer one.
- 2026-12-20: Finer ball centre (Jonathan chose this over accepting). lab/subpix_eval.py on the 7 iPhone putts (dev):
  8'->6' vs iPhone worst / rms: current 0.78/0.42%, vpeak (V-shaped peak of the distance map) 0.59/0.33%, parabola
  0.60/0.35%, brightness centroid 0.94/0.44%. Jitter ~2.5 px for all (most noise is the bright patch changing shape,
  not the grid). Chose vpeak (on dev data). Added as an option (ballfinder Params.subpixel, BallFinderParams.subpixel,
  run_ballfinder/putt-check/putt_parity --subpixel); default stays "none", so Milestone 2 results are unchanged.
  putt_parity --subpixel vpeak, same 6 clips and rules: (1) PASS, worst 0.067%, ticks 0.83 px; (2) PASS, worst
  0.190% (rule 0.2; narrow). All 17 rolls found by both searches. Search times in this run are not usable (the Mac was
  busy: 122-690 ms on 4 clips); the two clean clips gave 6.4 and 13.0 ms following, 26 ms full. GrooveCore tests pass.
  Output: lab/out/putt_check/subpix_eval.txt, putt_parity_vpeak.txt.
- 2026-12-20: Timing of the following window (vpeak) on its own, 6 clips: NOT MEASURED RELIABLY. 60-323 ms per
  frame with the Mac heavily loaded (load average ~12, later 16-30, from outside these runs; OBSBOT Center 40-70% of a
  core; on battery). A rerun of 050035Z: 32.9 ms. Quiet runs earlier the same day: 6-16 ms. The real test is the live
  panel's own count of frames it could not keep up with (lab/out/putt_check/following_timing.txt).
- 2026-12-20: Live putt readout in Groove Lab (status: Implemented, not yet used with the camera). GrooveCore
  LivePuttTimer: copies only the mat area per frame on the camera queue; own queue runs the following window (vpeak),
  steady clock and PuttTracker; finds foot lines from 40 frames over ~4 s (mat clear); with no ball found, searches
  every 3rd frame only; if more than 8 frames behind, skips the search and counts it ("Skipped (behind)").
  Groove Lab: Putt readout section (load matcal.json, refused if its picture size differs from the camera's),
  foot lines and followed ball drawn on the preview, large readout (8'->6', speed at 8', marked measured), each putt
  appended to data/live/<start>_putts.csv (git-ignored). GrayImage(luma:region:) copies part of a frame.
  Bugs found with the new live-sim tool (recorded clip fed through LivePuttTimer) and fixed: picks after the 40th
  could reset the phase to "finding lines"; frames during the clean-mat step went unnumbered.
  live-sim on 050035Z (dev): same 3 putts and frames as putt-check --local --subpixel vpeak, 8'->6' within 0.0001 s.
  At recorded pace on this Mac: 184 of 2146 frames skipped (behind) before the every-3rd-frame rule, 29 after; both
  runs with the Mac busy (load average 5-11, Spotlight indexing), so not a measure of keeping up. GrooveCore tests pass.
- 2026-12-21: Camera moved (Jonathan); new card clip 040139Z (dev). lab/matcal.py: 16 stops, corners rms 0.469 mm,
  camera 1129 mm up over pixel (926, 833). matcal_check on its own clip: gaps 308.1/304.5/306.0/303.5 mm FAIL (the
  9'-8' gap long again, as in every fit since Milestone 3), span 1222.1 vs 1219.2 PASS. 8'->6' (the timed stretch):
  610.5 vs 609.6 mm, +0.15%. Calibration for the live readout: lab/out/2026-12-21T040139Z_card/matcal.json.
- 2026-12-21: First live readout try with the camera (Jonathan; data/live/2026-12-21T040741Z, 040936Z; not recorded).
  Keeps up: putt timer 5.3 ms average, 6 ms max, 0 of 6496 frames skipped (behind), 60.08 fps, 0 driver drops.
  Problems: (1) session 040741Z named the lines one foot off (crossings logged as 7'/6'/5'/4'): the "9' if x < 150 px"
  guess fails at this mount (9' at ~135-160 px); those 4 putts are wrong by one foot. Fixed: "Leftmost foot line"
  setting (9'/8'/guess, default 9'). Session 040936Z was labelled right: 4 putts, 2 complete (0.739 s / 1.04 m/s,
  0.987 s / 0.87 m/s); one 0.72 m/s putt likely stopped before 6'; one with no speed at 8'. (2) Mat light 12/255
  (rule 25): the 9'-7.5' end is nearly black, so the ball is lost before 8'. No accuracy check yet (no iPhone).
- 2026-12-21: Second camera try (data/live/2026-12-21T041653Z) after lighting the 9' end: mat light 41, lines 9'-5'
  labelled right (leftmost set to 9'), 0 of 3006 skipped, 5.3 ms avg. 2 slow putts (0.61, 0.56 m/s at 8') crossed
  8' and 7' and stopped before 6': correctly not timed; the panel now says "stopped before 6'".
- 2026-12-22: New card clip 035438Z (camera moved slightly: over pixel (957, 839), 1131 mm up). lab/matcal.py:
  18 stops, corners rms 0.443 mm. matcal_check: 4 foot lines (8'-5'), gaps 304.5/305.6/303.6 PASS, span 913.7 vs
  914.4 PASS. The 9' line (x ~90 px, at the mat's left edge) was not found, so 9'-8' is not checked; the live
  readout may also miss it, so the "Leftmost foot line" setting must match what it finds (check the labels).
- 2026-12-22: LIVE READOUT VALIDATION: PASS. Rule (set 2026-12-20): live 8'->6' within 2% of iPhone 240 fps slow
  motion on >= 8 fresh putts past 6'. Overhead 041016Z recorded while the readout ran (log data/live/
  2026-12-22T041008Z_putts.csv), iPhone live_putts.mov, calibration 035438Z (lab/live_val/: iph_track.py,
  iph_ticks.py, compare.py; output lab/out/live_val/compare.txt). 11 putts: 10 past 6', 1 stopped before 6' (live
  said so). Live vs iPhone (focal 1400/1460/1550 px): all 10 within 2% at every focal length; worst 0.67%; at 1460:
  +0.13 +0.07 +0.16 +0.48 +0.12 +0.08 -0.11 -0.42 -0.02 +0.34%. Speeds at 8' 0.74-1.71 m/s. Clocks: slope 1.000024,
  8' residuals within 1.3 ms. Live vs putt-check on the recording: same 11 putts and crossing times, 8'->6' within
  0.13%. Live search ~5-9 ms per frame; 11 frames skipped (behind) over the session while recording (whether any fell
  inside a putt is not logged). Phone solved ~270 mm up; the webcam tripod hid the ball near 7' (not used).
  Limits: one session, one mount, room light plus a lamp on the 9' end, 8'-6' stretch on the painted foot lines,
  "Leftmost foot line" set by hand. Earlier attempts 040117Z and 040406Z not used.
- 2026-12-22: Milestone 6 closed (Jonathan). Tag v0.9-live. Next agreed: no-paint timing (virtual gates in mat mm).
- 2026-12-22: Milestone 7 no-paint timing started (plan approved by Jonathan): gates measured from where the ball
  started, at 1 ft and 3 ft (Jonathan: "3 ft"; read as the second gate at 3 ft, 2 ft timed like 8'->6'). Readout:
  1'->3' time and speed at 1', measured; straight-line distance from the rest point, any direction, no paint.
  Step 1: lab/gates.py + lab/test_gates.py. Synthetic rule (noise-free within 0.1%): PASS, time 0.005%, speed 0.001%.
  With 1 mm position noise per frame (no rule): time up to 1.07% (rms 0.23%), speed up to 0.87%.
  Step 2: lab/gates_iphone.py on the Milestone 5 putt sessions (dev; vpeak detections; phone pose from the ticks in
  the checker only). Rule (every scoreable putt within 2%, >= 7): PASS, 7 scored, worst 1.15% (putt at frame 4783,
  +1.04/+1.08/+1.15%); others within 0.50%. Not the same 7 as Milestone 5: 4 putts had a gate where the iPhone did
  not see the ball; one scored roll went the other way (start at the 5' end) and timed within 0.18%.
  Found: without paint there is no forward direction, so a ball rolled back to the golfer counts as a putt
  (050035Z frame 1542). Output lab/out/iphone_check/gates_iphone.txt.
- 2026-12-22: Putting direction setting (Jonathan chose it over counting every roll): "I putt toward right/left of
  the picture", turned into a mat direction with the calibration; a roll counts only if its farthest point lies that
  way from the start. On the dev clips it drops the 4 ball returns and keeps the 7 forward iPhone putts.
  Step 3: Swift GateTracker (GrooveCore), putt-check --gates [--toward], lab/gates_parity.py (6 dev clips; rules set
  before: (1) Swift full vs Python 1'->3' within 0.2%, same putts; (2) following window vs full within 0.2%).
  First run: (1) FAIL 0.430%, (2) FAIL 0.454%. Cause of (1): one centre 3 px apart (finder difference) on the frame
  at the 3 ft gate; the gate time came from the two frames either side only. Change: gate time from a quadratic of
  distance vs time over +/-0.1 s (gates.smooth_crossing, GateTracker.smoothCrossing). Synthetic with 1 mm noise:
  worst 1.07% -> 0.40%, rms 0.23 -> 0.12%; noise-free exact. iPhone dev putts still 7/7, worst 1.12%
  (lab/out/iphone_check/gates_iphone_smooth.txt). Also changed after the first run: putts are paired by the nearest
  start frame within 10 frames (starts differed by 1-7 frames when the ball crept at address).
  Second run (lab/out/gates/gates_parity_smooth.txt): (1) PASS, worst 0.109%, 12 putts timed by both.
  (2) FAIL, worst 0.344% on one putt (043522Z frame 4783); the other 11 within 0.151%. That putt stopped 5-17 mm past
  the 3 ft gate: near the stop the ball is slow, so a 1 mm start difference (46.57,193.54 vs 45.65,192.87 mm) moves
  the gate time by milliseconds. It is also the worst putt against the iPhone (+1.05%).
- 2026-12-22: 10 cm rule (Jonathan chose it; the 100 mm was picked after seeing that putt): a putt gets a 1'->3' time
  only if it rolled >= 100 mm past the 3 ft gate; else "stopped near 3'". "How far it rolled" now also counts the 1 s
  after the moving run ends (jitter could end the run early in the slow creep: synthetic stop at 1102 mm read ~1000);
  the readout waits for that second. Synthetic: noise-free exact; 1 mm noise worst 0.31% (rms 0.11%).
  iPhone dev putts (lab/out/iphone_check/gates_iphone_margin.txt): 6 scored, all within 0.48% (worst was 1.12%);
  the rule asked for >= 7 scoreable, so FAIL on the count (the excluded putt is the one that stopped near 3').
  Parity (lab/out/gates/gates_parity_margin.txt): (1) Swift full vs Python PASS 0.109%; (2) following vs full PASS
  0.151%. Step 4: Groove Lab "Timing: Distance from start (1'->3')" + "I putt toward"; live-sim --gates on 050035Z
  (dev): same 3 putts as putt-check --gates --local, 1'->3' within 0.0001 s; speed at 1' up to 0.9% different from
  the full search (no rule). Live gates mode not yet used with the camera.
- 2026-12-24: Webcam unavailable (Jonathan). iPhone 17 Pro Max as a Mac webcam (Continuity Camera, soundcheck list):
  640x480, 1280x720, 1920x1080, 1920x1440, each at up to 60 fps; no 240 fps; macOS reports no exposure or focus
  control for it. Groove Lab's frame-rate menu now also lists 240 (shown only for a camera that offers it).
- 2026-12-24: iPhone webcam, delivered rates (Sound Check, 1080p asked at 60): 30.0 fps steady ("steady but slow");
  1280x720 at 60: 59.97 fps OK; 640x480 at 60: 24 fps. So only 720p gives 60 fps from the iPhone webcam.
  Clips 001109Z_card and 002355Z_card-iphone (iPhone overhead, 1080p) both ran at 29.99 fps: too few frames for
  gate timing (1'->3' at a firm putt is ~0.8 s = ~24 frames). camstable on 002355Z: FAIL, +0.78% picture size at
  ~89 s (camstable printed 44.5 s: it assumed 60 fps; fixed below), likely the phone refocusing when the card was raised (only 11 of 109 samples confident). Ball ~80 px wide
  at 1080p, rolling ball sharp enough by eye at the slow end of the roll. Not calibrated (no iPhone lens focal
  length; raised-card stops would also upset matcal). Both clips kept as dev only.
- 2026-12-24: iPhone webcam at 1280x720, 60 fps (Video Effects off): 003328Z_stability, 003422Z_card,
  003614Z_roll-and-putt (all dev). 59.98 fps, 0-2 missed frames per clip.
  Stability: camstable (now reads the clip's size and fps instead of assuming 1080p60) FAILs, but only 12 of 55
  samples are confident (top-right corner is the out-of-focus phone mount). Better ruler: the painted 5'/8' tick
  crosses (783 px apart) and the wood floor. Size along the mat wanders about -0.04..+0.12% within the card clip and
  sits +0.10% in the roll clip vs the stability clip's start (rule 0.05%: FAIL; OBSBOT was ~0.07%). One spike of
  +0.41% at 25 s in the stability clip (card held up). No exposure/focus lock exists for this camera.
  At ~50 s in the card clip the MAT slid ~2-3 px (~3 mm, slight turn) when a hand touched its 9' end; the floor
  held within 0.8 px, so the phone did not move. Gate timing uses distance from the start point, so it is unaffected.
  matcal (new --f-px; default = OBSBOT guess scaled to the clip width, 1093 px here; the iPhone focal length is not
  known, so camera height 1247 mm is unconfirmed): 18 stops, rms 0.402 mm, max 1.589 mm. matcal_check on the
  stability and roll clips: all 5 foot lines (5'-9') found; gaps 303.4/305.2/304.2/306.2 and 303.6/305.2/304.3/306.7,
  4 ft span 1219.0 and 1219.8 vs 1219.2 mm: PASS (dev clips; same rules as milestone 3).
  Ball finder at 720p: the ball measures 35-37 px (calibration predicts ~36.5), at the finder's 36 px minimum (a
  1080p setting): missed in 24-29 frames of each roll's last part. run_ballfinder --size-scale (new) on this dev clip:
  0.667 (min 24 px) recovers the rolls but picks a ~27 px object near the 9' end over the resting ball; 0.85 (min
  30.6 px) recovers most frames without that. Gates (Python, --toward left): one putt reached 3 ft + 10 cm:
  1'->3' 0.6582 s (default), 0.6592 s (0.667), 0.6599 s (0.85); Swift putt-check --gates 0.6579 s (default; 0.05%
  from Python). No independent reference for these (the iPhone is now the overhead camera). Not tuned further on
  one clip; the size range should come from the calibration instead (proposed, not built).
- 2026-12-24: Phone lens height tape-measured by Jonathan: 42 in (1067 mm) above the mat. matcal --f-px 935 gives
  1068 mm (focal length chosen to match; rms unchanged 0.402 mm). Now the calibration for 003422Z. matcal_check
  unchanged (PASS). Putt 2 1'->3' 0.6582 -> 0.6609 s (+0.4%) from the ball-height correction: a 15% height error
  moves gate times ~0.4%.
- 2026-12-24: Gate timing check with one iPhone (Jonathan chose this; the side-view live check waits for the webcam).
  iPhone Camera app slow motion (240 fps) from the overhead spot: card clip, dev putts, validation putts.
  Reference: gate times from all 240 fps frames. Test: the same clip thinned to every 4th frame (60 fps), all 4
  offsets, run through the 60 fps gate method. Rule set before recording: on >= 8 validation putts that reach
  3 ft + 10 cm, every offset's 1'->3' within 1% of the 240 fps reference. Limits: shares calibration and ball finder
  with the reference (catches 60 fps sampling and tracking errors, not shared biases); not the live app (live =
  putt-check within 0.13% in milestone 6). Counts as a step toward milestone 7 validation, not validation.
  The 240 fps reference needs per-frame settings (moving threshold, gaps, tail) changed to per-second; that is set on
  the dev putts only.
- 2026-12-24: 240 fps thinning check, run (lab/slomo_prep.py writes frame times and mat area for Camera-app clips;
  lab/slomo_check.py). Clips 2026-12-25_slomo-card / -putts-dev / -putts-val (Jonathan's card, putts_dev, putts_val;
  renamed), 1920x1080, 239.90 fps, no dropped frames. Lens 42 in: matcal --f-px 1458 gives 1074 mm; rms 0.530 mm,
  max 3.22 mm; matcal_check on both putt clips: gaps 303.6/305.3/305.6/307.6, span +2.9 mm: PASS (9'-8' long
  again). The planned per-second run settings were not needed: putts are found on the thinned frames and the
  reference re-measures them from all frames. Dev (3 putts): all offsets within 0.13%.
  VALIDATION: FAIL (and short: 6 putts reached 3 ft + 10 cm, 8 needed). 5 of 6 putts: all offsets within 0.08%.
  Putt 2 (t 11.05 s): offsets 0/2/3 +1.84..+1.89%, offset 1 -0.65% vs the reference. Cause found after the fact:
  one false ball pick for one frame (frame 2937, at the picture's bottom-right edge, likely a foot) 740 mm from the
  ball, inside the +/-0.1 s fit window of the 3' crossing. moving_runs accepts any step over 2 mm/frame, however big,
  so the point joins the run and pulls the quadratic. It hit the reference and offset 1 (the frames containing it);
  by plain two-frame interpolation the true 1'->3' is 0.969 s: offsets 0/2/3 right within 0.1%, the reference 1.9%
  short, offset 1 ~2.5% short. The 60 fps method shares the weakness (offset 1). Output: lab/out/slomo_check/.
- 2026-12-24: False-pick fix (after the validation failure, so that clip no longer counts): a ball point farther than
  100 mm per frame (6 m/s at 60 fps) from the last kept point is dropped like a missed frame (gates.drop_jumps,
  MAX_STEP_MM; Swift GateTracker.maxStepMm; slomo_check reference: 25 mm per 240 fps frame, gaps 12 frames).
  Painted-line timer (PuttTracker, milestone 6) not changed; it has the same weakness.
  Checks: test_gates.py new case (740 mm pick 6 frames before or 2 after each gate, 12 rolls): 0.0000% change with
  the fix, up to 99% without; old rule PASS. GrooveCore tests 11/0 failures. gates_parity unchanged (1) 0.109%
  (2) 0.151% PASS. slomo dev unchanged (0.13%). For information only, old validation clip: putt 2 reference now
  0.9686 s (hand check 0.969), all offsets of all 6 scored putts within 0.08%; still 6 of 8 putts.
  "putts_val2" from Jonathan is a byte-identical copy of putts_val (same sha256); a fresh clip is still needed.
- 2026-12-24: 240 fps thinning check, fresh validation: PASS. Phone moved, so new card clip 2026-12-25_slomo-card2
  (matcal --f-px 1458, same lens: 1078 mm, rms 0.490 mm, max 2.35 mm). matcal_check on putts-val3: gaps
  302.8/306.1/305.3/308.1, span +3.2 mm: FAIL narrowly (the 9'-8' foot long again, as in every calibration; tape
  305); shared by test and reference, so it does not affect this check; absolute distances may be ~0.3% off.
  2026-12-25_slomo-putts-val3 (Jonathan's putts_val3), method frozen (false-pick fix included) before it was run:
  10 of 10 putts scored (rolled past the picture's 5' edge), 1'->3' 0.50-0.63 s, speed at 1' 1.14-1.46 m/s; every
  offset within 0.08% of the 240 fps reference (rule 1%). Means: 60 fps sampling and tracking add < 0.1% to the
  1'->3' time on medium-firm putts. Does not test: the live app (milestone 6: live = putt-check within 0.13%),
  shared calibration/finder biases, soft putts. Output: lab/out/slomo_check/val3.txt.
- 2026-12-24: Groove Lab: putting-direction picker relabelled "Ball rolls (in the preview)"; new "Mirror preview"
  switch (display only; overlays, mat area and the picker follow it; recordings and timing unchanged). Preview
  mirroring is no longer left to macOS.
- 2026-12-24: LIVE GATE VALIDATION, part 1: INCOMPLETE (6 of 8 putts). Webcam back. Card clip 2026-12-25T034246Z
  (camera turned: 9' on the picture's left; 17 stops, rms 0.492 mm; height 1129 mm at the assumed f 1640, Jonathan
  taped 37 in = 940 mm: unresolved). Overhead 2026-12-25T035743Z_putts-gate (60.08 fps, 0 missed, mat light 49) +
  iPhone putts_gate.mov (240 fps side view, from the webcam-tripod side). The live readout ran in painted-lines
  mode, not gates (log data/live/2026-12-25T035408Z_putts.csv; it also found 7' twice, so its labels past 7' were one
  foot off). Gate times therefore from live-sim (the recording through LivePuttTimer, gates, toward right): same as
  putt-check --gates --local within 0.0001 s, 0 skipped. 17 rolls, 7 reached 3 ft + 10 cm (several stopped at
  ~1.0 m, inside the margin). iPhone checker (lab/gates_val/: tick points from 7 ticks, residual 3.8 px at f1460;
  ball tracked against the frame 0.5 s earlier, because the mat light drifted and resting balls spoiled a median
  background; a person walked in front of the phone for a while). Clock fit on 14 putts' 1' crossings: slope
  1.000041, residuals within 4.7 ms. 6 putts scored, all within 2% at all three focal lengths: live minus iPhone
  -0.38..-0.90% (every one negative, mean ~-0.6%). Putt 9 not seen by the phone at a gate. Observation only (not
  acted on): with the taped 37 in height instead of 1129 mm the ball-height correction would lengthen live times by
  ~0.4%. Rule needs >= 8: 2 more putts (or a part 2). Output: lab/out/gates_live/compare.txt.
- 2026-12-24: LIVE GATE VALIDATION, part 2 + combined. Overhead 2026-12-25T044316Z_putts-gate (60.08 fps, 0 missed)
  + iPhone putts_gate2.mov (239.0 fps). Live readout again in painted-lines mode (still running from part 1; 3 rows
  added to its log), so gate times again from live-sim (= putt-check within 0.0001 s, 0 skipped). 5 putts, all
  reached 3 ft + 10 cm. The phone had moved: new tick boxes (residual 3.0 px at f1460). The ball was yellow: the
  iPhone tracker's white test (all channels > 110) missed it; --yellow tests green and red only (checker change,
  part 2 only). Clock on 5 putts: slope 0.999997, residuals within 0.4 ms. 3 putts scored (2 not seen by the phone
  at a gate): -0.74..-1.05%.
  COMBINED (parts 1 + 2, as milestone 5's two parts): 9 putts, all within 2% at all three focal lengths, worst 1.05%;
  rule (>= 8, each within 2%) met. Every putt negative (live shorter than iPhone, mean ~-0.75%): a systematic offset,
  cause not established (the camera height is a candidate: calibration 1129 mm vs Jonathan's taped 940 mm).
  Caveat: the live readout never ran in gates mode during either session; the gate times are the live code run on
  the recordings (live-sim). Output: lab/out/gates_live/part2/compare.txt.
- 2026-12-24: LIVE GATE VALIDATION, part 3 (readout in distance-from-start mode, live): overhead
  2026-12-25T051948Z_gates-live3 (60.08 fps, 0 missed, mat light 40), live log data/live/2026-12-25T051736Z_gates.csv
  (8 putts, 0 skipped), iPhone putts_gate3.mov (phone moved again: new tick boxes, residual 4.1 px at f1460; ball(s)
  white and yellow: --yellow test). Live = putt-check --local within 0.0005 s on all 8. Clock on 8 putts: slope
  1.000005, residuals within 0.6 ms. 6 putts scored: live minus iPhone -0.14..-0.70% at all three focal lengths
  (worst 0.70%). Putts 7 and 8: the phone tracker lost the ball for 25-33 ms at the 3' gate (checker needs a sample
  within 20 ms each side; not relaxed). Live session alone: 6 of 8: INCOMPLETE.
  All three parts: 15 putts within 2% (6 live, 9 live code on recordings), worst 1.05%, all negative (mean ~-0.6%).
  lab/gates_val/compare.py now takes a live gates log (part 3).
- 2026-12-24: MILESTONE 7 CLOSED, Validated (Jonathan chose to close on all three sessions rather than record a
  fourth live session). 15 putts within 2% of the iPhone (6 live, 9 live code on recordings), worst 1.05%, systematic
  ~-0.6%. Tag v0.10-gates.
- 2026-12-24: Milestone 8 started (Jonathan): iPhone app, Sound Check first; project as a Swift app package
  (Jonathan's choice). apps/iPhone/SoundCheck.swiftpm (open in Xcode): back camera per lens (main, ultra wide,
  telephoto), size and rate pickers (240/120/60/30 where offered), focus/exposure/white-balance lock, live fps,
  camera drops, light, shutter and ISO, phone temperature; records test clips with GrooveCore's ClipRecorder (same
  .mov + .frames.csv + .json as Groove Lab; HEVC 40 Mbps at 60 fps scaled with the rate, max 160 Mbps); share clips
  and a full format list by AirDrop. GrooveCore CameraCatalog on iOS now lists the ultra wide and telephoto lenses
  too (macOS unchanged). Status: Implemented (builds for iOS 17+ with xcodebuild, unsigned; not run on the phone).
  Signing: free Apple ID (Personal Team), no paid program; app must be reinstalled from Xcode every 7 days.
- 2026-12-24: Sound Check on the iPhone 17 Pro Max (iOS 27.3), first run: the app installed and ran (Jonathan).
  Format list (data/iphone_formats_2026-12-24.txt, measured from the device): main lens 1920x1080 up to 120 fps
  unbinned and up to 240 fps binned, 1280x720 to 240 binned, 3840x2160 to 120; ultra wide (106 deg) and telephoto
  (19.9 deg) also 1080p to 240 binned. Three 30 s test clips meant as 240/120/60 (064554Z, 064747Z, 064931Z) were
  ALL recorded at 60 fps (16.67 ms steps): the app started at its default 60 and a rate change while running did
  nothing until "Restart camera" (likely; not confirmed). 064554Z also: 47.7 fps mean, 100 camera drops, gaps of
  0.83 s and 5.4 s (cause unknown). 064747Z / 064931Z: 59.98 fps, 0 drops, 0 encoder skips, 1 "missed" each (count
  rounding). Fixes: lens/size/rate changes restart the camera; overlay shows the rate the camera is set to (red if
  not the one asked); CameraSession re-applies the rate if the session start reset it; on iOS the frame output
  gets the pixel format only (no width/height keys). Builds; not yet re-run on the phone.
- 2026-12-24: Sound Check iPhone, second run (fixed app; main lens, 1920x1080, focus/exposure locked, overhead,
  ~30 s each): 240 fps (065627Z, binned format): 239.902 fps, 7337 frames, 0 camera drops, 0 encoder skips, every
  step 4.168 ms (none over 1.5x), 613 MB; 120 fps (065751Z): 119.951 fps, 3634 frames, 0/0, every step 8.337 ms;
  60 fps (065853Z): 59.976 fps, 1839 frames, 0/0, every step 16.673 ms. "missed" 3/1/1 is the counter assuming
  exactly 240/120/60 while the camera runs at 239.90/119.95/59.98 (no gaps in the stamps). Frame arrival 9-22 ms
  after capture (p99 within 26 ms). Status: Milestone 8 Tested (one phone, one session, 30 s runs, room light).
  Not measured: longer runs (heat), picture-size steadiness with the lock, sharpness of the binned 240 format.
- 2026-12-24: Sound Check iPhone, check clip 2026-12-25T070235Z_test (Jonathan's check240; main lens, 1080p240
  binned, lock on, overhead; clear mat, card slid, walking and leaning, a step onto the mat at ~100 s, putts):
  162 s, 38855 frames, 239.903 fps in every 30 s stretch, 0 camera drops, 0 encoder skips, steps 4.166-4.171 ms,
  3.2 GB; frames arrive 10.6 ms after capture (p99 17.6, max 39 ms). Heat: no slowdown in 2.7 min (thermal state
  not logged). Picture size (phase correlation, every 0.5 s, vs 5 s): wood floor -0.01..+0.105%, painted 8'-5'
  ticks agree (median +0.06%): a slow creep to ~+0.07% over 2.5 min, no jumps (the iPhone as a Mac webcam jumped
  0.4-0.8% on refocus). Rule 0.05%: FAIL narrowly (OBSBOT ~0.07%). Shift under 1 px. Ball: 52.7 px wide (median),
  crisp edges and visible alignment line while rolling (binned format sharp enough by eye); ball finder found it in
  781 of 839 samples at 20 Hz over 118-160 s. Milestone 8 complete within these limits.
- 2026-12-24: MILESTONE 8 CLOSED, Tested (Jonathan). Tag v0.11-iphone. Milestone 9 approved: putt readout on the
  iPhone (calibration on the phone from a card clip, 240 fps recording, gate timing on every 4th frame, 1'->3').
- 2026-12-24: Milestone 9 core (In development). GrooveCore ClipCalibration.swift: calibrate from a card clip
  (moved out of matcal-swift; same 15-frame sampling as lab/matcal.py at any frame rate), focal length from a field
  of view, starting mat area from the card stops. LivePuttTimer.frameStride: use every n-th camera frame, renumbered
  0, 1, 2, ... (4 at 240 fps = 60 fps processing; the gate rules are per frame at 60 fps). matcal-swift --f-px,
  live-sim --stride, matcal_parity.py --f-px/--stops-grid. Checks on existing clips (no new data):
  matcal-swift output byte-identical to the old tool on 034246Z. matcal_parity on slomo-card2 (240 fps, f 1458,
  grid over the card stops): (a) 0.0000 mm PASS, (b) 0.622 mm PASS (rule 1.0), camera 1077.3 vs 1077.8 mm.
  live-sim --gates --toward left --stride 4 on slomo-putts-val3 with the Swift calibration vs slomo_check's 240 fps
  reference (Python calibration): 10/10 putts, 1'->3' within 0.13% (+0.05 -0.02 +0.13 +0.02 +0.02 +0.04 +0.08
  +0.10 +0.06 +0.08%). Search 14 ms average on the Mac; phone speed not measured. GrooveCore tests: 11, 0 failures.
- 2026-12-24: Milestone 9 phone app (In development; builds, not run on the phone yet). Sound Check gets a "Putt
  readout (1'->3')" section (PuttLabModel.swift): "Calibrate from this card clip" on any recorded clip (focal length
  from the recording format's field of view: 1920 px / 2 / tan(74.6 deg / 2) ~ 1260 px for the main lens, not
  measured; the camera height it gives is checked against a tape), mat area = card stops' extent + 80 px; readout uses
  every round(fps/60)-th frame; putt log Documents/live/<stamp>_gates.csv (Groove Lab's columns; frame numbers are
  used-frame numbers); clips recorded while calibrated carry the mat area, so live-sim can re-time them. AprilTag
  credit in an About section.
  Rules for Milestone 9, set before any new data:
  (1) phone calibration vs matcal-swift on the Mac on the same card clip, same focal length: grid within 1 mm.
  (2) live = replay: each live phone putt's 1'->3' within 0.2% of live-sim --stride 4 on the phone's own recording.
  (3a) phone live vs the full 240 fps reference on the same recording (slomo_check method): within 1%, >= 8 putts.
  (3b) if the OBSBOT runs the Groove Lab gate readout overhead at the same time (its own card clip): phone vs OBSBOT
  1'->3' within 2% on the same putts (gates are measured from each camera's own rest point; no clock sync needed).
  Also reported, no rule: camera height vs tape, frames skipped (behind), search time on the phone, phone heat.
- 2026-12-24: iPhone app renamed "In the Grooves" (was "Sound Check"; Jonathan), with the disco golf ball icon. Bundle
  id kept (io.inthegrooves.soundcheck) so the phone keeps its clips and calibration. Xcode scheme: "In the Grooves".
  Folder name apps/iPhone/SoundCheck.swiftpm unchanged; Sound Check stays the name of the camera test inside it.
- 2026-12-25: Milestone 9 first phone session (Jonathan): card clip 2026-12-26T053229Z_card (240 fps, 52.9 s,
  0 drops) and putts 2026-12-26T054258Z_putts recorded with the readout on. The putt log and the phone calibration
  were not sent. PROBLEM: the putts clip has 2973 camera drops (207.65 fps mean): 21 bursts of 0.50-0.88 s lost,
  ~every 4 s (about twice per putt), clean in between. The card clip (no readout) and the earlier check clip 070235Z
  (putts, no readout) had none, so the readout (or the screen updates it drives) is the suspect; not proven.
  Mac check, for information: matcal-swift on the card clip with f 1258.6 (the phone uses its exact format field
  of view, ~1260): 24 stops, rms 0.550 mm, camera 1035 mm. live-sim --stride 4 --toward right on the putts clip:
  11 runs, 9 timed (0.88-1.12 s 1'->3'), speed at 1' missing on 3 (drops near the gate). Not scored.
  Changes (not yet tested on the phone): camera frame queue at .userInteractive; the phone's putt timer queue at
  .userInitiated (LivePuttTimer(qos:); the Mac keeps .userInteractive); the camera now counts drop reasons (late /
  out of buffers / other), shown in the overlay and written to the phone putt log with search mean/max ms and the
  thermal state; the format list is built only on tap (it was rebuilt on every screen refresh).
- 2026-12-25: M9 rule (1) PASS. Phone calibration from 053229Z_card (data/clips/2026-12-26T053229Z_card_matcal.json,
  copied to lab/out/2026-12-26T053229Z_card/matcal_phone.json) vs matcal-swift on the Mac, same clip, same focal
  length (1260.25 px from the format's field of view, 74.59 deg): identical (k1, k2, rms 0.550 mm, camera 1036.3 mm;
  grid over the mat area 0.0000 mm, rule 1 mm). Camera height still to be checked against a tape. The phone putt log
  from the first session did not reach the Mac.
- 2026-12-25: M9 second phone session, 2026-12-26T061827Z_putts: recorded on the ULTRA WIDE lens (calibration is from
  the main lens), so not usable for timing; no putt was timed, so no putt log existed. Drops worse: 4338 (170.25 fps):
  a 5.7 s gap at the start, then 0.72-0.90 s bursts every ~2.9 s, slowly lengthening. Looking again at the first
  session, its bursts were also roughly periodic (every 3-5 s), not tied to putts as first thought. Cause unknown.
  Changes (not yet tested on the phone): drop reasons saved in each clip's .json (dropsLate / dropsOutOfBuffers /
  dropsOther); camera log Documents/live/<stamp>_camera.csv, one row a second whenever the camera runs (rate, drops by
  reason, recording, heat, light, readout timer frames / skipped / search ms / backlog / ball seen), shareable from
  Status; the readout refuses to start on a lens other than the calibration's ("Calibrated on" shown green/red); the
  putt log is created when the readout starts, so it can always be shared.
- 2026-12-25: M9 drop test (camera log data/live/2026-12-26T062459Z_camera.csv; clips 062618Z_rec-only, 062754Z_putts;
  putt log 062751Z_gates.csv empty). Main lens, 240 fps. Every drop is "out of buffers" (0 late, 0 other).
  A, readout on, not recording (~35 s): ~1900 drops; ball search 270-360 ms per search on the phone, timer behind on
  ~92% of frames. B, recording only (started 2 s after the readout stopped): 302 drops, all in the first 6.5 s, then
  24 s clean. C, both: 2333 drops (121.29 fps), searches up to 2.5 s, no putt timed live. Also 608 drops with
  neither on (06:25:23-31; probably the calibration being re-run: not confirmed).
  CAUSE (strong evidence): the phone app runs a Debug build (Xcode's default for Run). Same timer on the Mac,
  062754Z in real time with the phone's calibration: Debug 548.8 ms per search, behind on 1855/1909 frames; Release
  6.7 ms, behind on 0, 1 putt timed. ~80x. The Mac tools have always been run in Release (-c release).
  Fix: Xcode scheme Run -> Build Configuration: Release, then repeat the test.
- 2026-12-25: Repeat after Jonathan set Release (not confirmed: no camera log sent): 2026-12-26T064025Z_putts still
  3397 drops (187.03 fps), all out of buffers, in 0.51-0.87 s bursts every ~3 s, slowly lengthening. Frames reached
  the app up to 525 ms late (p99 418 ms; median 7.8 ms; the M8 check clip: p99 17.6 ms), so frame delivery itself is
  blocked during bursts. Only seen with the readout on. Cause unknown. Changes: screen refreshes from the readout and
  camera stats cut to at most 2 a second and only on change (each refresh redraws the whole panel; the calibration
  lens was re-read from disk on every refresh, now cached); "Share all logs" shares every log in Documents/live.
- 2026-12-25: Logs show the 064025Z run was still a Debug build (search ~300 ms in camera log 064020Z). First Release
  run (camera log 064603Z, clip 2026-12-26T064639Z_putts, throttled screen): search 4.4-5.1 ms average, 0 frames
  behind, 0 drops during 45 s of readout + recording. Drops only at moments: 49 + 6 before the readout, and one
  0.46 s gap (103 frames) at the very start of the recording. Arrival lag p99 11.7 ms. The drop problem is solved
  for running (Release build; whether the screen throttle also mattered is not separated).
  No putt timed (phone or Mac replay): the camera had moved since card clip 053229Z (mat ~230 px higher in the
  picture; the ball path ran along the top edge of the calibrated mat area). Needs a new card clip.
- 2026-12-26: M9 third phone session after Jonathan moved the setup: card clip 2026-12-27T015208Z_card (19 stops,
  rms 0.600 mm, max 2.63 mm, 0 drops) and 2026-12-27T015523Z_putts (144.7 s, 239.90 fps, 0 drops, 0 writer skips),
  readout on throughout. Rule (1) PASS again: matcal-swift on the Mac at the same f (1260.25) identical to the phone
  (grid 0.0000 mm). Camera height 1020.5 mm vs taped 42 in = 1066.8 mm: 4.3% low (the assumed focal length from the
  format's field of view is the suspect; not established). Phone search 4.5-6.9 ms mean, 0 frames behind.
  PHONE TIMED NO PUTT: the readout direction was "left" but the putts roll toward the recording's right. The
  picker said "in the preview", but the phone's preview is turned to the horizon and, pointing straight down, can be
  upside down from the recording (likely in session 1 too: its replay also needed --toward right). Design bug,
  not Jonathan's error. Rules (2) and (3a) are about live phone putts, so not scored for this session.
  For information, on this recording: live-sim --gates --toward right --stride 4 times 12 putts (0.686-1.113 s);
  slomo_check (240 fps reference, toward right): 12 putts scored, every offset within 0.16% PASS; the stride-4 replay
  within 0.13% of the reference on all 12. Rolls back toward the start (retrievals) are not timed, as intended.
  Fix (built, not run on the phone): picker now "To the recording's right/left" and a yellow arrow on the preview,
  drawn in recording coordinates through the preview layer's conversion, shows the way the readout times.
  Then (Jonathan found the recording's right/left labels confusing): the picker is replaced by a "Flip direction"
  button; the arrow is the only direction shown.
- 2026-12-26: First live phone putts timed (putt log data/live/2026-12-27T022244Z_gates.csv; Flip direction build;
  Jonathan saw the arrow pointing against his putts with the saved "left" setting and flipped it). 17 runs in 68 s,
  6 timed live (1'->3' 0.476-0.925 s, speed at 1' 0.87-1.53 m/s); 6 stopped before 3 ft + 10 cm; 6 short runs all
  starting from the same rest point (-35.0, 267.6 mm, repeated to 0.1 mm: a fixed object, not a placed ball;
  suspected, not checked). Search 5.2-7.3 ms mean, 0 behind, no new drops (144 from before the readout); thermal
  state fair on the last putt. No recording received, so rules (2) and (3a) cannot be scored; 6 < 8 putts anyway.
- 2026-12-26: M9 VALIDATION SESSION: rules (2) and (3a) PASS. Clip 2026-12-27T023709Z_putts (84.3 s, 239.91 fps,
  0 drops, 0 writer skips; readout started 12 s before recording), putt log data/live/2026-12-27T023657Z_gates.csv,
  calibration 015208Z (rule 1 PASS above). Phone timed 10 putts live, 1'->3' 0.39-0.61 s, speed at 1' 1.16-1.86 m/s
  (firm: every one rolled to the end of the tracked area, ~1.43 m). Search 4.2-5.6 ms mean, 0 frames behind,
  thermal state fair throughout. The 10 untimed runs (300-480 mm) are the ball dragged back with the putter.
  (2) live = replay: live-sim --stride 4 needs the phone's 1-in-4 phase, which counts from the readout start
  (unknown), so live-sim got --skip N and all four phases were run: every phase within 0.2% on all 10 putts (worst
  0.173%); phase 1 matches within 0.043% (the log rounds times to 0.1 ms = 0.025%). PASS whichever phase.
  (3a) phone live vs slomo_check's 240 fps reference: 10/10 within 0.148% (rule 1%, >= 8): PASS.
  slomo_check's own thinning verdict printed FAIL because of reference "putt 18" (1'->3' 0.023 s): checked on video,
  it is the ball being dragged back right-to-left with the putter, after a false ball pick at the picture's left
  edge (x 1 px, 100 px wide) became its rest point. Not a putt; the phone (and all four 60 fps offsets) correctly
  did not time it. The other 10 offsets x putts within 0.12%. Output: lab/out/slomo_check/phone_023709.txt.
  Reported, no rule: speed at 1' live vs reference within 0.2% on 8 putts, but 1.703 vs 1.628 m/s (+4.6%) on one
  and missing on one (both above 1.6 m/s: the +/-0.15 s fit reaches back toward the putter strike on fast putts;
  suspected). Camera height 4.3% below tape (above). Limits: one session, one mount, firm putts only, room light.
- 2026-12-26: Milestone 9 closed, Validated within those limits (Jonathan); tag v0.12-phone.
- 2026-12-26: Milestone 10 started: Dance Floor (In development). Jonathan chose: feet and mph on screen; roll
  distance estimated from a green speed setting (Stimpmeter, default 10 ft); name "Dance Floor", putt history
  "Tracklist". Model (lab/rollcheck.py, Python first): steady slowing after the 1 ft gate, distance from start =
  0.3048 m + v1^2 / (2a); a green of Stimp S ft slows the ball at a = 1.83^2 / (2 * S * 0.3048) (1.83 m/s = the
  published Stimpmeter release speed, not measured). On a real green the distance is an ESTIMATE.
  Dev fit, mat at the phone's current mount (data/live/2026-12-27T022244Z_gates.csv, the 6 putts that stopped in view
  and rolled >= 10 cm past 1 ft): mat deceleration 0.4418 m/s^2 (= Stimp 12.4 ft); predicted stops within 1.6%.
  Older logs not used: the webcam mount's tracked area ends ~1.2 m (those travels are exits, not stops) and
  015349Z had the wrong direction.
  RULE, set before the validation data: fresh phone session at the same mount, putts of mixed speed that stop in
  view (travel 0.405-1.30 m, speed at 1 ft logged); rollcheck.py check --decel 0.4418 --limit-pct 5: every such putt's
  predicted distance from start within 5% of the measured travel, >= 8 putts. Tests the steady-slowing model and the
  live speed at 1 ft on this mat; says nothing about real greens or the Stimpmeter conversion.
  Built (not run on the phone): GrooveCore RollEstimate.swift (port; RollEstimateTests match Python to 1e-9; GrooveCore
  tests 13, 0 failures). Phone app opens on the Dance Floor panel (DanceFloorView.swift): last putt in large type
  (estimated roll in feet on the chosen Stimp, measured ball speed at 1 ft in mph, measured 1'->3' time), Start/Stop
  (starts the camera with Sound Check's lens/size/rate if needed), Flip direction, green speed stepper (Stimp 6-15,
  0.5 steps, saved), Tracklist (last 50). "Sound Check" button opens the old setup/test panel; its overlay is hidden
  on the Dance Floor. Timing code unchanged.
- 2026-12-26: M10 roll check: PASS. First Dance Floor session on the phone (Jonathan: "looks pretty good"), putt log
  data/live/2026-12-27T025626Z_gates.csv, same mount and calibration (015208Z). rollcheck.py check --decel 0.4418
  --limit-pct 5: 12 stopped putts, predicted stop within -1.1..+3.1% of the measured travel (rule 5%, >= 8): PASS.
  One more putt stopped at 400 mm (below the 405 mm rule minimum; not scored). Search 5.2-8.7 ms, thermal nominal.
  Limits: speeds at 1 ft 0.39-0.72 m/s, stops 0.48-0.88 m (0.88-1.30 m and firm putts not covered); same mat,
  minutes after the dev data; nothing about real greens (Stimp conversion unmeasured).
  Again 8 short runs from one fixed spot (-37, 268 mm; 7 never reached 1 ft, one did, with no speed): between
  putts, so probably the ball being brought back; cause not checked. They showed in the Tracklist as empty rows:
  the Dance Floor now lists only putts with a measured speed at 1 ft (still all in the log). Built, not run.
- 2026-12-26: Milestone 10 closed, Validated within those limits (Jonathan); tag v0.13-dancefloor.
- 2026-12-26: Speed on fast putts (Jonathan's next item; In development). Dev data: 2026-12-27T015523Z_putts and
  023709Z (240 fps, already seen). lab/speed1_eval.py: truth = 240 fps quadratic over +/-0.04 s at the gate.
  FOUND: firm putts still slide at 1 ft: slowing 3-4.5 m/s^2 before the gate, ~0.5 by 0.15 s after (soft putts
  ~0.4 throughout). The old +/-0.15 s fit straddles that: -3.1..+4.4% vs truth at 1 ft (the 240 fps reference
  shared the same fit, so the M9 speed comparison could not see it). Effect on the Dance Floor: from 1 ft speed with
  steady slowing, the roll past 3 ft came out up to +43% too long on firm putts (the M10 check had soft putts only).
  60 fps candidates vs truth (both clips, 4 offsets): 1 ft +/-0.15 s worst 4.37%, +/-0.084 s worst 2.40%; 3 ft all
  ~1% (rolling). Chosen: FIT_HALF_S 0.084 (+/-5 frames at 60 fps, min 8 points), new speed at 3 ft (only on timed
  putts: a ball stopping near 3 ft bent the fit), and the roll estimate starts from the 3 ft speed when present
  (lab/gates.py, rollcheck.estimate_m; GrooveCore GateTracker.speedAtSecond, RollEstimate; phone log column
  speed_at_3ft_mps; Dance Floor). Swift replay (live-sim --stride 4) vs truth: 1 ft n 23 worst 2.80%, 3 ft n 13
  worst 0.99%. test_gates PASS; GrooveCore 14 tests, 0 failures. 1'->3' timing unchanged.
  OPEN: between 3 and 4 ft firm putts still slow 0.55-0.74 m/s^2 (v^2 from 3 ft with 0.4418 is 4-12% high at 4 ft):
  either the mat slows faster balls more or they are not yet purely rolling. Not resolved.
  RULES for a fresh validation session (set before it): phone live vs speed1_eval truth on the phone's own 240 fps
  recording: (A) speed at 1 ft within 3%, >= 8 putts of which >= 5 above 1.2 m/s; (B) speed at 3 ft within 2%, >= 8.
  Built, not run on the phone.
- 2026-12-26: Speed validation session. New card clip 2026-12-27T034757Z (Jonathan; camera had not moved: nadir
  within 1 px, height 1016.9 vs 1020.5 mm; phone calibration identical to matcal-swift). A first putts recording
  (035606Z, 10 putts timed live) was lost: the app stopped ~24 s after Stop recording, before the movie was closed
  (no moov atom; no crash report on the phone; cause unknown; Jonathan "got it to work" after). Putt log
  2026-12-27T032948Z (03:29, 10 putts, no recording) not scoreable.
  Scored: clip 2026-12-27T040158Z_putts (85.2 s, 239.90 fps, 0 drops, checksum verified), putt log
  data/live/2026-12-27T040122Z_gates.csv, lab/speed_val.py (output lab/out/2026-12-27T040158Z_putts/speed_val.txt).
  (B) speed at 3 ft: 10 putts, worst 1.21% (rule 2%): PASS.
  (A) speed at 1 ft: 10 real putts all within 1.52% (rule 3%), but only 4 above 1.2 m/s (rule asks 5): INCOMPLETE.
  The script printed PASS by counting an 11th "putt" at 04:02:02 (2.83 m/s, 798 mm): checked on video, it is
  Jonathan's foot (sandal) walking across the mat, no ball in view; the live readout and the 240 fps finder both
  took it for a ball. Excluded as not a putt. A user-facing problem: the Dance Floor showed it as a putt.
- 2026-12-26: Jonathan accepted rule (A) with 4 firm putts instead of 5 (all 10 within 1.52%). Speed fix closed,
  Validated narrowly: one session, one mount, putts 1.03-1.75 m/s at 1 ft. Roll estimate past 3 ft on firm putts
  still not checked against stops (the mat slows faster balls more than 0.4418; open).
- 2026-12-26: Milestone 11 started: Dance Floor target game (In development). Jonathan chose target + score, sounds
  generated in code. GrooveCore GrooveScore.swift (+ GrooveScoreTests; 16 tests, 0 failures): tiers by how far the
  estimated roll ends from the target: Perfect Pitch <= 0.5 ft (3 points), In the Pocket <= 1 ft (2), On Beat <= 2 ft
  (1), Off Beat (0); groove streak = putts in a row with >= 2 points. Game rules, fixed tiers (not scaled with
  distance); the distances are estimates. Phone: target stepper (3-20 ft) + "New" (random 3-12 ft), score, streak,
  reset, sounds toggle; result in large type with "x ft past/short of target"; Tracklist shows tier; panel scrolls.
  GrooveSounds.swift: synthesized notes (C major arpeggio / two notes / one note / low note; sparkle at streak >= 3),
  AVAudioSession playback + mix with others (plays on silent). Putt log adds stimp_ft, target_ft, estimate_ft,
  points. Check: lab/score_check.py recomputes estimate and points from the log.
  TEST (set before the session): score_check PASS on every scored putt of a phone session (>= 10 putts), sounds
  heard for each result, Jonathan's opinion of the feel. No accuracy claim beyond the estimate's own limits.
  Built, not run on the phone.
- 2026-12-26: M11 first phone sessions (putt logs data/live/2026-12-27T042040Z_gates.csv, 042402Z): score_check
  18/18 scored putts match (estimates within 0.001 ft, points identical):
  PASS. Problem: 5 of the 18 were not putts (1.49-2.13 m/s at 1 ft but stopped at 495-824 mm; most from the fixed
  spot near (-20, 270) mm): each scored Off Beat and broke the streak. A free-rolling ball cannot stop that soon:
  implied slowing after 1 ft 3.9-7.4 m/s^2 vs 0.4-0.74 for real putts. Fix: not scored or shown if the implied
  slowing after 1 ft exceeds 2.0 m/s^2 (rollcheck.free_roll, RollEstimate.isFreeRoll; still in the log, points
  empty). On all phone logs it removes exactly those 5, the foot at 04:02:02 (video-checked) and the fixed-spot run
  at 02:23:50, and no real putt. With it, session 1's best streak would have been 5. Threshold set from these logs:
  the next session is its test. GrooveCore 17 tests, 0 failures. Built, not run.
- 2026-12-26: M11 fix (built, not run on the phone): Jonathan reported the putt direction reads backwards whichever way it is
  set (arrow points against his putts flipped or not). Found: "Flip direction" was greyed out while the readout was
  on, so a flip during play did nothing. Flip now works at any time and restarts the gates in the new direction
  (a roll in progress is dropped). Not yet confirmed as the cause; the arrow itself still to be checked flipping
  while stopped.
- 2026-12-26: M11 putting green view (built; seen in the iOS Simulator only, not run on the phone). Jonathan asked
  for a green and an animation; chose: green replaces the camera picture on the Dance Floor (small camera preview
  bottom-left, "Camera"/"Green" button swaps them), golfer's view, faint tier rings (0.5/1/2 ft). App GreenView:
  hole and flag at the target, foot marks, mowing stripes; after each scored putt the ball rolls straight at the hole
  and stops at the ESTIMATED roll, slowing evenly as on the green speed set (real roll time, capped at 6 s), then the
  tier shows. Distance only: the putt's left/right line is not measured (not validated), so the ball always rolls on
  the line. Redraws only while the ball rolls (a busy screen was a suspect for camera drops: to be checked on the
  phone). Simulator-only demo: launch argument `-greenDemo <ft>` (layout check; not compiled for the phone).
  Simulator screenshots: 5.2 ft and 7.3 ft demo putts on a 6 ft target ended In the Pocket and On Beat.
- 2026-12-26: M11 green, round 2 (built; Simulator only, not run on the phone). From Jonathan's first look on the
  phone: (1) the small camera window showed the mat as a tall picture inside a wide box: the preview no longer
  follows the horizon (rotation coordinator removed) and is shown exactly as recorded (landscape, like the clips and
  calibration); the arrow is still drawn in recording coordinates. (2) Ball drops into the cup with a synthesized
  cup sound (two knocks and a rattle). Rule (display only, score unchanged): drops if the estimated roll ends from
  the cup's front edge to 17 in past (a published putting guideline, not measured). App GreenRoll (shared timing):
  the result sound now plays when the drawn ball stops or drops, not when the putt is timed. Simulator: a 6.4 ft
  demo on a 6 ft target reached the cup, dropped, showed "In the cup!" and Perfect Pitch. Sounds not heard yet.
- 2026-12-26: M11 cup sound redone to sound like a real drop (Jonathan's request; built, not heard on the phone).
  App CupSound (Foundation only): clack of the ball on the cup's plastic bottom after a 4 in fall, the cup's hollow
  air-column tone (~790 Hz, quarter wave of a 108 x 102 mm tube) plus plastic shell tones, bounces from physics
  (restitution 0.5, a guess) so gaps shrink and hits fade, then a soft settle. lab/cup_sound_wav.sh renders the same
  code to a WAV and plays it on the Mac. Measured on the WAV: hits at 0 / 0.14 / 0.215 / 0.25 s, levels
  0.71 / 0.37 / 0.16 / 0.10, strongest tones 790 and 1710 Hz. Whether it sounds real: Jonathan's ears.
- 2026-12-26: M11 screen controls (built; panel checked in the Simulator, camera view not run on the phone).
  "Hide panel" / "Show panel" button (top right of the green) hides the right-hand Dance Floor panel so the green
  fills the screen (remembered). Camera view: Jonathan saw the as-recorded landscape preview upside down, then
  mirrored, and wants his feet at the bottom: no automatic "up" exists with the phone pointing down, so the camera
  view now has Rotate (quarter turns) and Mirror buttons (shown when the camera view is big), display only, remembered;
  recordings, calibration and timing unchanged. The small window turns tall for 90/270. Arrow still drawn through
  the preview layer's conversion (should follow the turn and mirror: to check on the phone).
- 2026-12-26: M11 live green and deeper cup sound (built; live follower checked on a recording, not run on the phone).
  Camera view: Jonathan still saw his feet at the top (Rotate only showed on the big view): "Turn camera view" button
  added to the Dance Floor panel. Live green (Jonathan: "green follows the ball live"): GrooveCore LivePuttTimer.onBall
  (display only: each searched frame's time and ball pixel); app LiveBall follows the real ball (rest point, roll from
  150 mm out, live distance and speed); the drawn ball moves with it, carries on past the camera at the green's
  slowing, then eases to the timed estimate (keeping its speed when the needed slowing is 1/3-3x the green's) and
  drops or stops; result sounds play on arrival. Green scale now fixed per target (target + 4 ft) so it never jumps.
  Check: live-sim --live-ball (LiveBall.swift linked from the app) on 040158Z (stride 4): first try showed ~0.3 ft
  nudges before every putt (setting the ball) and speed lost at the mat's end (balls stop at ~4.65 ft); fixed (start
  at 150 mm; carry speed = top speed of the last 0.3 s). After: 11 live rolls for the 11 timed runs (incl. the foot
  that is not scored), no nudges; rolled 4.62-4.65 ft vs timer travel 1.408-1.419 m; carry speeds 0.47-1.27 m/s.
  Cup sound deeper ("too high pitched and tinny"): low thunk modes 150/220/360 Hz, faint 790 Hz, contact noise
  low-passed; measured: 98% of energy below 500 Hz (centre 228 Hz). Kept above ~150 Hz: phone speakers play little lower.
- 2026-12-26: M11 cup sound matched to a reference Jonathan supplied (data/clips/"Golf Ball Falling into Hole _ HQ
  Sound Effects.mp3", git-ignored; measured only, not shipped). 7 drops measured: no energy below 200 Hz, 57-66% in
  200-500 Hz, 21-30% in 0.5-1 kHz, 1-10% each above; cup tones ~365/445/533 Hz plus ~790-950 Hz in every drop; each
  tone dies at ~40-110 per second; 10-20 uneven hits over 0.6-1 s (rattle), the first loudest. My "deeper" version
  was wrong for it (33% below 200 Hz). New CupSound: those tones and decays, contact noise at 2-4 kHz, a seeded
  uneven rattle. Measured: <200 4% | 200-500 58% | 0.5-1k 31% | 1-2k 3% | 2-4k 2% | >4k 2%; tones 373/456/551/808/928
  Hz (earlier build); 11 hits over 0.74 s. Not heard by me; also suits phone speakers (nothing needed below 200 Hz).
- 2026-12-26: M11 fix: with the camera view big, "Hide panel" covered its Green button (both top right). The big camera
  view's buttons (Rotate, Mirror, Green) now sit bottom right. Built, not run on the phone.
- 2026-12-26: M11 cup sound changed to a ceramic cup (Jonathan's request): clear rings 1.18/1.63/2.79/4.12/5.6 kHz
  (typical range for a small ceramic cup, not measured), clink, low knock; same hit pattern; loudness normalised.
- 2026-12-26: Milestone 12 Undulation started (In development; Jonathan: build before the accuracy putting samples).
  Two Dance Floor modes: Flat (unchanged) and Undulation. Jonathan chose: generated greens with a severity setting;
  reading aids = colour slope map, grid draped over the slopes, dots rolling downhill (no arrows, no break-line
  preview); random hole 3-20 ft; scoring by distance from the hole, same tiers.
  GrooveCore GreenSurface (seeded height field: tilt + Gaussian humps/hollows) and PuttSim (rolling ball: slope pull
  (5/7) g x slope, Stimp slowing against motion; cup: centre within 54 mm at <= 1.3 m/s dead centre, less off centre:
  a rule of thumb, not measured). Launch speed sqrt(2 a E) from the measured Flat estimate E, along the tapped aim
  (the start line is not measured). Tests (PuttSimTests, 6): flat stops at E within 5 mm (agrees with Flat), straight
  uphill stops at v^2/(2(a+k s)), side slope breaks downhill, cup accepts slow / rejects fast and 10 deg off line,
  same seed same green, gradient matches height. Steepest slope over 50 greens: gentle 1.8%, medium 3.9%, severe 5.5%
  (severe toned down from 7.3%). App: UndulationView (golfer's view, tap to aim, aim shown in inches left/right of
  the hole, path played from the live ball's distance), panel mode/severity/New green/toggles, log columns mode,
  green_seed, severity, aim_deg, end_x_ft, end_z_ft, holed, from_hole_ft; score_check reads them. Simulator only:
  fixed a crash (timeline date just before the putt's start gave a negative path index) and the flag being clipped.
  Not run on the phone; GrooveCore 23 tests pass.
- 2026-12-27: Undulation rolling dots now ride the grid lines (Jonathan): white dots on the left-right lines slide
  with the side slope (the break), light-blue dots on the forward-back lines with the up/down slope; speed 2 ft/s
  at 4 % of that part of the slope (capped 3 ft/s); 110 dots; key added to the legend. Reading aid, not a ball
  simulation. Simulator screenshot only; not run on the phone.
- 2026-12-27: Undulation ball follows its curving route while the real ball rolls (Jonathan: "travel the route it
  takes instead of a straight line"). Before, the drawn ball went straight along the aim until the putt was timed,
  then jumped onto PuttSim's path. Now the live distance and speed drive it and the slope bends its heading
  (sideways pull (5/7) g x side slope, curvature = pull / speed^2); the trail is drawn as it goes; when the putt is
  timed it slides onto the simulated path over 0.6 s. Display only; the score is still PuttSim's. Simulator demo
  `-liveSeconds <s>` (with -undulationDemo) plays the rolling part first. Simulator screenshots (medium seed 7,
  11 ft, -3 deg): curve during the roll continues smoothly into the final path. Not run on the phone.
- 2026-12-27: Undulation green looks more real (Jonathan: "make the grass and flag pole more realistic"). All drawn
  in code, no images: sky and a tree line at the horizon, rough with grass blades (seeded per green), a collar
  around the green, mown bands 2 ft wide across the line, sunlight shading from the (exaggerated) slopes (also,
  milder, under the slope colours), cup with a white liner, round shaded flagstick with a shadow, waving flag with
  folds. Drawn only when the green, hole, aim or size changes. Simulator screenshots only; not run on the phone.
- 2026-12-27: Undulation scene, second pass ("more realistic"): soft blurred clouds; three rows of trees (far rows
  hazier and softer, crowns lit on the upper left); rough as clumps of blades; haze near the horizon; fine grain on
  the green and collar; soft sheen on the far green; vignette; ball shadow on the grass; flagstick shadow now points
  away from the sun like the others. The aim line is its own light layer, so tapping to aim no longer redraws the
  scenery. Scenery draw time on the phone not measured. Simulator screenshots only.
- 2026-12-27: Undulation grass, third pass ("more realistic grass"): the ground is one picture computed per pixel
  (GroundImage): each pixel traced back onto the green's drawn heights, then cut grass with soft mowing bands,
  coarser collar with a ragged edge, streaky long rough with dry patches, smooth light from the slopes (no tiles),
  haze far away; heights fade to level ground over ~1 ft-wide ring outside the collar (a steeper fade showed a false
  dark bank). Slope colours keep the grass texture. Near rough keeps a few drawn blade clumps. 33-37 ms per picture
  in the Simulator (Mac); phone time not measured.
- 2026-12-27: Milestone 13 3D Dance Floor (RealityKit) started; In development. Jonathan chose RealityKit and a 3D
  Dance Floor first, approved the rules below and the iOS 18 minimum (phone runs iOS 27.3).
  Rules set before testing (phone, 10-minute putting session, live readout at 240 fps, "3D green" on):
  (1) 0 dropped camera frames; live timing = live-sim within 0.2% (graphics must not hurt timing);
  (2) render fps median >= 60 during putts, no 0.5 s stretch under 30; (3) memory not growing over the session
  (numbers reported); (4) heat "fair" or better.
  Built: GrooveCore GreenMesh (rings around the cup straight from GreenSurface heights; ribbons; tests: vertex
  heights = surface to float rounding, triangle centres within 0.037 mm, triangles face up, normals = slope; 28
  GrooveCore tests pass). App: Green3DView/Green3DScene (green, collar, rough out to 170 m on the same surface;
  cup with liner and the hole cut in the green; 7 ft flagstick, swaying flag; 80 trees 38-110 m out; sun with
  shadows; sky that also lights the scene; dimpled 1.68 in ball that rolls; slope grid, tier rings, dashed aim,
  rolling dots; slope colours; tap to aim by tracing the tap onto the green; crouched camera 1 m up, 2 m back,
  moving half as far as the ball and watching it). GrassTextures: all pictures generated in code (original).
  Panel: "3D green (test)", "Exaggerate contours x3 (display only)". Ball = the same PuttSim path / live route as
  the 2D view (by construction). Log columns green_view, render_fps_median, render_fps_low (last 6 s), memory_mb.
  Simulator only so far (Mac GPU; says nothing about phone speed): set-up 271 ms, ground 83 ms; screenshots of
  a demo putt (medium seed 7, 11 ft, -3 deg: 5.1 ft from the hole, same as 2D) and slope colours (match 2D).
  Not run on the phone.
- 2026-12-27: Fix: Undulation ball went far right and then back up into the hole (Jonathan's screen recording
  01-13-31: 5 ft hole, medium green, aim 8 in left, scored "Holed"). Cause: until the scored result arrived (~1 s
  later) the drawn ball followed the real ball's distance on the mat (no cup, mat's slowing, not the green's), so
  it rolled on past the hole breaking right; the 0.6 s blend then pulled it back to the scored path in the cup.
  Fix: LiveBall signals when the ball first passes 3 ft (with its speed); the green then rolls PuttSim right away
  from that speed (same estimate as the scored result: flat roll from the 3 ft speed, launch speed that rolls it)
  and plays that path from where the ball is; the scored result only corrects it a little. The live route now
  covers only the first 3 ft. Dashed trail = where the ball was actually drawn. Applies to 2D and 3D.
  Simulator check (demo, -preview3ft): one smooth curve, no swing back. Not yet on the phone; the mat case
  (real ball rolling longer than the virtual green) can only be checked there.
- 2026-12-27: Realistic undulation greens (Jonathan: "simulate the ball rolling how it would with the undulation.
  Please make realistic undulation putting holes"). GrooveCore GreenSurface gains a realistic model
  (init(seed:severity:holeM:)); the classic greens are kept unchanged so old logs replay. A whole green (~20 x 26 m,
  wobbly outline): back-to-front fall, side tilt, sometimes a tier (tanh step), long ridges and swales, gentle rolls.
  The hole is cut where the ground within 0.6 m is fairly flat, the ball start and putt on the green; same seed =
  same green, a new distance cuts a new hole. If no spot is flat enough in 600 tries, the whole green's relief is
  scaled down until one is (recorded as `relief`). Rules set before (RealisticGreenTests):
  (1) slope within 0.6 m of the hole <= 1.5 / 2 / 2.5 % (gentle / medium / severe), 200 greens each: first run FAILED
  (1, 1, 3 greens slightly over; placement checked 9 points, the test 48). Placement now checks the same 48 points
  with a 3% margin: PASS 0/600 over (worst 1.45 / 1.93 / 2.45 %); 1 severe green of 200 softened.
  (2) ball and hole area on the green: PASS. (3) gradient = derivative of height: PASS (1e-7).
  (4) every hole holeable (12 greens per severity, aim within 45 deg): first run FAILED (2 greens) with a coarse
  search (1 deg, 0.15 m pace steps); severe seed 9 (20 ft up an ~12% tier face) holes only in a narrow window
  (aim 5.75 deg, pace 10.9 m on flat). Finer search (0.5 deg, 0.05 m): PASS 36/36. Changed the search, not the green.
  Statistics (200 greens each): relief median 0.32 / 0.48 / 0.73 m; tiers 14 / 41 / 72 %; steepest point on the
  straight putt line median 1.3 / 1.9 / 2.6 %, 90th percentile 1.9 / 5.2 / 8.5 %. Physics unchanged (PuttSim).
  App: Undulation uses the realistic model (cached per seed/severity/hole); 2D and 3D draw the real outline and
  collar; grid and flow dots stay in the area around the putt; 2D height exaggeration 2x on realistic greens
  (was 6x); log column green_model. GrooveCore 32 tests pass. Simulator screenshots (medium, severe, 3D slope map,
  3D demo putt) look right; phone build succeeds; not run on the phone. Simulator crashed once in its audio service
  when the result sound played (Simulator only; rerun with sounds off). Open: the ground outside the green keeps
  the green's tilt (no fade in 3D); real-green slope figures are generated, not measured.
- 2026-12-27: Fix: Undulation ball went right, stopped, then slid back toward the line when the result came
  (Jonathan's screen recording data/clips/snap_right.MP4: 5 ft hole, medium green; the drawn ball stopped ~1.2 ft right
  of the hole, sat ~2 s, then slid in ~0.4 s to the scored stop, "Off Beat, 2.2 ft"). Cause: the early 3 ft path used
  LiveBall's speed (a fit over the 0.1 s before 3 ft) and its current distance, while the score uses the readout's
  fitted speed at 3 ft (+/-0.084 s around the crossing). On clip 040158Z (stride 4, 10 timed putts) LiveBall's speed
  read 0.6-2.8% high, so the early path rolled farther and broke more. The phone log of the snap putt is not on the
  Mac, so its own numbers are not confirmed. Fix: GrooveCore GateTracker.onLastGateSpeed (LivePuttTimer passes it on)
  reports the readout's own speed at 3 ft ~0.1 s after the crossing (same crossing and fit code as the result, on the
  frame times known so far); the green's path starts from it, and the estimate is worked out as the score's
  (RollEstimate from the 3 ft speed). Check, live-sim on 040158Z: early vs scored speed at 3 ft within 0.19%
  (9 of 10 within 0.08%); readout results identical to before the change (11 runs). Phone build OK; not yet on the phone.
  Still a slide if the score falls back to the 1 ft speed (ball stopped within 10 cm past 3 ft).
- 2026-12-27: Fix, second pass (Jonathan: "still snaps left after the putt ... I need the ball to react and sit
  where it would if these were realistic greens"; no new recording or log, so judged from snap_right.MP4 and the
  code). The ball now rolls once: when the readout's 3 ft speed arrives, the model rolls the putt on the green
  (PuttLabModel.earlyRoll) and the drawn ball plays that path; the score uses the same path when the result is the
  same putt (3 ft crossing within 0.02 s) and its 3 ft speed agrees within 2% (the result's own estimate is still
  logged). Otherwise the result is rolled again (old behaviour; logged). Also: a stopped drawn ball (or a carried
  one) went idle 3 s after stopping; a result arriving later replayed the putt from the start. Now 15 s.
  Log columns path_from (early_3ft / result), early_speed_3ft_mps. Check, live-sim stride 4 on 040158Z and 023709Z:
  20 of 20 timed putts pair with their early roll (crossings within 0.001 s). Phone build OK; not yet on the phone.
  Limits: putts timed without a 3 ft speed (stopped within 10 cm past 3 ft, or never reached it) still get a path
  from the result, which can blend; the start of the path still blends (0.6 s, while rolling) from the live route.
- 2026-12-27: Milestone 14 started, In development: putt lifecycle and physics from the first frame (Jonathan's
  brief on realistic putting; he chose "wait, then pure physics" and "milestone 14 first"; cup model = 15, engine
  split and replay = 16). Audit: PuttSim already rolls by the green's gradient at a fixed 1/240 s step (slope pull
  (5/7) g, Stimp resistance, roll-back, more break when slow); what was not physics: the drawn ball copied the mat for
  the first ~3.3 ft and blended onto the roll; camera "new roll" events could reset an active putt; a stopped ball
  went idle after 3 s. Built: GrooveCore PuttLifecycle (ready -> detecting -> simulating -> settling -> result ->
  rearming; camera events and duplicate results during a putt are counted and ignored); PuttSim.sample (the picture
  samples the fixed-step roll between steps, same at any frame rate); GreenSurface(shapes:holeM:) for named test
  greens. App: the virtual ball waits at the start until the readout's 3 ft speed (or the result) arrives, then rolls
  PuttSim in real time from the start line (no copying, no blend); the score is that roll; result held 5 s, then the
  ball returns to the start. Physics debug readout (panel toggle): phase, time, distance, speed, acceleration, slope,
  elevation, resistance/Stimp, launch source and delay. Log columns launch_delay_s, ignored_events (path_from now
  early_3ft / result / ignored). Rules set before testing, PuttScenarioTests + PuttLifecycleTests (12 tests):
  flat / uphill 2% / downhill 2% / uphill 4% stops within 1 mm of v^2/(2(a +/- k s)): PASS (to 0.1 mm); breaks
  mirror exactly: PASS (+/-0.398 m); double breaker changes sideways push: PASS; symmetric ridge and valley crossed
  stop as on flat within 1%: PASS (0.2 mm); far side of a ridge: first check FAILED as written (wanted a speed gain on a
  4.5% ridge, where the pull 0.32 is below the resistance 0.55; my stated rule allowed "or slows less"); check
  corrected (gentle ridge slows less: 0.231 vs 0.549; steep 12% ridge speeds up: PASS); rests inside a valley: PASS;
  rolls back on 12%: PASS (top matches formula); energy balance on 60 generated greens within 0.5%: PASS (0.177%);
  lifecycle (noise ignored, duplicates ignored, late result waits, no result rearms, false start): PASS.
  GrooveCore 44 tests pass. Simulator demo (severe, 12 ft): ready -> simulating -> result (ball stays) -> ready.
  Expected launch delay from the recorded sessions (1'->3' 0.43-0.71 s): about 0.6-1.0 s after the roll starts
  (estimate; the phone log measures it). Phone build OK; not run on the phone. Not done in 14: cup lip-outs (15),
  start line from the camera, Stimp/mat calibration, engine split and replay (16). The 3D camera still follows the ball.
- 2026-12-27: Milestone 14 first phone sessions (logs 211109Z and 212737Z, copied to data/live; severe green, 5 ft
  hole, Stimp 10, 3D on, 240 fps readout). 14 timed putts, all launched from the 3 ft speed and scored on the roll the
  ball played (path_from early_3ft 14/14; 0 results ignored, 0 putts launched late from the result). Camera events
  ignored during putts: 3 and 5 (counts per session; in the old code each could have reset the drawn ball). 6 untimed
  runs (hand/foot, no 1 ft crossing) logged, not scored. Launch delay 0.667-0.966 s (median 0.82 s), inside the
  0.6-1.0 s estimate; faster putts launch sooner. Camera drops 0, thermal nominal, 3D render median 60.0 fps, lowest
  0.5 s 40.9 once (else >= 59.2). Memory 394 -> 486 MB in the first session (jump at 21:12:37), 409-412 MB in the
  second: growth not explained (M13 rule open). "Ball never moves after stopping": met by construction on all 14
  (scored path = played path); Jonathan's eyes on the phone are the check of that, not the log.
- 2026-12-27: Jonathan: "it never snapped from what I noticed. It looks good so far." Milestone 14 closed, Tested
  (one session, one green, 5 ft hole); tag v0.14-lifecycle. Open: memory jump in the first session; cup model (15).
- 2026-12-27: Milestone 15 cup model started, In development (Jonathan: "yes start"). GrooveCore CupPhysics from
  S. J. Hogan & M. Antali, "Mechanics of the golf lip out", R. Soc. Open Sci. 12: 250907 (2025), spin-free rim model
  after B. W. Holmes, Am. J. Phys. 59, 129-136 (1991): literature values, not measured. When the ball's centre reaches
  the rim (0.054 m from the hole's centre): above the separation speed sqrt(g r/(1 - offset^2/R^2)) it flies across
  and drops if it falls far enough before the far edge (set so dead centre drops up to Holmes's 1.626 m/s), else rolls
  over; slower, it rolls on the rim (paper eq. 4.11): drops if it tips all the way in, else lips out, going round the
  hole by the paper's sweep integral and leaving with the same speed and offset. PuttSim cup .rim is the default;
  .speedLimit (the 1.3 m/s rule) kept for old logs. Result.cupEvents; log columns cup_model, cup_events; debug readout
  shows the cup's events after the roll. Rules set before (CupPhysicsTests): paper's lip-out boundary at 0.94 R:
  0.318 vs 0.316 m/s PASS; separation speed 0.590 / 0.684 vs 0.594 / 0.689 PASS; lip-out example sweep 1.016 vs
  1.058 rad PASS (4%); dead centre 1.62 in / 1.63 over PASS; PuttSim straight putts at 0.3/1.0/1.6 m/s drop, 1.7 rolls
  over and stops 2.6 m past PASS; lip-out keeps offset (50.2 mm in and out) PASS and turns 0.380 vs 0.367 rad PASS;
  speed kept: first check FAILED as written (-1.1% vs 1%) because the speeds were read one step either side of the rim
  and include 1-2 steps of green resistance; check corrected for that (the model sets the exit speed to the entry speed
  exactly): PASS. Holes still all holeable. GrooveCore 48 tests pass. Simulator: a lip-out on severe seed 7 (aim
  -5.5 deg, 8 ft pace) curls round the cup and stops ~1 ft right. Capture is wider than before (1.626 vs 1.3 m/s dead
  centre). Not modelled: spin, slope at the cup, the far edge slowing a fly-over, the ball dipping while on the rim
  (drawn on the rim circle), flagstick. Phone build OK; not run on the phone.
- 2026-12-27: Simulator screen recordings for a social video (data/clips/social_2026-12-27, git-ignored): 7 demo
  putts (3D holed, slope map + dots, physics debug, lip-out, roll-over, 2D slopes, flat 2D). All are Simulator demo
  putts (typed pace and aim, PuttSim output; not measured, no camera). App: Simulator-only `-hideCameraPreview YES`
  hides the empty camera box (SoundCheckApp.swift; compiled out on the phone).
- 2026-12-27: Ready ping and putt replay (Jonathan's request), Implemented. GrooveCore RestWatcher (GateTracker's rest
  rule: 0.5 s, 4 mm, 5 points; plus points spanning 80% of the 0.5 s and 80% of them near the median; re-arms on a
  20 mm move or 0.5 s unseen) + RestWatcherTests (7, pass; 55 GrooveCore tests pass). App: the ping plays once per
  rest when the app will take a putt (Undulation: lifecycle ready; Flat: live ball not rolling); its own audio node;
  panel toggle "Ready ping". Log columns ready_ping_before_1ft_s, ready_ping_offset_mm. live-sim --live-ball (recorded,
  not the app's gating): 040158Z 11/11 and 023709Z 11/11 timed putts had a ping within 2.3 mm of their start point,
  0.29-2.70 s before the 1 ft crossing; 26 and 30 pings in all (balls stopping after putts also rest). Replay
  (Undulation 2D and 3D; not Flat): 1 s after the result, the putt's simulated roll is drawn again with a REPLAY
  banner counting the distance travelled along the path (simulated, ft); "Replay" button plays it again when no putt
  is in play; display only (not scored, not logged); a new putt stops it. Simulator: auto replay seen in 2D (holed,
  14.0 ft) and 3D (lip-out, 12.3 ft); the button tap and the ping on the phone are not yet tried.
- 2026-12-27: Phone session 033529Z (new build; card 034757Z; severe greens, 3D): 13 scored putts, all 13 had a ready
  ping before them within 1.5 mm of their start (0.55-14.1 s before the 1 ft crossing); one unscored run started
  377 mm from the last ping. 1 holed (cup_events "captured"); no lip-out or roll-over seen (12 never reached the
  cup): cup model still needs a phone check with putts that reach the cup. Camera was at 60 fps (the app started at
  60 every launch). 152 drops (out of buffers) in one ~3 s stall before the first putt (one ball search 1.7 s; log
  rows missing 03:35:42-44; cause unknown); 269 more after the readout was stopped. Render 60 fps median. Session
  025358Z was the M14 build (no cup or ping columns): 14 timed putts, 3 holed, 0 drops, 60 fps camera.
- 2026-12-27: Camera defaults to the highest rate the lens offers at the size (240 at 1920x1080 on the main lens),
  also after a size change; still pickable. Made-putt replay: the view zooms to the cup over the last 1.3 s of the
  roll (3D: camera flies to 0.75 m short of the cup; 2D: picture scaled 2.4x about the cup) and the "Groove Drop"
  plays (GrooveDrop.swift: groove/sound-wave rings, music notes out of the cup, "IN THE GROOVE!", cup knock + Perfect
  Pitch chord if Sounds on), 2.8 s, then back out. Camera view: ball spotlight (BallSpot; dims all but a circle
  around the ball, ring green when set and ready, white otherwise; display link at 30 Hz, no SwiftUI refresh).
  Simulator: zoom and Groove Drop seen in 2D and 3D; spotlight not seen (needs the camera).
- 2026-12-28: No sound reported on the phone (Jonathan). Found in the code: the sound engine started once and was
  never restarted; iOS stops it on an audio route change (Bluetooth glasses or headphones connecting), a call, Siri
  or another app taking the audio, and every later sound was then silent. Likely cause, not confirmed on the phone.
  Fix: each sound restarts the engine if it is stopped, and route-change / interruption / reset notifications restart
  it early. New "Test sound" button (Dance Floor, beside Sounds): plays the ping and a chord and shows where the
  sound went (speaker or Bluetooth device name) or why it would not start. Status: Implemented (phone build only).
- 2026-12-28: Disco ball in place of the flag (Jonathan), all greens (3D, 2D Undulation, Flat). 3D: mirror-tile ball
  (metal, flat facets) turning on the flagstick; the stick is now ~4 ft (1.15 m) instead of 7 ft so the ball is in view
  from the golfer's eye (a 7 ft top is above the picture). Made-putt replay is now a disco party (4.0 s, was 2.8): the
  ball comes down the stick to hang over the cup, the green around the cup turns into 1 ft dance-floor tiles flashing
  in four groups on a 0.3 s beat, coloured light spots turn around the cup with faint beams from the ball, the sun
  dims; the Groove Drop notes, rings and title play on top. Display only (the putt, its scoring and the cup model are
  unchanged). Simulator: seen in 3D and 2D (demo putt, severe seed 10, 14 ft); clips 10/11 in the social folder
  (simulated demo putts). Not seen on the phone; render fps during the party not measured. Status: Implemented.
- 2026-12-28: Party lights down (Jonathan): white lights instead of colours (floor tiles in bright / soft white,
  white spots and beams); the scene dims (sun and sky light to ~10%, a dark veil over the sky in 3D, a dark wash in
  2D). The 3D disco ball has its own sky light so it stays bright. Simulator: seen in 3D and 2D; clips 10/11 redone.
- 2026-12-28: Disco flag (Jonathan): the flag is back, covered in mirror sequins (3D: flat sequins tilted at random
  on both faces of a dark cloth, catching the light as it swings; 2D and Flat: twinkling sequin grid). After a made
  putt the flag drops down the stick, twirls and shrinks while the disco ball grows in its place (GrooveDrop
  discoMorph), and turns back into the flag before rising at the end. Simulator: seen in 3D and 2D; clips 10/11 redone.
- 2026-12-28: Dance Floor panel redesign (Jonathan: "modern looking that fits our theme and easy to use"). New
  GrooveTheme.swift (dark club panel, the yellow-orange-pink groove gradient, tier colours; cards, chips, segments,
  -/+ steppers, stat tiles, MEASURED / ESTIMATED / SIMULATED tags). Order: status light + big Start putting / Stop;
  last putt (tier badge, big number, tags; demo putts tagged "demo, not measured" instead of measured); score / groove /
  putts tiles; hole distance; folding sections Green, View, Sound, Camera (open state remembered); Tracklist as a
  numbered playlist. Same controls and behaviour as before. "Sound Check" button is now "Setup". Simulator-only
  `-panelScroll green|tracklist` for screenshots. Simulator: seen (top, middle, lower); not seen on the phone.
- 2026-12-28: Setup page (Sound Check) in the same look (SetupView.swift replaces the system form): Camera card
  (running light, lens / size / rate menus, Start / Restart / Stop, lock chip, format list); Calibration card
  (status, lens badge green if it matches, 3 numbered steps, clip name, big Record clip button, temperature); Clips as
  cards (size / fps / frames / MB, missed / drops / skips in green when all 0, Share, Calibrate, trash with a delete
  confirmation instead of swipe); folding Readout test, Status & logs, About. Same controls and behaviour. Live
  camera stats box restyled. Simulator: seen (no camera or clips there); not seen on the phone.
- 2026-12-29: Course mode milestone C1 (branch feature/course-mode): hole data, scoring and turn logic, GrooveCore
  only (no app changes). GreenSurface: course init (stored shapes + outline + size, seen from any ball position: ball
  at the origin, cup straight ahead, so PuttSim, the cup model and the views are unchanged), greenPoint / puttPoint,
  per-green size (generated greens keep 10 x 13 m), equality now also compares placement and shapes (equal for every
  generated green, so no change there). CourseHole.swift (CoursePoint, CourseGreen, CourseHole, Course; readable JSON
  shapes: plane in %, tier and ridge with angles in degrees; Course.bundled loads Courses/*.json, shipped inside the
  app). CourseRound.swift (1-4 players; Ready gate; each player finishes the hole; order lowest previous score first,
  ties keep order; max double par; gimme off / N ft; collar 1 ft plays as it lies, farther +1 and replaced 1 ft inside
  where it left the green; undo until the next player taps Ready or Next hole; standings with shared places; save /
  load as JSON incl. undo). Sample course practice.json (1 hole, "Tuning Up", 19.6 ft, par 3). CourseTests: 21 tests;
  full GrooveCore suite 76/76 pass. Phone and GrooveLab builds OK; Simulator: Undulation 2D/3D and Flat unchanged
  (same demo result). Status: Implemented (rules engine Tested by unit tests; nothing on the phone yet).
- 2026-12-29: Course mode plan changed (Jonathan): Quick Set (5 holes, par 15, Set 1/2/3), Groove 9 (own 9 holes,
  par 27), The 45 (Sets 1-3 in order, 15 holes, par 45; scorecard after each set). Sets defined once, par from the
  hole data, save after every putt, multiplayer the same in all modes. Order: C2 one hole, Set 1 as a Quick Set,
  multiplayer, Groove 9, Sets 2 and 3. Replaces "The 45 = 5 holes" above.
- 2026-12-29: Course mode milestone C2 (branch feature/course-mode): one playable hole, one player, in the app.
  Dance Floor mode "Course" (practice hole "Tuning Up"): Next up card with Ready (putts count only after Ready),
  next putt from where the ball stopped (the green turns so the view is behind the ball), caption and panel card
  with hole, par, stroke, distance to the cup and uphill/downhill, aim fine-tune (+/-0.5 deg), Undo last putt,
  Restart hole / Play again, Hole complete card (score vs par) after the replay. Stimp set by the hole. Round saved
  after every putt (Application Support/course_round.json) and resumed on launch. Log: mode "course", columns
  course_hole, course_stroke, course_result. GrooveCore: CourseHole.outcome(path:holed:cupEvents:from:) + test
  (CourseTests 22, full suite 76/76 before it, 22/22 course after). Simulator (made-up demo putts, -courseDemo):
  2D and 3D flows seen: miss -> view moves behind the ball, holed in 2 -> "2 birdie"; off the back -> "+1, placed
  1 ft inside", next putt stroke 3; Undo -> back to stroke 1 at 19.6 ft. Flat and Undulation unchanged (same demo
  result). Phone build OK. Not done: any phone or real-putt test. Holes over ~1.6 m/s putt speed are unvalidated
  (fast-putt check pending). Undone putts stay in the Last putt card / Tracklist. Status: Implemented (Simulator).
- 2026-12-29: Course mode milestone C3, Set 1 as a Quick Set (branch feature/course-quickset). GrooveCore: sets stored
  once (Courses/set1.json), CourseMode (practice, Quick Set 1/2/3, Groove 9, The 45 = Sets 1-3 joined), Course
  sections (one per set; old files = one section), par per section always added up from the holes, round knows
  when a set ends and adds up each set (for The 45's set scorecards later). Set 1 "warm-up" rule written before the
  holes: 5 par-3 holes, Stimp 11, 12-20 ft, cup area <= 1.5 %, start-to-cup line <= 2 %, each holeable in the
  simulation. Holes: Needle Drop 12.0, Opening Act 14.0, Bassline 15.0, Slow Groove 17.0, B-Side 19.0 ft (two greens
  softened after a first failing run; the rule unchanged). Tests: CourseTests 25, full suite 80/80. App: round picker
  (Quick Set, Set 1 / 2 / 3, unshipped sets "Coming soon", practice hole) over the green and in the panel, no round
  starts by itself any more; no putt taken in Course mode without a round; Next hole; "Round so far"; end-of-round
  scorecard (per hole, total, vs par; Play again / New round); New round asks first. Simulator: full Set 1 demo
  round (made-up putts) played through to the scorecard (18, +3). Flat and Undulation unchanged. Phone build OK.
  Note: an incremental build left set1.json out of the app once (Clean Build Folder fixes it). Status: Implemented
  (Simulator); nothing on the phone yet.
- 2026-12-29: Course mode milestone C4, multiplayer pass-and-play (branch feature/course-multiplayer), app only
  (the C1 engine already ran 1-4 players). Round picker: 1-4 players, name (up to 14 letters) and ball colour each
  (tap the dot: next free colour), saved for next time; Start stays in view with 3-4 players. Next up card in the
  player's colour, "Pass the phone to <name>" on their first stroke; the 3D ball takes the player's colour (real
  balls stay white); the view moves to the next player's ball after the replay. Panel: "<name> to putt" and live
  standings (place, shared places as T1, total, vs par). Hole card: each player's score and round so far. Round
  card: winner or "Tie: A & B on N", scorecard with colour dots. Log: new column course_player. Simulator
  (made-up demo putts): 2 players on the practice hole: Player 1 picked up at the 6-stroke maximum, view moved to
  Player 2 (pink ball, stroke 1, 19.6 ft); full round to "Tie: Player 1 & Player 2 on 4"; 2-player Set 1 round
  started fine (hole 1 played by both; the rest not recorded: Simulator slowed by a build). Phone build OK.
  Not done: phone; the 2D green still draws a white ball. Status: Implemented (Simulator).
- 2026-12-29: main fast-forwarded to course mode C1-C4 (local, not pushed). The Saturday Wax record (branch
  feature/saturday-wax, 084e9b4) is parked, not merged: Jonathan chose "Saturday Floor" instead.
- 2026-12-29: Saturday Floor made-putt celebration (branch feature/saturday-floor, from main). Plan approved: normal
  yellow flag that crossfades out while the mirror ball lowers in over the cup; square 1 ft tiles around the cup
  (to 1.25 m, following the green's slope) in #ffb21a / #ff5a1f / #e0218a / #7a2cc9, lighting outward ring by ring
  over 0.6 s with a cream (#ffe7b0) flash on the leading ring, then every tile one colour on per 0.6 s beat (100
  BPM; materials only change on a state change); fade in 0.35 s, hold to 4.1 s, out 0.9 s (5.0 s). The live make
  celebrates (no automatic replay for makes; Replay still shows it). Slope dots, grid, distance rings and legend
  hidden during it and restored; "In the groove!" low in the view (Replay button hidden meanwhile); notes in the
  floor colours, no rings. Camera pulls back to frame the floor. Reduce Motion: still, lit floor, no camera move,
  no notes, fades only. Course waits for the celebration before moving the view or showing the hole card. All
  colours, times and sizes in SaturdayFloor.swift. Phone measurement: Documents/live/celebrations.csv (render fps
  median and low over the celebration, memory, thermal, Reduce Motion). Simulator: live make (colours swap, ball
  over the cup, legend and grid hidden, flag back after), Reduce Motion run, course hole holed in 2 then the round
  card. The ring sweep fell between recorded Simulator frames (not seen). Phone build OK; GrooveCore 80/80.
  Not measured: any frame rate on the phone. The 2D green keeps its old celebration (with the new timing).
  Status: Implemented (Simulator).
- 2026-12-29: Course play (branch feature/course-play), Jonathan's report: the ball "keeps resetting to the start".
  Cause: the automatic replay re-rolled each putt from where it started. Course mode no longer auto-replays (Replay
  button still there), so the view stays behind the ball where it stopped. Turn rule changed (GrooveCore
  CourseRound.nextPlayer): everyone tees off in player order, then the player farthest from the cup putts next (a tie
  keeps player order); a player keeps putting while still farthest. Old rule (each player holes out before the next)
  replaced; CourseTests testTeeFirstThenFarthest, testFarthestTieKeepsOrder; save/resume test updated. Other players'
  balls show on the 3D green in their colours. Tee pad on the green at each hole's start (dark turf mat, 1.2 x 0.8 m,
  white edge, two amber tee markers, facing the cup); Next up card says "From the tee · X ft to the cup". Simulator:
  2-player practice hole (tee pad, pink ball, no resets, hand-offs, round card); Undulation outside courses still
  auto-replays, no tee pad. GrooveCore 81/81; phone build OK. Status: Implemented (Simulator); phone not run.
- 2026-12-30: iPhone app signing team changed to CG5PQ9NLKW; app ID io.inthegrooves.soundcheck is registered to the
  old team, so the app ID is now io.inthegrooves.grooves. The phone installs it as a new app: no clips, calibration or
  logs carried over (still in the old app until it is deleted).
- 2026-12-30: Saturday Floor restyle, stage 1 of 4 (branch feature/floor-glow; Jonathan's target picture: a big glowing
  floor in a dark burgundy room). Plan approved: square floor kept (the pasted record spec was not used). Stage 1:
  18 x 18 one-foot tiles draped on the green, the cup where four tiles meet (black hole, white rim); each tile a
  coloured border around a cream-tinted middle, black gaps; unlit and outside tone mapping (solid colours as chosen);
  opaque while held (opacity only in the fades). Dark room: ground cover draped on the green to 14 m and a dome
  (#2a0d18 top to #6b1c2c horizon, dark below) hide the green, trees and sky. Low camera set from where the horizon,
  far and near edges land; "In the groove!" in its own strip below the floor. Shadows off during the celebration
  (the mirror ball's shadow was the likely smudge right of the cup); aim line and other players' balls hidden; the
  small camera window hidden. Simulator (severe green, held and fade-out frames): no green or smudge seen, text
  clear of the tiles. GrooveCore 81/81; phone build OK. Not checked: phone frame rate, flat and medium greens.
  Status: In development.
- 2026-12-30: Saturday Floor restyle, stage 2 of 4 (motion). Rings light from the cup outward over 0.85 s (was 0.6),
  cream on the leading ring; every 0.6 s beat a 0.15 s pulse (each colour 30% toward cream), then each tile moves
  on one colour; scene darkens and flag fades over 0.35 s; crossfade back 4.1-5.0 s (unchanged). Materials still
  change only per group, at most a pulse and a settle per beat. Dark strip behind "In the groove!" (with Reduce
  Motion the camera stays put and the floor reached the text). Simulator: sweep seen outward over consecutive
  frames; brighter frames recur through the hold (the pulses; exact timing not measurable from the recording);
  Reduce Motion still and lit, colours steady, text on the strip. GrooveCore 81/81; phone build OK. Status: In
  development.
- 2026-12-30: Saturday Floor restyle, stage 3 of 4 (mirror ball, beams, text). Mirror ball 0.21 m (1.5x), hangs 0.78 m
  above the cup (high in the view, as in the picture), lowers from 2.0 m over 0.7 s on a string that runs up out of
  view. Facets glow (unlit): 30% in the tile colours and white, the rest three silvers; on each beat they move on one
  (twinkle in time). 12 soft cones of light (tile colours, 6% opacity) from the ball to the floor around the cup.
  "In the groove!" pops in at 0.15 s, 8.5% of the view's height, cream with a dark outline; no music notes. Simulator:
  ball, string, coloured facets, faint beams, text in its strip (first try at 12% beam opacity looked solid; 6%
  kept); Reduce Motion still (ball hung, no twinkle, beams still). GrooveCore 81/81; phone build OK. Status: In
  development.
- 2026-12-30: Saturday Floor restyle, stage 4 of 4 (screen, scorecard, flag, trees). During the celebration the side
  panel slides away (kept in the view tree, only moved, so nothing in it resets) and comes back; the info card,
  "Hide panel" and the small camera window step aside too. Tap the view to skip the live celebration (logged as
  live_skipped). Round complete card (already waited for the celebration) now sits on a dimmed scene, the slope
  legend and camera window hidden while it is open. Beat par: "Birdie!" / "Eagle!" / "Albatross!" / "Hole in one!"
  above the score on the hole card (with the player's name in multiplayer) and on the Round complete card for the
  last hole. Flag: the black-and-silver mirror-tile flag is back (replaces the 2026-12-29 plain yellow flag).
  Trees: 60-150 m away (was 38-110), crowns start on the trunk and overlap, haze toward the sky with distance.
  Simulator: practice hole holed in 2 (panel away, floor full width, panel back, "Birdie!" on the dimmed Round
  complete card, legend and camera window hidden); flag and trees on a medium green. Not seen: tap to skip (no taps
  in the Simulator recordings), the hole card's name line on a multi-hole round. GrooveCore 81/81; phone build OK.
  Status: Implemented (Simulator); phone not run.
- 2026-12-30: Course mode, Groove 9 (branch feature/groove9). Rules written into CourseTests.testGroove9IsAFullRound
  before the holes were designed: 9 par-3 holes (par 27), Stimp 11, 12-30 ft, longer on the whole toward the end, cup
  area <= 2 %, >= 2 holes with a tier and >= 3 with a ridge or hollow, >= 2 holes breaking each way, every hole
  holeable. Holes (Courses/groove9.json): Count-In 13 ft, Downbeat 16, Backbeat 19 (ridge), Syncopation 22 (ridge),
  Bridge 25 (tier up), The Drop 14 (downhill), Key Change 28 (hollow), Encore 20 (two ridges), Last Call 26 (tier
  down). Passed on the first design. Picker: Quick Set / Groove 9 choice (par line from the course); the small camera
  window steps aside while the picker is open (it covered Start). GrooveCore 82/82; phone build OK (groove9.json in
  the app; an incremental Simulator build had left it out). Simulator: Groove 9 from the picker, holes 1-4 played
  (made-up demo putts). Not seen: holes 5-9 in 3D (tiers), a full 9-hole round, the phone. Status: Implemented
  (Simulator).
- 2026-12-20: Swift steady frame times (GrooveCore FrameTiming.swift: steadyTimes, a port of frametiming.steady_times;
  SteadyClock for live use) + frametiming-check + lab/frametiming_parity.py, on all 39 clips with frame stamps.
  Rules set before: whole clip within 0.01 ms of Python; live (1 s of later frames, 20 s history) within 0.3 ms.
  Whole clip: PASS, worst 0.0001 ms (3 clips with a missed slot included).
  Live with 1 s look-ahead: FAIL, worst 0.390 ms; 6 of 39 clips over 0.3 ms (0.315-0.390).
  For information (after seeing that): 2 s look-ahead worst 0.198 ms, 3 s 0.199 ms. Design choice made after the
  result: the readout computes its times 2 s after the ball passes 6'. Size of the effect either way: 0.4 ms on a
  0.75-1.26 s 8'->6' time is <= 0.05%. The fresh-putt validation tests the whole chain.
- 2026-12-20: Jonathan accepted the Swift calibration chain despite rule (b) failing on 043201Z (1.19 mm vs 1 mm),
  given (a) is exact and the Swift chain is no worse against the painted foot lines. Swift calibration: Tested.
- 2026-12-20: Swift mat calibration (GrooveCore MatCalibration.swift: card stops, LM fit, camera over the mat; reads
  and writes Python's matcal.json keys) + matcal-swift (apps/GrooveLab) + lab/matcal_parity.py. Rules set before:
  (a) Python's stops into both fits: grid within 0.1 mm, camera height and below-camera point within 1 mm.
  (b) full Swift chain (Swift tags -> stops -> fit) vs Python's chain: grid within 1 mm.
  (a) PASS on 043201Z and 194923Z: grid 0.0000 mm, camera height 0.00 mm, below point 0.00 mm (same k1/k2/rms).
  (b) 194923Z PASS 0.951 mm; 043201Z FAIL 1.192 mm (0.77 / 0.71 mm with a common shift removed). The fit is exact
  (a), so the gap is the two tag detectors' corner refinement. Against the painted foot lines (not used by either
  fit) the Swift chain is no worse: span 1223.0 vs 1224.0 and 1221.4 vs 1222.4 (true 1219.2); worst gap 307.5 vs
  307.8. Rule not changed. Fit takes well under a second.
- 2026-12-20: Milestone 6 started (live putt readout; Jonathan chose to build the card reading in Swift first).
  AprilTag C library v3.4.5 (AprilRobotics/apriltag, BSD 2-Clause, University of Michigan) added to GrooveCore as
  the C module CAprilTag, approved by Jonathan after reading the license. Source: GitHub tag v3.4.5 tarball,
  sha256 3749f48220db78c29c375a373861f4e1f4138e5dbae3c298584e96cfcc556515; only the detector, tag36h11 and the
  common files they use; LICENSE.md kept beside the code. The iPhone app must show the notice in its credits.
  GrooveCore TagDetector.swift + tag-check (apps/GrooveLab). Corner order converted to OpenCV aruco's (AprilTag
  corners [1, 0, 3, 2]) and pixel origin shifted by -0.5 px, both read off 3 real card frames (12 tags: order the
  same every time, mean offset ~-0.5 px, corners otherwise differ up to ~1 px between the two libraries' refinements).
  Mat calibration fitted from Swift corners vs Python corners (lab/cal_parity.py, same Python fit):
    043201Z: corner rms 0.449 vs 0.476 mm; foot gaps 307.5/304.4/307.2/303.9 vs 307.8/304.7/307.4/304.2; span
    1223.0 vs 1224.0 (1219.2); same pixels on the mat within 0.64 mm.
    194923Z (M3 validation): rms 0.482 vs 0.506; gaps 307.4/304.8/305.5/303.6 vs 307.7/305.0/305.7/304.0; span
    1221.4 vs 1222.4; within 0.55 mm. No rule was set before this comparison; reported as measured.
  Speed: 23-31 ms per 1080p frame (full resolution, 4 threads).
- 2026-12-20: Milestone 6 (live putt readout) design check, lab/iphone_check/rough_vs_fit.py: 8'->6' times from the
  rough ball-finder centre (height-corrected, no outline fit) vs iPhone on the 7 validated putts: +0.20 / +0.78 /
  +0.11 / +0.31 / -0.36 / +0.03 / -0.62% (outline fit: within 0.46%). Decision: the first Swift version uses the rough
  centre for timing. These 7 putts are now used for a design choice, so the live version needs fresh putts.
- 2026-12-20: Milestone 5 closed with measured limits (Jonathan). Tag v0.8-speed. Open items carried forward: outline
  fit needs WARM_EDGE 70 in evening light (default 40); launch speed off the putter not validated; ramp's lowest mark
  13% over the rolling limit (unexplained); balltrack.moving_runs splits runs at single-frame dropouts.
- 2026-12-20: Jonathan accepted 7 scoreable putts instead of the 8 the rule asked for (his decision, after seeing the
  results). Overhead foot-to-foot timing: Validated, narrowly: 7 putts within 0.46% of the iPhone (rule 2%). Limits:
  one mount, dark evening room with WARM_EDGE 70, firm putts only (8'->6' in 0.75-1.26 s), the 8'-6' stretch.
  Launch speed (balltrack.py) and speeds outside 8'-6' are not covered.
- 2026-12-20: Putt validation, part 2 (overhead 050035Z + putts_iphone2.mov; same rule and method; overhead camera
  unmoved vs card 043201Z (~1 px); iPhone moved ~76 px, ticks refitted with the boxes shifted, all six on the crosses).
  3 firm putts, all past 6': 8'->6' +0.01 / +0.30 / -0.01% (focal 1460; within 0.32% for 1400-1550).
  Both parts together: 7 scoreable putts, all within 0.46% (rule 2%), times 0.75-1.26 s. The rule asks for at least 8:
  still INCOMPLETE by one putt. One putt splits oddly at 7' (8'->7' -2.05%, 7'->6' +1.95%, cancelling over 8'->6');
  the tripod leg next to 7' in the iPhone view may hide the ball there (not confirmed). Clocks: slope 1.00003 over
  24 s, 7' residuals within 5.2 ms.
- 2026-12-20: Putt validation (overhead 043522Z + putts_iphone.mov, 240 fps, phone on the carpet side; new card clip
  043201Z because the camera moved: camera 1133 mm up, nadir (920, 845); its matcal_check is INCOMPLETE (5' line at
  the picture's edge beyond the card's reach; gaps 307.8/304.7/307.4/304.2 mm, for information).
  Rule set before recording: every putt crossing 8' and 6', 8'->6' time overhead vs iPhone within 2%, at least 8
  scoreable; method fixed as in iphone_check2 (only the mirror for the phone's side was set before looking).
  Result: INCOMPLETE (4 scoreable, 8 needed). Only the 4 firm putts passed 6'; soft and medium stopped before 7'
  (one barely past 8'). The 4: 8'->6' +0.15 / +0.46 / +0.31 / +0.05% (focal 1460; all within 0.50% for 1400-1550),
  times 0.75-1.26 s. All 13 foot-to-foot intervals within 0.75%. Clocks: 7' crossings over 68.6 s slope 1.00001,
  residuals within 1.1 ms.
  Method notes (made before comparing times): iPhone ball blobs limited to round blobs centred on the mat strip
  (y 690-800) after the first run tracked Jonathan's socks in the background; iPhone clock offset 13.3 s from the
  putt starts. Overhead outline fit needed WARM_EDGE 70 again (11/101 sampled frames at 40, 73/101 at 70).
- 2026-12-20: CORRECTION to every ramp entry: the marks called 1 / 2.5 / 4 in are 1.75 / 3.0 / 4.0 in above the wood
  floor; the mat surface is ~0.63 in above the wood (Jonathan). Drops onto the mat: 28.4 / 60.2 / 85.6 mm.
  Rolling-energy limit sqrt(10/7 g h): 0.631 / 0.918 / 1.095 m/s (sliding limit sqrt(2 g h): 0.747 / 1.087 / 1.296).
  Speed back at the ramp end, from the overhead speed at 8' over all four sessions (v0^2 = v8^2 - 2 a d, d = 304.8 mm,
  a = each group's median slowdown -0.39 / -0.41 / -0.44 m/s^2): 0.714 / 0.866 / 1.038 m/s (8 / 10 / 7 rolls).
  vs the rolling limit: +13% / -6% / -5%. The two higher marks are just below the limit (normal losses, hop off the
  board end). The low mark is still above what a ball rolling from rest can reach, between the rolling and sliding
  limits; an extra ~8 mm of effective drop, or a small push at release, would explain it. Unexplained.
  sqrt(drop) ratios 1.46 / 1.74 vs measured 1.21 / 1.45. Ramp: fine for repeat tests, not a reference for exact speed.
- 2026-12-20: Ramp-foot session (overhead 014813Z + ramp_foot_iphone.mov, 240 fps side view at the ramp's end; tape
  marks and ruler release). 7 rolls seen (3 x 1 in, 3 x 2.5 in, 1 x 4 in); iPhone recording ends after the 4 in roll.
  Rules set before: (1) slide: spin x radius vs speed within 5%; (2) launch speed vs the rolling-energy limit; (3) same-
  height rolls within 3% at 8' (overhead).
  (1) NOT SCOREABLE: no alignment line visible on the ball in the iPhone view.
  (2) NOT SCOREABLE yet: release heights above the mat, ramp length and mat thickness not supplied.
  (3) Overhead picture very dark (median V 19; outline fit 6/40 frames at WARM_EDGE 40, 31/40 at 70): 2.5 in
  0.723 / 0.706 m/s (2.4%, PASS, 2 rolls); 1 in rolls all skipped (dropouts at 8'); 4 in one roll 0.917.
  Seen in the iPhone (lab/ramp_foot/: bluish-only ball mask, outline circle per frame, ball diameter as the ruler):
  the ramp is a board whose lower end sits above the mat; the ball drops off its edge and hops ~6-8 px (~4-5 mm) on
  6 of 7 rolls. Speed in the first 0.06-0.16 s after landing: 1 in 0.695 / 0.698 / 0.627, 2.5 in 0.812 / 0.843 /
  0.869, 4 in 1.325 m/s. Slow-down in that window -0.6 to +0.5 m/s^2: no sign of a long skid (a sliding ball would
  lose ~2-4 m/s^2), but the measurement is noisy (ruler from the ball's size varies ~15% between rolls; framing drifts;
  ball blurred). Ratios 2.5/1 in 1.22, 4/1 in 1.91 (sqrt: 1.58, 2.00): the 2.5 in group is low here too, as in every
  session; points to the marked heights, not the camera. Not proven.
- 2026-12-20: lab/speed_at_line.py: each roll's speed as it crosses one foot line (quadratic over +/-0.15 s; joins
  outline dropouts of up to 3 frames; --warm sets ballrefine's warm edge, track cached per value). Used on the three
  ramp sessions 000904Z, 002414Z, 012216Z (heights 1 / 2.5 / 4 in, three releases each, in that order: Jonathan).
  Rules set before running: same-height rolls within 3% in each session; each height's mean within 3% across sessions.
  Speed at 8' (m/s):        1 in                 2.5 in              4 in
    000904Z            .520 .508 .511 (2.4%)  .694 .704 .698 (1.4%)  .905 .890 .877 (3.2% FAIL)
    002414Z            .534 .539 .545 (2.0%)  .728 .723 .717 (1.5%)  .909 .920 (1.2%; 1 roll skipped)
    012216Z (warm 70)  .505 .526 (4.1% FAIL)  .686 .696 (1.5%)       .890 (alone)
  Within-session: 6 PASS, 2 FAIL, 1 not scoreable. The .505 roll has a poor fit (rms 1.87 mm; others 0.1-0.7 mm).
  Across sessions: 1 in 5.1% FAIL, 2.5 in 4.5% FAIL, 4 in 2.7% PASS; 002414Z is 3-5% faster at 1 and 2.5 in.
  Overhead timing matched the iPhone in 012216Z (and in 002414Z where the ticks were readable), so the session
  difference is most likely the ramp setup or release, not the camera; not proven.
  Same clip 000904Z, launch fit vs fixed line: repeat spreads 2.1/3.0/5.9% -> 2.4/1.4/3.2%.
  Reported only: v^2 at 8' (means) 0.273 / 0.496 / 0.807 for 1 / 2.5 / 4 in: steps of 0.223 and 0.311 per 1.5 in,
  not linear in height as a constant slowing-down would give; unexplained (skid after the ramp is one candidate).
  Speed at 8' is not launch speed, so the energy-limit question for the 1 in rolls stays open.
- 2026-12-20: iPhone speed check, second try (overhead 012216Z + iphone_check2.mov, 240 fps; phone raised so the
  ticks show as clear crosses). Same rule, set before the first try: each roll's 8'->6' time, overhead vs iPhone,
  within 2%. Result: PASS on the 2 rolls that could be scored: +0.44% and +0.57% (focal 1460 px; 0.01-0.87% for
  focal 1400-1550). Only the 3 long rolls reach 6'; roll 7's overhead 8' crossing falls in a 5-frame outline dropout
  (the check bridges at most 3 frames, a rule set before seeing results), so it is not scored.
  All 11 foot-to-foot intervals (8'->7' on 6 rolls, 7'->6' on 3, 8'->6' on 2) agree within 1.54% at any focal tried;
  8'->7' within 0.51%. Clocks: the ball's 7' crossings over 44.5 s give slope 1.00011, scatter within +/-4.4 ms.
  How: tick/line crossings fitted in the iPhone picture (lab/iphone_check/ticks2.py); the phone's pose solved from the
  6 crossings (mapped to mat mm by the overhead calibration) with an assumed focal and centre; the ball's centre
  (21.3 mm up) projected at each overhead foot-line crossing point; iPhone time when the ball's image centre passes it.
  Solved phone position 832 mm from the near line (tape ~813) and 165 mm up. Resting balls within the tick range
  fit to 0.3-5 px; rests beyond 6' near the picture's edge miss by 10-24 px (lens bending, not modelled).
  Conditions: room darker and warmer (median V 19-34); the ball's R-B rose to ~40-46, at ballrefine's WARM_EDGE 40, so
  this check uses 70 (ballrefine.py unchanged; outline fit worked on only 248 frames at 40). Overhead camera ~11 px
  off since card clip 233040Z (foot lines found in the clip itself; timing barely affected; recalibrate before
  position work). Narrow: 2 rolls, one session, ~0.33-0.8 m/s.
  Meaning for the ramp result (000904Z): overhead travel times agree with the iPhone, so the failed sqrt(height)
  ratios most likely come from the ramp (sliding, geometry), not the speed measurement. The slow 1 in rolls were
  not covered by this check.
- 2026-12-20: iPhone slow-motion speed check (overhead 002414Z + Iphone_check.mov, 240 fps, phone on the floor
  ~813 mm from the near long line). Rule set before recording: each roll's 8'->6' time, overhead vs iPhone, within 2%.
  Scripts: lab/iphone_check/ (iph_track.py, ov_cross.py, iph_cmp.py; tick columns read by eye).
  Result: INCONCLUSIVE. Only the 3 long rolls reach 6' (3 short, 3 medium stop before it). The 8' tick is too blurred in
  the edge-on iPhone view to place better than ~25 px (~13 mm), and the verdict hangs on it:
  fit A (7'/6' ticks + 6 resting balls, overhead positions): 8'->6' +0.04 / -0.40 / -0.69% (PASS 3/3);
  fit B (3 ticks read by eye): -1.83 / -2.57 / -2.73% (FAIL 2/3).
  Independent of the 8' tick: 7'->6' within 2% in both fits (A +1.86/+0.15/-0.05%, B +1.00/-0.64/-0.90%).
  8'->7' (all 9 rolls) is overhead-shorter by 0.5-2.9% (A) or 1.6-5.3% (B): consistent with the 8' column being off,
  not proven. Clock rate: the ball's 7' crossings over 57 s give iPhone/overhead slope 1.00016, scatter within
  +/-5 ms except one 10.7 ms: overhead steady_times keeps time.
  Overhead camera moved ~1.3 px since card clip 233040Z (fine for timing). Overhead tracking: single-frame outline
  dropouts split moving runs; this check bridges gaps up to 3 frames (balltrack.moving_runs does not).
  Next: re-record with the phone raised so the ticks show, or with upright markers at the foot lines, and releases
  that all reach 6'.
- 2026-12-20: Ramp heights were measured from the floor; the ball rolls smoothly onto the mat (Jonathan). So the
  "1.4 in taller drop" explanation is out. Energy limit for a ball rolling (not sliding) down a slope, no losses:
  v = sqrt(10/7 g h): 0.60 / 0.95 / 1.20 m/s for 1 / 2.5 / 4 in (less, since the ramp's foot is on the mat). Measured
  0.66 / 0.82 / 0.98: the 1 in rolls are ~10% ABOVE the limit, which a rolling ball can't do. Either the speeds are
  wrong, or the ball partly slides on the ramp (a sliding ball can reach sqrt(2 g h) = 0.71 m/s at 1 in), or the
  heights differ from what was marked. The ramp can't settle it; next: an independent speed from iPhone slow motion.
- 2026-12-19/20: Ramp clip 000904Z (shutter 1/500 s, ISO 6400; 0 missed frames; median brightness 43 vs 111 before,
  grainy but the outline fit works: resting ball 59 px). Calibration 233040Z (camera unmoved). The ball is sharp.
  The ramp is a thick board whose end sits on the mat at the 9' line (launch in view).
  - 11 rolls found: 9 along the mat plus 2 short fast ones the other way (the ball sent back), left out by direction.
    In time order: 1 in 0.667/0.660/0.653, 2.5 in 0.823/0.806/0.831, 4 in 1.016/0.978/0.958 m/s. Fit scatter 0.3-1.6 mm.
  - Rules (set before the clip): repeats within 3%: 2.1% PASS, 3.05% FAIL, 5.9% FAIL. Speed ratios 1.58 / 2.00 within
    5%: 1.24 / 1.49, FAIL.
  - After the fact, for information: v^2 is linear in the marked height within 3% per height (v^2 = 0.178 h + 0.248,
    h in inches), i.e. as if every drop were ~1.4 in taller than marked (a step off the board's thick end, or heights
    measured from the board's top?). To ask how the heights were measured.
- 2026-12-19: Ramp clip 235505Z, first at shutter 1/500 s (0 missed frames; camera unmoved vs 233040Z within ~1 px):
  far too dark. Median picture brightness 10 (card clip: 111); the mat reads 0 (crushed black), the ramp can't be
  seen, the ball reads V ~130-150. The finder found the ball in 2204 of 3953 frames, but the outline fit failed in
  most moving frames: rolls came out as 6-10 frame pieces. Not scoreable (rules need 3 clean rolls per height).
  Fix: raise the camera's gain (or add light) so the picture is about as bright as before at 1/500 s.
- 2026-12-19: Camera: exposure set to manual, shutter 1/500 s (Jonathan, OBSBOT Center). Ramp release heights of
  234325Z: 1, 2.5 and 4 in. For the next ramp clip the ramp's foot goes on the mat inside the picture, so the launch
  is seen. Rules set before that recording: 3 releases per height within 3% of each other (max-min over mean);
  launch speed ratios v(2.5 in)/v(1 in) = 1.58 and v(4 in)/v(1 in) = 2.00, each within 5% (v^2 grows with height on a
  fixed ramp, losses included, if released from points along the same ramp).
- 2026-12-19: First real rolls, ramp clip 234325Z with calibration 233040Z (0 missed frames; camera and mat unmoved
  between them, floor and mat within 1 px; card check as before: 9'-8' 308.2, others within 0.4 mm). Rules set
  before running: 3 rolls per height within 3% of each other; speed ratios within 5% of sqrt(height ratios).
  - Not scoreable: the 9 rolls came out as 19 pieces with 2.5-4 mm fit scatter. Cause: with the current camera
    settings the rolling ball is smeared about as far as it moves in one frame (~80 x 62 px at ~18 px/frame), so
    the exposure is ~1/60 s, not the ~3 ms estimated from the old clip (automatic settings then). The outline
    fit, built for a round ball, locks onto one end of the smear or the other: +/- 3-4 mm per frame, and some
    frames fail, splitting rolls. The ball finder itself found the ball in every frame.
  - Also: the ramp sits beyond the picture's left edge, so "launch" is the speed on entering the picture.
- 2026-12-19: Milestone 5 (rolling ball speed) started.
  - Exposure, measured roughly on the old putt clip 072245Z (automatic camera settings then): at 14-22 px per
    frame the ball is only 1-4 px longer along its path than across it, so the shutter is open ~3 ms (~1/300-1/400
    s), not most of the frame. Profiles crossing painted lines or the putter were unusable. To redo with the
    current settings.
  - lab/balltrack.py: per frame outline fit (ballrefine) -> contact point (ballmm) -> steady frame times
    (frametiming) -> launch speed and direction from a steady-slowing fit over the first 0.25 s of a roll.
  - lab/test_balltrack.py (synthetic, rendered rolling ball with 3 ms blur, measured stamp wobble), rules set
    before running: speed within 1%, direction within 0.5 deg at 1/2/3 m/s. Result 0.02-0.06%, <= 0.013 deg: PASS.
    Raw stamps instead of steady times: up to 3.6%. Caveat: the synthetic ball slows exactly as the model assumes
    (no skid phase), so this checks the code, not the model.
  - test_ballrefine.render can now draw motion blur (blur_path); its own test unchanged (0.16 mm).
- 2026-12-19: CORRECTION to the 204358Z entry below: the 9' failures were NOT caused by the box hiding the ball.
  Drawn on the picture, the outline fit follows the visible ~2/3 of the ball and continues correctly behind the box,
  and its size matches the size expected from the calibration (0.99 and 1.01). The 9' misses (4.4, 9.1 vs 17.8 mm)
  are unexplained; there the ball sat between the 9' line and the mat's down-curled end, partly over the mat's
  border. Together with the calibration's long 9'-8' gap, the 9' end stays unconfirmed.
  Milestone 5 step 1 (reject partly hidden balls), measured on rests from 5 clips (204358Z now dev): per-slice
  visibility can't tell a covered slice from a ball in a dark box's shadow (both dark and colourless: 0.25-0.35 for
  shaded balls that measured fine), and size doesn't flag the partly hidden balls (fit right). No change made: the
  existing rule (outline inliers must cover >= 180 deg) is the guard. To recheck with a putter.
  Also measured: fitted size / expected size grows across the frame, 1.00 at the left to ~1.08 at the right edge
  (all clips) - unexplained, possibly the lens model at the right edge or the outline colour edge; noted only.
- 2026-12-19: Milestone 4 closed at Tested with measured limits (Jonathan's choice, over fixing the hidden-ball
  check and recording another box clip). Limits: 8'-5' within 2.5 mm; 9' end unconfirmed; partly hidden balls not
  rejected; ball held in a hand counts as a rest; finder can lock onto printed objects. Hidden-ball rejection is the
  first task of the next milestone (a putter will hide part of the ball).
- 2026-12-19: Milestone 4 validation, box clip 204358Z (0 missed frames; camera unmoved within 2 px; camstable FAIL,
  71 samples, person in view). Fixed before scoring: expectation 17.8 +/- 4 mm (box on the paint's edge), and which
  rests count, picked from the pictures (box beside the ball, no hand): 17 of 31; excluded: 8 hand/arm, 1 no box,
  5 where the finder locked onto the box instead of the ball.
  - 14 of 17 within the rule: FAIL. 8': 19.2, 19.0, 18.7. 7': 19.6, 17.2, 16.1, 16.1. 6': 17.3, 17.5, 16.0, 17.2.
    5': 17.0, 16.7, 15.3, and 42.3 (FAIL). 9': 4.4, 9.1 (FAIL). Mean of the 14 passing rests 17.4 mm.
  - Seen in the pictures afterwards: the 42.3 rest has the box past the line (the tick shows fully beside it). At 9'
    the tall box, seen steeply at the frame's end, hides part of the ball in the picture, and the outline fit
    accepted the partial ball (a method weakness: partly hidden balls must be rejected; relevant for a putter
    later). [Corrected above: the fit was right; cause unknown.] In 203102Z, ball on the other side of the box at 9': 22.4 vs 21.3 expected.
  - Five finder detections locked onto the box's printed panel (Milestone 2 finder); the outline fit rejected none
    of them in this clip's check because they weren't counted.
- 2026-12-19: The ~3 mm in the box test explained. Jonathan set the box on the line's edge (not its middle), no lid
  or rim. The painted foot ticks are 7.0 mm wide (6.5-7.5 per line; half-max width across each tick away from where
  it crosses the long line, 16 cuts per line, clean mat of 201853Z), so with the paint between box and ball the
  contact point is 21.3 - 3.5 = 17.8 mm from the line's middle. Against 17.8: 8' -1.0, 7' +1.1, 6' +0.3, 5' +0.3 mm.
  The rule as set (21.3 +/- 4) still FAILED at 8'; the corrected expectation was found after seeing the data, so
  this is Tested, not Validated. Still untested with a box: the 9' end.
- 2026-12-19: Milestone 4 box validation, clip 203439Z (0 missed frames; camera unmoved vs 195621Z within 2 px;
  camstable FAIL, 8 samples over 0.05% with a person in view). Rule set before running: 21.3 +/- 4 mm from the line.
  - Read from the clip's pictures: box placements at 8', 7', 6', 5', once each (asked: all five lines, twice). The
    9' rest is the ball alone at the mat's end (no box): excluded, not a test. One false rest: the ball held still
    in a hand (the outline fit accepted it; a finder limit to fix later).
  - 8' 16.8 (FAIL by 0.5 mm), 7' 18.9, 6' 18.1, 5' 18.1 mm (PASS). Rule result: FAIL (and no 9' test).
  - The four agree within 2.1 mm across the mat but sit ~3 mm short of 21.3 (mean 18.0). A constant offset like
    this fits the reference (box edge set on the paint's edge rather than its middle, or a box face/lid that
    isn't flush with its bottom edge) better than the method, which differs by end; unconfirmed.
- 2026-12-19: Box test of the ball-height correction, clip 203102Z (Jonathan set a box's bottom edge on a foot line
  and pushed the ball against it, so the contact point is one radius, 21.3 mm, from the line whatever the view).
  Rule set before running: 21.3 +/- 4 mm. 0 missed frames; camstable FAIL (9 samples over 0.05%, person in view).
  - 9': 22.4 mm (PASS). 5': 18.5, 18.7 mm (PASS). 7': 14.5, 14.6 mm (FAIL).
  - At 7' the box didn't sit on the line: read by eye from the picture (camera nearly straight above there), its
    edge is ~12 px (~8 mm) past the line, which predicts ~13 mm; consistent with 14.5, but read after the result.
  - Conclusion: at both ends, where the eye-placed balls of 201853Z missed by 8-12 mm, the box-placed balls land
    within 1.1-2.8 mm. The correction holds on real footage; the earlier misses were most likely placement by eye
    (lining up the ball's middle, not its contact point). Hand-by-eye placements can't serve as truth at the ends.
- 2026-12-19: Milestone 4 validation, ball clip 201853Z (validation; 0 missed frames; camstable PASS 0.000%), with
  calibration 195621Z. No new card clip: the mat slid ~19 px but the camera didn't (floor/rug within 1-2 px), so
  the calibration applies. Method frozen before the run (lab/ballmm_check.py reproduces the dev numbers exactly).
  - Synthetic test of the outline fit first (lab/test_ballrefine.py), rules set before running: centres 0.03-0.24
    px (rules 0.5 lone / 1.0 by a line), contact points 0.16 mm (rule 1.0): PASS. Plain circle fit: up to 5.4 px.
    The first run's renders were wrong (grey ball; line not touching at the frame's ends), fixed, rules unchanged.
  - Offsets from the foot line (rule 4 mm): 14 of 20, FAIL. 8'/7'/6': 12 of 12 within 1.7 mm. 9': +8.5, +11.6,
    +11.1, +10.3. 5': -1.6, -3.5, -4.3, -6.1. Spacing (rule 304.8 +/- 5): 3 of 8 FAIL (9'-8' 298.5 / 297.9,
    6'-5' B 299.3). Repeat placements agree within 0.1-3.1 mm.
  - At both ends the error points toward the picture's centre, with the size of the ball-height correction
    (~12 mm there): without it, the 9' balls would sit ~on the line as the camera sees them. Either the correction
    is wrong on real footage (synthetic says 0.16 mm), or the balls were lined up by eye from about the camera's
    viewpoint (aiming the ball's middle, not its contact point, at the line). This clip can't separate the two.
- 2026-12-19: Ball centre from its outline (lab/ballrefine.py; ballfinder.py untouched, so Milestone 2 and the
  Swift port are unchanged). Built and tuned on dev clip 195847Z only.
  - Rays from the finder's centre stop where the colour stops being ball-like; RANSAC fit. A plain circle failed
    at the frame's ends (a ball 29 deg off-axis images ~14% longer toward the edge), so the fit is a cone of
    viewing directions (needs the mat calibration's lens); its axis is the ball's middle.
  - Colour: saturation failed on a bluish ball rim (S ~55 vs dark mat S ~64); "green" (G - max(R, B)), "warm"
    (R - B) and brightness, each edge halfway between ball and surroundings measured on 11 well-fitted rests.
  - Balls cut by the picture's border are rejected. Result: the false rest (4) and the cut-off rest (15) are
    rejected; the rest hold steady to <= 0.9 px between frames; sizes match the geometry (~61 px mid-frame, 54-56
    at the 9' end).
  - Rules (dev clip, same as the baseline): along-mat offset from the foot line within 4 mm: 13 of 15 (was 9 of
    14): 9' +9.7, +6.0, +3.1; 8' -3.7, -1.8, +1.8; 7' +0.3, -0.2, +0.4, -0.1; 6' -2.2, +1.3, +1.1, +1.6; 5' -1.9.
    Centre rests 9'-8'-7'-6' spacing within 304.8 +/- 5: 294.8 (FAIL), 309.0, 303.2. FAIL, all misses at the 9' end,
    mostly the 9' centre ball. Unknown how much is hand placement. The 5' centre rest is still not found by the
    finder (Milestone 2 code). No synthetic test of the cone fit yet.
- 2026-12-19: Milestone 4 (ball positions in mm) started. lab/ballmm.py corrects for the ball's middle being 21 mm
  above the mat, using the camera's height and the point below it (matcal.camera_over_mat, saved in matcal.json).
  matcal.fit takes the focal length as an input (f_px, default 1640).
  - Synthetic (lab/test_ballmm.py), rule set before running: every ball within 1 mm. First run FAIL, 3.10 mm: the
    fixed 1640 px focal was 24% off the made-up camera. With a focal 5% off (the real camera's known spread):
    1.11 mm, still FAIL (kept as expected failure). Sweep: -5% 0.55, true 0.45, +2% 0.72, +5% 1.11 mm. Without the
    height correction: 15.2 mm.
  - Bug found and fixed on 195621Z: the mat plane was fitted through card centres that lie nearly on a line, so it
    could tip about the mat's axis (gave 861 mm, below-camera point off the picture). Now the tilt comes from the
    cards' own orientation: 1128 / 1129 mm on 194923Z / 195621Z, below-camera pixel ~(927, 806).
  - Real baseline, ball clip 195847Z (dev) with calibration 195621Z: rule (each ball within 4 mm of its foot line;
    the mat has no centre line, so only the along-mat distance has a painted reference): FAIL. Along-mat offsets
    -2.1..+8.5 mm; 9 of 14 real rests within 4 mm. Found: the finder's centre is biased up to ~10 px where the ball
    touches a white line or has a shaded underside (its circle shrinks to ~44 px instead of ~60); 1 false rest at
    the frame edge; the 5' centre rest not found. Hand placement accuracy unknown.
- 2026-12-19: Milestone 3 closed at Tested with measured limits (Jonathan's choice, over modelling the mat's height
  or digging into the 9' end first). Limits: middle feet within 1.0 mm; 9'-8' ~3 mm long (~1%); validation span
  rule failed by 0.2 mm; across-mat scale not independently checked; one mount, room light. Revisit if ball-speed
  checks show the 9' end matters.
- 2026-12-19: Mat calibration validation, clip 194923Z (card_val; 0 missed frames). Method and rules unchanged.
  11 still card stops (fewer than asked: the card moved ~150 px between spots), reaching x 72-1882 px: all 5 foot
  lines covered. k1 +0.081, k2 -0.096, corners rms 0.51 mm.
  - Gaps 307.7, 305.0, 305.7, 304.0 mm (rule 304.8 +/- 3): PASS (first gap by 0.1 mm).
  - Span 1222.4 vs 1219.2 mm (rule +/- 3): FAIL (+3.2 mm). Validation FAILED, narrowly.
  - camstable FAIL: picture ~0.06% larger for most of the clip (max 0.092%; the known person-in-view effect).
    Worth ~0.3 mm at the mat's ends; doesn't explain the result.
  - Card height per stop: within +/- 1.7 mm, no lift at the 9' end.
  - The 9'-8' gap reads long in every fit, covered or not: 308.7 (184003Z fit), 308.4 (193350Z), 307.7
    (194923Z); tape 305. The other gaps are within 1.0 mm of 304.8. Cause still unknown.
- 2026-12-19: Jonathan: the mat's 9' end curls DOWN slightly. From the 193350Z card poses, the point straight below
  the camera is at pixel (938, 592), 1149 mm up. A 9' line 3 / 6 mm below the stops' plane would read the 9'-8'
  gap 1.5 / 3.0 mm SHORT, but it read 3.4 mm long. So the curl doesn't explain the failure (it would partly hide it).
  Left: the lens bending beyond the card's reach (x < 124 px), where no fit has data. The coverage rule and a
  card stop at the very end test this directly.
- 2026-12-19: Why 193350Z failed. Jonathan tape-measured the mat's 9'-8' gap: 305 mm (printing fine; fit said 308.4).
  - Not the lens model: freeing k3, the lens centre and/or focal length leaves that gap at 307.7-308.6 mm on 193350Z
    (and doesn't change 184003Z's gaps beyond 0.5 mm).
  - Not the line finder: the found 9' line runs through its ticks' middle (checked by eye on a close-up).
  - Card height per stop (pose from each stop, 2 clips): the mat varies about +/- 3 mm; no lift at the leftmost stop
    (x 312). The 9' line (x 102) sits beyond every card corner (reach from x 124), right by the mat's end, where the
    surface was never measured. Most likely cause: the mat's end is not in the stops' plane (unconfirmed).
  - Change (after seeing data, stricter): matcal_check marks a clip INCOMPLETE if any foot line lies outside the
    card stops' reach. Recording: first and last card stops must cover the mat's ends. 193350Z moved to dev.
- 2026-12-19: Mat calibration validation, clip 193350Z (card_val, validation set; 0 missed frames; camstable PASS,
  max 0.038%). Method and rules unchanged from the dev run. 23 card stops, k1 +0.076, k2 -0.077, corners rms
  0.49 mm. The mat sat ~85 px further left than in 184003Z, so 5 foot lines show (x 102-1871 px).
  - Fresh fit on this clip: gaps 308.4, 305.1, 305.9, 303.9 mm (rule 304.8 +/- 3): FAIL on the first gap (+3.6 mm);
    span 1223.2 vs 1219.2 mm (rule +/- 3): FAIL (+4.0 mm). The first gap's left line (x 102) lies just outside the
    card stops' reach (x 124-1876).
  - Info only: the dev calibration (184003Z, whose stops reached x 30) gives nearly the same: 308.7, 305.1,
    305.7, 302.9 mm. So the long first gap is not just this fit's extrapolation: either the mat's 9'-8' gap is
    printed long, or the lens model is off near the picture's left edge. Earlier (063722Z, other mount) the
    leftmost gap also read long in pixels (457.8 vs ~438 px). A tape reading of that gap separates the two.
  Status: mat calibration stays Tested; validation FAILED by 0.6 mm (gap) and 1 mm (span) over the rules.
- 2026-12-19: Two new clips (0 missed frames, 60.08-60.09 fps), neither usable for its plan. 192309Z (card_val)
  shows the lens board, not the 4-tag card, so matcal finds no card stops; mat calibration still Tested, not
  Validated. 192645Z (string) has no string: board flat on floor, rug and a dark mat (green mat removed).
- 2026-12-19: Mat-wide calibration (lab/matcal.py, lab/matcal_check.py, lab/test_matcal.py). All card stops are
  fitted together: lens bending (k1, k2; centre at the picture's middle, focal fixed at 1640 px) + one homography
  onto the mat + each stop's position and turn (unknown, solved). No lens profile needed.
  - Synthetic (made-up lens, mat waves tilting up to 2.5 deg, 14 stops), rules set before running: flat mat
    0.36 mm worst (rule 1 mm, pass); wavy mat 2.82 mm worst (rule 3 mm, pass); foot gaps 303.1-306.6 mm, FAIL of
    the +/- 1.5 mm rule (worst 1.8 mm off; the waves' height isn't modelled). Kept as an expected failure, not
    loosened. Without lens bending: 9-13 mm worst.
  - Real, card clip 184003Z (18 stops, dev set) + foot lines from 183627Z: k1 +0.059, k2 -0.021, card corners
    rms 0.43 mm. Validation on the foot lines (never used by the fit), rules set before running: gaps 303.9,
    306.2, 303.5 mm (rule 304.8 +/- 3, PASS); span 913.6 vs 914.4 mm (rule +/- 3, PASS). Single-card baseline
    for comparison: gaps swung 25 mm between stops.
  - Not used for the verdict: fits on even / odd stops alone also pass (gaps within 303.1-306.1 mm); the
    same fit without bending FAILS (307.3 mm gap).
  - Limits: one card clip, in the dev set (a fresh validation card clip is still needed); foot lines check only
    the along-mat direction, near the centre line; the k1 found may hold mat shape as well as lens, so it is not
    a lens profile and doesn't settle the board-vs-seams disagreement.
- 2026-12-19: Lens bending still undetermined; the references disagree, and the mat-based checks are confounded.
  - Clip 185848Z (scene "string"; no string in it: mat removed, board flat on the wood floor). Its floor plank
    seams, traced across the picture, bow +8.8 px (top, y 118), +3.4 (y 278), +3.0 (y 608): mild barrel. A plumb-
    line fit (centre fixed, f 1640) gives k1 -0.06 (seam rms 2.16 -> 1.49 px). The board profiles bend the other
    way and double the top seam's bow.
  - The seam profile, scored with the same pre-set rules, FAILS too and worse: card-stop swing 25.3 -> 49.9 mm,
    mat-line bow difference -2.53 -> -6.53 px.
  - Why the mat checks can't judge the lens: the card's tilt changes along the mat by up to 2.5 deg (sd 0.8 deg)
    across the 18 stops of 184003Z (no lens profile). The mat has waves; a 1-2 deg local tilt stretched across a
    metre gives 2-4% (25-50 mm) errors whatever the lens. Mat lines and plank seams also bow in opposite
    directions, so both mostly show their own shape.
  - Also measured: camera ~1.11-1.14 m above the card, looking ~10 deg off straight down.
  Consequence for the design: one small card on a wavy mat is not a good enough reference for the whole mat.
- 2026-12-19: Jonathan measured the board's height and width and the mat's 9' to 5' distance: all as expected
  (ruler/tape, ~0.5 mm; exact readings not recorded). Synthetic check: a board printed 0.1-0.4% taller than designed
  leaves k1/k2 unchanged (-0.120/+0.080 true) and adds 0.5-2 px of leftover bending at most, so print stretch does
  not explain the board-vs-mat disagreement (board k1 ~+0.2, k2 ~-0.2). Next arbiter: a taut string across the
  picture (straight in space, so straight in a correct picture; it does not depend on the mat or the board).
- 2026-12-19: Third lens attempt, camera settings fixed (183225Z dev, 183627Z validation, 184003Z card; all 0
  missed frames; camstable on the board clip: max 0.073%). 60 views per fit was too few: synthetic full coverage
  at the real 0.5 px corner noise moves focal length 1.1% with 60 views. lenscal default raised to 300 views.
  With 300: square-pixel model steady (focal 0.7%, k1 0.011): f 1612.7, centre (946, 543), k1 +0.183,
  k2 -0.169, rms 0.51 px, 88 tilted views, 90% coverage. Validation rules set before running:
  - card stops (184003Z): worst gap swing must at least halve: 25.3 -> 20.6 mm, FAIL (first two gaps improve,
    13.9 -> 8.6 and 15.1 -> 7.3 mm; the right-edge gap is overcorrected, 284-305 mm).
  - mat lines: bow difference must shrink: -2.53 -> +5.14 px, FAIL (flipped).
  Profile REJECTED and not kept in calibration/profiles. The board says strong bending (k1 ~+0.18..0.26 with
  k2 ~-0.17..-0.23, also from floor-level views alone); the mat says mild. Not resolved. Open suspects: a print
  stretched more in one direction (only the width was measured), the mat's lines or flatness, the board model.
- 2026-12-19: Camera settings (Jonathan, in OBSBOT Center): autofocus, AI tracking/auto-framing and the other
  automatic options were all on; switched off, focus manual, zoom 1x widest. Checked with test clips:
  - 181300Z (first try): still hunting, +0.30-0.40% while kneeling, overshoot on leaving. 182319Z: autofocus off
    but zoomed in ~2x by mistake. 182534Z (final settings): no hunting; +0.06-0.10% while a person stands in view,
    back to -0.02% after; smooth, with a 0.3 px slide, so perhaps the floor/stand flexing (not shown).
  - camstable.py revised after 182534Z (method changed after seeing data, noted in the file): patches moved from
    the mat's edges (which move when someone kneels on the mat) to the picture's corners, and only samples where
    width and height change together count as a zoom. Re-run on all clips: autofocus clip 181300Z FAIL (0.34%),
    182319Z PASS (0.025%), 182534Z FAIL (0.098%, rule 0.05%: kept). Older clips have few usable corners.
  Status: autofocus problem fixed; a ~0.07% effect with a person nearby remains, unexplained.
- 2026-12-19: Second lens attempt (174759Z dev, 175118Z validation): whole picture covered (94%), heights and
  tilts present, 0 missed frames, but still no steady model (focal length moves 2-27% across halves; floor-level
  views alone 3.7-15%). Cause found: THE CAMERA CHANGES ITS OWN PICTURE. lab/camstable.py tracks fixed patches at
  the mat's ends: the mat appears 0.4-0.8% larger while the board is held up near the camera, back near 0 when it
  is lowered (correlation with board distance -0.59). Every board and card clip FAILS the 0.05% rule (up to
  0.44-0.84%); the calm ball clips 065739Z and 072245Z PASS (max 0.02-0.05%), so the measurement is sound.
  Likely autofocus refocusing or automatic framing/zoom; not told apart. macOS reports the OBSBOT focus as
  "locked" and offers no zoom control, so the camera adjusts itself internally. Matters for all measuring:
  0.8% is 8 mm per metre. Next: switch the camera's automatic focus, framing and zoom off in OBSBOT Center,
  then check with camstable.py before re-recording the board.
- 2026-12-19: First real lens calibration attempt: NOT successful, no profile saved. Clips 171620Z (dev) and
  171917Z (validation) recorded fine (0 missed frames), but the board only moved along the mat (48% of the
  picture), at one height. Findings:
  - The standard lens model fitted its own views well (0.38 px) but gave a centre ~90 px off and unequal x/y
    focal lengths. Re-fitting on halves of the views: focal length moves 1.4-2.0% in every model.
  - Real corners scatter ~0.27 mm (~0.4 px) per view even when the board is still (not motion); synthetic
    corners scatter 0.03 px. A fixed board pattern of ~0.1 mm (print/flatness) repeats across clips (corr 0.9+).
    In synthetic tests strip-only views are fine at 0.03 px noise and unsteady at 0.4 px: noise + strip is the
    problem, so the next recording needs the whole picture and several heights.
  - Independent real check (lab/cardstops.py, card clip 172250Z, 17 card stops): the foot-line spacings seen
    from each stop change by up to 27.5 mm without a lens profile; with the most stable variant (square pixels,
    centre fixed, k1 only) 11.1 mm, but that variant also differs ~4% in focal length between the two clips, and
    synthetic tests show a too-simple model can be steady and still wrong (up to 21 px). Not adopted.
  - Spacings near the card are 302-307 mm (nominal 304.8, not tape-measured). Mat lines bow ~3-6 px, mostly
    together (the mat itself), lab/matlines.py.
  lenscal.py changes: picks views by tilt as well as position (6 -> 26 tilted views picked from the same clip);
  chooses the richest lens model that is steady on random halves (focal length <= 1%, k1 <= 0.02); refuses to
  save when no model is steady or coverage < 80% (it now refuses on 171620Z). Tests: 6 pass + 1 expected
  failure; the strip-only test's premise was wrong on first run (clean strip views are fine) and now adds the
  measured 0.4 px noise. calibration/README.md: re-record steps (whole picture, several heights, tilts).
- 2026-12-19: Card v1 and board v1 printed (US Letter, 100%). Jonathan measured with a ruler: card 100 mm line,
  tag 0 width and board width (175.0 mm) all "as expected" (exact readings not recorded; ruler, ~0.5 mm).
- 2026-12-19: Lens calibration, synthetic only (Tested, not on real footage). calibration/make_board.py writes
  board-v1.pdf: ChArUco 5x7, 35.0 mm squares, AprilTag 36h11 markers 26.0 mm, ids 10-26 (clear of the card's 0-3),
  layout read from OpenCV's own board. PDF rendered at 300 dpi: 17/17 markers, 24/24 corners, within 0.01 mm.
  lab/lenscal.py: finds the board in a clip, spreads views over the picture, fits OpenCV's lens model (k3 fixed),
  drops corners over 4x the median error and refits, warns on few tilted views or poor coverage, saves
  calibration/profiles/<camera>_<w>x<h>.json. lab/test_lenscal.py (made-up OBSBOT-like lens, rules set first):
  board found 36/36, rms 0.05 px, focal length +0.04% (PASS); whole-picture pixel rule FAILS (median 0.47 px: centre
  ~0.45 px off; over other seeds 0.3-1.6 px), kept as expected failure. What matters for the mat, bending left after
  the best perspective fit: 0.04 px median, 0.24 px max (rule added after that failure, same numbers: PASS).
  5 seeds each: no correction 6.6/16.3 px; flat + tilted views <= 0.05/0.25 px; flat-only board up to 9 px, so the
  recording must include tilted views. Without dropping bad corners, steep tilts gave up to 9 px.
  lab/cardcal.py: optional lens profile; then undistorts tag corners and solves the card's pose (PnP).
  lab/test_card_lens.py (rules set first, same as test_cardcal): card on the mat through the bending lens, profile
  measured from the board: on card 0.12-0.19 mm, ~300 mm beyond 0.26-0.66 mm: PASS (without the profile 3.7-5.9 mm).
  Frame edge (650-850 mm away): 0.57-1.55 mm with, 25-54 mm without. The card's no-lens 300 mm test still fails.
  calibration/README.md: what to print and how to record the board and card clips.
- 2026-12-19: Timing wobble explained (lab/frametiming.py), from the .frames.csv of all five clips. Frame stamps
  are late, never early: ~half within 0.2 ms of a steady beat, none over 0.3 ms early, ~10% late by 3-9.4 ms.
  Lateness tracks arrival at the Mac (corr 0.70-0.90) and bunches at exactly 5.000 Hz of Mac time. The beat is
  steady: 16.6438 ms (60.082-60.083 fps) in every clip, to 0.001 ms per 5 s window. So: USB/host delivery, not
  the shutter. Cost if ignored: a 2-frame (33 ms) interval is off by sd ~7%, worst 29%, >10% in 13-17% of cases.
  frametiming.steady_times gives each frame its slot on a locally fitted beat (missed frames leave gaps).
  Tests (rules set first): 6/6 pass. Unseen seeds: measured noise shape 200/200 (error sd ~0.007 ms); harsher
  two-sided shape 188/200 (fails: two drops within ~12 frames). Real clips: 0 missed frames, as in 1A.
  Getting there: three versions failed first (single-step rounding invented gaps; a running fit drifted; split
  jumps); each was fixed with a general rule, and the last checked on seeds it was not tuned on.
  NOT measured: that the shutter itself is steady. Needs the known-speed test.
- 2026-12-19: lab/matmarks.py: finds the mat's painted foot-mark lines (median of 40 frames, top-hat, vertical
  strokes kept if short and thin, upper/lower ticks paired one to one). Dev clip 063722Z only, pixels only.
  First run counted the mat's dark left edge as a tick (false line); fixed with a size rule (tick at most 0.35 of
  the mat width tall, 0.04 wide), not tuned to positions. Now: 5 lines (9' to 5'), confirmed on the overlay.
  Gaps along the mat middle: 457.8, 438.8, 438.1, 437.4 px. Lines lean -19 to +17 px top to bottom, fanning out
  from the frame centre (camera tilt and/or lens distortion; not separated yet). The 9'->8' gap is 4% longer than
  the others, near the frame edge: a hint of lens distortion, not a measurement. Purpose: a second, independent
  check on the card's scale once the card clip exists. Assumes 1 ft between marks (not tape-measured yet).
- 2026-12-19: lab/cardcal.py: finds card v1's AprilTags (OpenCV, SUBPIX corners) and fits pixels -> card mm.
  lab/test_cardcal.py draws the card through known homographies with blur, noise and JPEG. Rules set before the
  first run (at >= 1.0 px/mm: 4 tags; on-card error <= 0.5 mm; 300 mm beyond the card <= 1.5 mm).
  Result: tags found in every case down to 0.5 px/mm; on-card 0.32-0.35 mm at 1.0-1.36 px/mm (PASS); 300 mm beyond
  the card 0.8-2.1 mm, FAILS once (2.11 mm, rotated 90 deg + tilt). Other corner refinements compared (none,
  contour, apriltag): none passes all rules. Extrapolating from one small card magnifies corner error; kept as an
  expected failure until lens intrinsics + card pose (PnP) or a larger reference. Synthetic frames have no lens
  distortion; real footage will.
- 2026-12-19: Milestone 3 started. Decision (approved): AprilTag 36h11. calibration/make_card.py writes card-v1.pdf
  (vector, US Letter; tags 0-3, 50.0 mm, centres 140 x 190 mm; 100 mm and 4 in rulers) and card-v1.json (geometry
  in metres). Check: PDF rendered at 300 dpi by Apple's PDF renderer, read with OpenCV: all 4 tags found, sides
  49.93 mm, spacing 139.98 x 190.06 mm. Not yet printed.
- 2026-12-19: Live ball marker: Tested by hand (smooth, as described). Clip 072245Z recorded with it running:
  692/692 frames written, 0 skipped, 0 missed, 60.12 fps, so the finder does not disturb capture.
- 2026-12-19: Second validation clip 072245Z (a putt: empty mat, ball placed, putter beside it, roll, stop).
  Expected answer committed (0ac4f1b) before running. Python and Swift both: 2 of 2 rests found (9 px and 0 px off),
  100% coverage, 0 false rests (nothing reported on the empty mat, next to the putter head, or while rolling).
  Swift vs Python parity PASS (99.9% / 99.2% / segments identical).
- 2026-12-19: Groove Lab live ball marker (Tested, see above). GrooveCore LiveBallTracker runs BallFinder on its own queue,
  skipping frames while busy so capture and recording never wait; RestTracker gives "at rest" live with the same rule
  as the offline segments. Groove Lab draws a circle (yellow, green once at rest) and shows the finder's rate.
  Builds in release and debug; 11 GrooveCore tests pass. Not yet tried by hand. Run with `swift run -c release GrooveLab`.
- 2026-12-19: Milestone 2 Swift port (packages/GrooveCore/Sources/GrooveCore/BallFinder.swift), Tested.
  Mirrors lab/ballfinder.py v1 step by step (OpenCV kernels, rounding, edges). Checked with
  apps/GrooveLab ballfinder-check (release build) against the Python per-frame and segment outputs in lab/expected/.
  - Validation clip 065739Z scored against the expected answer: 5 of 5 spots, 0-7 px off, 100% coverage,
    0 false rests (same as Python).
  - Parity, criteria set before the first run (98% of frames within 2 px; segments within 2 px and 0.1 s):
    dev clip 063722Z PASS (98.2%, segments identical). Validation clip 065739Z FAIL, narrowly: 77.4% within 2 px,
    97.5% within 2.83 px (one diagonal step of the half-size grid), 10 frames >10 px (a different candidate);
    segment 5 off by 2.8 px, segment 4 start off by 0.12 s. Cause: Swift reads the luma plane, Python reads
    FFmpeg's BGR-to-grey; small grey differences move the centre by a grid step.
  - Speed: 26 ms per 1080p frame in release, decoding included (too slow for every frame at 60 fps).
  - GrooveCore unit tests: 10 pass (5 new synthetic ball finder tests).
  - Parity rules REVISED with Jonathan's approval (grid-aware): found/none agree >= 98% of frames, >= 97% of positions
    within one half-size grid step (2.83 px), same rest segments within 3 px and 0.15 s, and the same validation score
    as Python. Result: dev 063722Z PASS (99.9% / 98.9% / match), validation 065739Z PASS (99.9% / 97.5% / match),
    validation score 5 of 5 like Python. Swift port: Tested.
- 2026-12-19: Milestone 2 stationary ball finder v1: Validated, narrowly. Fresh validation clip 065739Z (room light,
  mat light 77, mat area drawn in Groove Lab, 5 spots incl. touching the 9' numeral and on painted lines).
  Expected spots written and committed (a3f85ce) before the run. Result: 5 of 5 spots found, positions within
  2-7 px of the hand-read spots (which are themselves only about +/-10 px), 100% of each still period covered,
  0 false rests. Limits: one clip, one mount, one lighting level, one day; rest segments often start or end
  0.5-1 s inside the hand's movement (boundaries not scored). The finder's output is kept as
  lab/expected/2026-12-19T065739Z_ball-at-rest.python-v1-segments.json, the reference for a Swift port.
- 2026-12-19: Decisions: Groove Vision requires normal room light; the mat area is drawn by hand in Groove Lab
  until the calibration card (Milestone 3) replaces it.
  - GrooveCore: light meter (mean luma 0-255 over the mat area, video range rescaled), LightCheck minimum 25
    (PROVISIONAL, from two clips: room 73-81, very dim ~2). Clip summary now stores matRegion and mat light at start.
    5 unit tests pass.
  - Groove Lab: drag a rectangle over the mat (saved per camera), live mat light with a "too dark" warning,
    Lighting and Set must be filled for every clip and are cleared after each one. Builds; not yet tried by hand.
  - Ball finder: searches only inside the mat area (from the clip .json, or --roi for older clips).
    Dev clip with --roi 30,265,1890,420: still 4 of 4 spots.
  - Dim clip 064014Z moved from validation to excluded as a below-minimum-light example.
- 2026-12-19: Milestone 2 stationary ball finder v1 (lab/ballfinder.py), In development. Python 3.9.6, OpenCV 5.1.0, NumPy 2.0.2.
  - Dev clip 063722Z (room light): 4 of 4 rest spots, ball marked in all four overlays, 0 false rests. Tuned here only.
  - Frozen at commit d34edb8, then ONE run on validation clip 064014Z (dim light, ball with alignment line):
    3 of 4 spots found, all three on the ball, 0 false rests. Still time covered roughly 6.5 of 13.5 s (~48%,
    against hand-read still periods at 0.5 s resolution).
    Misses: spot 1 (9 ft, 0-4.5 s) lost to the laptop sticker off the mat; spot 2 found only 1.25 of ~3.5 s because
    the dim-light position jitters past the 4 px stillness tolerance. Ball measures 44-48 px in dim light vs 55-60 px
    in room light: only its lit side passes the threshold, so the centre is likely biased toward the light.
  - This validation clip has now been looked at for failures; any fix needs a fresh validation clip to be scored.
- 2026-12-19: Milestone 1B, Tested. Decisions (approved): Swift package app run with `swift run`,
  shared code in packages/GrooveCore, HEVC clips at 40 Mbit/s with a per-frame timestamp CSV beside each clip.
  - packages/GrooveCore: CameraCatalog (find camera by name or id), CameraSession (format held through start,
    live fps and jitter), ClipRecorder (HEVC .mov + .frames.csv + .json summary with sha256), ClipManifest
    (appends to data/manifest.csv; refuses if the header changed). 4 unit tests pass (synthetic 1080p60 frames:
    120 written, 120 decoded back in order, HEVC, 1920x1080).
  - apps/GrooveLab: Groove Lab window (live preview, live fps/jitter/drops, record button, dev/validation set picker).
    Tried by hand 2026-12-19 (below).
  - apps/GrooveLab grooverec-check: headless 10 s recording from the OBSBOT through GrooveCore: 600 received,
    600 written, 0 skipped, 0 drops, 60.08 fps, 50.3 MB (40.3 Mbit/s). avmediainfo confirms 1920x1080, 9.987 s.
    The .mov stores time in 1/600 s steps; use the .frames.csv timestamps for timing work.
  - 2026-12-19 hand test of the window: Tested. Live 60.08 fps, interval std 2.54 ms, 12,990 frames with 0 driver drops.
    Clip 2026-12-19T063215Z_ball-at-rest: 853 frames received and written, 0 skipped, 0 missed, 60.08 fps, 14.2 s,
    71.5 MB HEVC (hvc1, checked with avmediainfo); CSV 853 rows; manifest row added, sha256 matches the file.
  - Tests need Xcode's toolchain: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`.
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
