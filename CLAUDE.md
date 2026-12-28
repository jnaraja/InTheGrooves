# InTheGrooves: project context for Claude

Music-inspired golf simulator for iPhone. Slogan: "Any setup. Same groove." Owner: Jonathan,
a computer engineer (Python, SQL, JS, Flask, Git) who is new to Swift, computer vision, and golf physics.

## How to work with him
- One meaningful milestone at a time. For each: what we build, why, files touched, exact commands,
  how to test, what success looks like, known limits, next step.
- Never fabricate test results. Never claim hardware compatibility or accuracy that has not been measured.
- Status words: Planned, In development, Implemented, Tested, Validated, Blocked. Compiling is not done.
- Ask before major architecture changes or anything paid. Explain tradeoffs first.
- Keep a changelog. Tag stable milestones in Git. Preserve working versions before experiments.
- Do not overfit algorithms to his small set of test clips. Keep calibration/dev data separate from validation data.

## Decisions already approved
- Swift core package (no UI) for everything that ships; shared by a Mac lab app and the future iPhone app.
- Python and OpenCV only as an offline lab bench on recorded clips, never on the live camera.
  A Python algorithm is ported to Swift only after it works on recorded clips; its output becomes the expected test result.
- Calibration: printed card with four AprilTag or ArUco markers laid flat on the mat gives the ground-plane
  homography; one-time lens calibration per camera and resolution; saved profiles. Tag family: AprilTag 36h11
  (approved 2026-12-19). Python reads it with OpenCV's aruco module (verified); Swift uses the AprilTag C library
  v3.4.5 (BSD 2-Clause; license shown and approved 2026-12-20; vendored as GrooveCore's CAprilTag; credit it in the app). Card v1: calibration/card-v1.pdf, geometry in calibration/card-v1.json.
- Internal units: meters, seconds, radians. Every shot field is tagged measured, estimated, or unavailable.
- Process locally; no paid services or cloud dependencies for now.
- Graphics engine: RealityKit (Apple, free, Swift; iPhone + Mac; Windows would need a separate port later), chosen
  over Unity/Unreal/Metal/WebGPU (Jonathan, 2026-12-27). GrooveCore physics stays the source of truth; graphics only
  draw it. First step: a 3D Dance Floor (same green, PuttSim, scoring; low camera; slope grid), measured on the
  phone (fps, memory, heat) before any demo hole. Full-swing shots are not measured yet (SC4: CSV only), so a
  future tee box would use typed, imported or made-up shots, labelled as such.

## Hardware (facts to verify, not assume)
- OBSBOT Meet 2 webcam (published: 4K30, 1080p60, 720p60, 79.4 deg diagonal FOV, USB 2.0 link; NOT measured on his unit).
- MacBook Pro on macOS Tahoe 26.7.3. iPhone 17 Pro Max for later testing (formats unchecked).
- Mat: green, 9 ft x 1 ft. Camera mounted above, looking down. Plain white balls, some with alignment lines.
- Voice Caddie SC4 Pro: no public SDK found. CSV import first; live Bluetooth unconfirmed. Not usable for putt speed
  (Jonathan, 2026-12-19). For speed checks he has a ramp and the iPhone (slow-motion video).

## Current state
- Milestone 1A, Sound Check probe: tools/soundcheck (0.2.0). Status: Tested (2026-12-19).
  OBSBOT 1080p60 (pick with --device obsbot; numbers shift): 60.08-60.09 fps, 0 missed frames, 0 drops in three 30 s runs
  (room, dim, bright; light not measured). Timestamps wobble up to ~9 ms: explained 2026-12-19 as late-only USB/host delivery
  (lab/frametiming.py; use steady_times for any speed). Shutter steadiness not yet measured (known-speed test).
  First frame arrives ~2.2 s after start. Details in CHANGELOG.md.
- Milestone 1B, Groove Lab app (apps/GrooveLab, `swift run GrooveLab`) on packages/GrooveCore. Status: Tested (2026-12-19).
  Hand test: 853/853 frames written, 0 missed, 60.08 fps, ~5 MB/s HEVC, manifest row written. Use .frames.csv for timing.
  GrooveCore tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` (CLI tools lack XCTest).
- Milestone 2 stationary ball finder v1 (lab/ballfinder.py). Status: Validated, narrowly (2026-12-19).
  Fresh room-light validation clip 065739Z: 5/5 spots, within 2-7 px of hand-read spots, 0 false rests. One clip, one
  mount, one light level. Room light required (min mat light 25, provisional); mat area drawn in Groove Lab.
  Swift port (GrooveCore BallFinder.swift): Tested. Validation score 5/5 like Python; parity passes the approved
  grid-aware rules on both clips. Check: `swift run -c release ballfinder-check <clip> --reference ... --segments ...`
  in apps/GrooveLab. 26 ms/frame in release. Live marker in Groove Lab: Tested (run with `swift run -c release GrooveLab`).
  Second validation clip 072245Z (a putt): 2/2 rests, 0 false rests, Python and Swift identical.
- Milestone 2 is complete within its limits: room light, one mount, hand-drawn mat area, pixels only.
- Milestone 3 calibration: Tested, closed with measured limits (2026-12-19; Jonathan chose to move on). Use
  lab/matcal.py (card slid end to end along the mat; no lens profile). Measured accuracy along the mat, validation
  clip 194923Z: middle three feet within 1.0 mm of 304.8 each; the 9'-8' foot reads ~3 mm long (tape 305 mm),
  so ~1% scale error at the 9' end; 4 ft span +3.2 mm (rule 3 mm: FAILED narrowly). Across-mat scale: card only,
  not checked independently. Mat must not move between the card clip and the clips it calibrates.
  History of milestone 3 below.
- Milestone 3 history: Card v1 generated (US Letter, four 50 mm tags, centres 140 x 190 mm,
  100 mm and 4 in rulers); PDF render measured: tags 49.93 mm, spacing 139.98 x 190.06 mm (within a 300 dpi pixel).
  Printed 2026-12-19 with the board; ruler checks as expected. Next: record the board and card clips
  (calibration/README.md).
  lab/cardcal.py reads the card (synthetic test: ~0.3 mm on card, up to 2.1 mm 300 mm away; needs lens intrinsics).
  lab/matmarks.py finds the mat's painted foot lines (dev clip: 5 lines, gaps 457.8/438.8/438.1/437.4 px), an
  independent scale check for the card; foot spacing not tape-measured yet.
  Lens calibration: calibration/board-v1.pdf (ChArUco, ids 10-26) + lab/lenscal.py; card fit takes the lens
  profile and solves the card pose. Synthetic only: ~300 mm beyond the card 0.26-0.66 mm (no profile: 3.7-5.9 mm).
  Recording steps in calibration/README.md (flat AND tilted board views are required).
  First real attempt 2026-12-19 (clips 171620Z/171917Z): no profile saved; board covered only the mat strip at one
  height and real corner noise is ~0.4 px, so no model was steady. Re-record per calibration/README.md.
  lab/cardstops.py is the real-footage check (card clip 172250Z: spacing swings 27.5 mm with no lens profile).
  BLOCKER found 2026-12-19: the OBSBOT changes picture size by 0.4-0.8% by itself when something comes near it
  (autofocus or auto framing; lab/camstable.py, rule 0.05%). Calm ball clips pass. Settings must be locked in
  OBSBOT Center and confirmed with camstable.py before any calibration. macOS shows focus "locked" regardless.
  Fixed 2026-12-19: autofocus, auto-framing etc. off, manual focus, zoom 1x widest (clip 182534Z): no hunting;
  ~0.07% size change remains while a person stands in view (cause unknown; camstable still FAILs its 0.05% rule).
  Clips before 182534Z were taken with the automatic features on.
  2026-12-19 (after 234325Z): exposure set to manual, shutter 1/500 s in OBSBOT Center (Jonathan). Clips before
  that have ~1/60 s exposure (rolling balls smeared ~one frame long).
  Lens profile from 183225Z (300 views, square model) FAILED both validation rules (card stops, mat lines) and
  was rejected. Board and mat disagree on lens bending; unresolved. No lens profile in use.
  Floor plank seams say mild barrel (k1 ~-0.06), board says strong pincushion; both fail the mat checks, but those
  are confounded: the mat is wavy (card tilt varies up to 2.5 deg along it). A taut string is still the needed
  lens test. A single small card cannot calibrate the whole (wavy) mat.
  Mat-wide calibration (lab/matcal.py, all card stops fitted together with lens bending; check lab/matcal_check.py):
  Tested 2026-12-19 on dev card clip 184003Z: foot gaps 303.9/306.2/303.5 mm, span 913.6 vs 914.4 (rules +/-3 mm,
  PASS). Synthetic: wavy mat 2.8 mm worst; its +/-1.5 mm gap rule failed (1.8 mm). Not Validated: needs a fresh
  validation card clip. Accuracy is along the mat only (foot lines); across-mat scale comes from the card alone.
  Validation clip 193350Z FAILED the same rules: gaps 308.4/305.1/305.9/303.9 mm, span +4.0 mm; the long gap is the
  leftmost (9'-8'), at the picture's edge; tape says 305 mm, so the fit is off there. That line lay beyond the card
  stops' reach, at the mat's end (lens model variants don't fix it). 193350Z moved to dev. matcal_check now says
  INCOMPLETE if any foot line is outside the stops' reach. Mat end curls down (would read short, not long).
  Validation clip 194923Z (all lines covered): gaps 307.7/305.0/305.7/304.0 PASS, span +3.2 mm FAIL. The 9'-8'
  gap reads 2.7-3.7 mm long in every fit (tape 305); other gaps within 1 mm. Cause unknown. Status: Tested.

- Milestone 4 ball positions in mm: Tested, closed with measured limits (2026-12-19; Jonathan chose to move on).
  Use: run_ballfinder.py, then ballmm.py --clip (outline cone fit + ball-height correction) with a matcal.json from
  the same camera position. Measured (box clips): 8' to 5' within 2.5 mm (14/15 rests). Limits: 9' end not
  confirmed (box misses there unexplained); a ball ~1/3 hidden still fits right (checked by eye); a ball held still in a hand counts as
  a rest; the finder can lock onto printed objects; one mount, room light; validation rules failed (14/17).
  History of milestone 4 below.
- Milestone 4 history: lab/ballmm.py (ball-height correction; synthetic 0.45-1.11 mm
  for focal error 0-5%). Real baseline on dev clip 195847Z FAILED (offsets up to 8.5 mm): ball finder centre bias
  near white lines/shade, 1 false rest, 1 missed rest. lab/ballrefine.py (outline cone fit, ballmm.py --clip) fixes
  most: 13/15 rests within 4 mm of their line; still FAILS at the 9' end (+9.7, +6.0 mm). Synthetic cone fit:
  0.24 px, 0.16 mm (lab/test_ballrefine.py). Validation clip 201853Z FAILED: middle feet 12/12 within 1.7 mm,
  ends off by up to 11.6 mm toward the centre (= size of the ball-height correction; correction error or by-eye
  placement parallax). Box test 203102Z (ball against a box set on the line): ends within 1.1-2.8 mm of the
  expected 21.3 mm, so the correction holds; by-eye placement was the likely cause. 7' failed (box off the line).
  Check: lab/ballmm_check.py. Box validation 203439Z: 8'/7'/6'/5' at 16.8/18.9/18.1/18.1 mm vs 21.3 (rule +/-4;
  8' fails by 0.5; no 9' box): explained after the fact: box on the paint's edge, paint 7.0 mm wide, so expected
  17.8 mm; all four within 1.1 mm of that. Box validation 204358Z: FAIL 14/17; 8'-5' 14/15 within 2.5 mm; 9'
  failed, cause unknown (not the box hiding the ball: the fit was right there).

- Milestone 5 rolling ball speed: closed with measured limits (2026-12-20; Jonathan chose to move on). Overhead foot-to-foot timing (lab/iphone_check method,
  lab/speed_at_line.py): Validated, narrowly (2026-12-20): 7 putts, 8'->6' within 0.46% of iPhone 240 fps (rule 2%);
  the rule asked for 8 putts, Jonathan accepted 7. Limits: one mount, dark evening room (WARM_EDGE 70), firm putts
  (8'->6' in 0.75-1.26 s), 8'-6' stretch only. Launch speed (balltrack.py) not validated.
  History: lab/balltrack.py (launch speed/direction); synthetic PASS
  (0.06%, lab/test_balltrack.py; no skid phase in the synthetic). Real ramp clip 234325Z: exposure ~1/60 s with
  current settings, ball smeared one frame long, outline fit jitters 3-4 mm: not scoreable.
  At 1/500 s + ISO 6400 (000904Z): sharp ball, clean rolls; repeats 2.1/3.0/5.9% (rule 3%), sqrt(height) ratios
  FAIL (1.24/1.49 vs 1.58/2.00); v^2 linear in height with a ~1.4 in offset (ramp geometry?). Truth for real putts:
  ramp (repeatability) and iPhone slow motion.
  iPhone check (002414Z + Iphone_check.mov, 240 fps): INCONCLUSIVE on the 8'->6' 2% rule (3 long rolls only; the
  8' tick is blurred in the edge-on view: one fit passes 3/3, another fails 2/3). 7'->6' within 2% in 3/3 either way;
  clocks agree to 0.016% over 57 s. Re-record with the phone raised or upright markers at the foot lines.
  Second try (012216Z + iphone_check2.mov, phone raised): PASS on 2 scoreable rolls (8'->6' +0.44/+0.57%); all 11
  foot-to-foot intervals within 1.54%. Long rolls only for the rule; one session. Needed WARM_EDGE 70 in darker,
  warmer light (check only). Overhead camera ~11 px off since card clip 233040Z: recalibrate before position work.
  Speed at a fixed line (lab/speed_at_line.py, three ramp sessions): same-height repeats within 3% in 6 of 8 groups;
  across sessions 1 in 5.1% and 2.5 in 4.5% FAIL, 4 in 2.7% PASS (one session 3-5% faster: ramp setup likely).
  v^2 at 8' not linear in height (unexplained). Launch-speed energy question still open.
  Ramp-foot session (014813Z + ramp_foot_iphone.mov): spin not measurable (no line visible); ball hops ~4-5 mm off the
  board's raised end; no sign of a long skid (noisy). 2.5 in group low in every session: suspect the marked heights.
  Ramp marks are really 1.75 / 3.0 / 4.0 in above the wood (not 1/2.5/4); mat surface ~0.63 in up. Ramp-end speeds
  vs the rolling limit: +13% / -6% / -5% (low mark unexplained). Ramp = repeatability only; iPhone = speed truth.
  Putt validation 043522Z + putts_iphone.mov: INCOMPLETE (4 of 8 needed putts passed 6'); those 4 agree within
  0.5% (8'->6'), all 13 intervals within 0.75%. Needs 4+ more putts past 6'. New card clip 043201Z (camera moved).
  Part 2 (050035Z + putts_iphone2.mov): 3 more, within 0.30%. Total 7 of the 8 needed, all within 0.46%: one short.
  Evening light needs WARM_EDGE 70 for the outline fit (ballrefine default 40): open issue.

- Milestone 6 live putt readout: closed, Validated (2026-12-22), one session; tag v0.9-live. Groove Lab "Putt readout" (GrooveCore
  LivePuttTimer): speed at 8' and 8'->6' time, measured. Live 8'->6' within 0.67% of iPhone 240 fps on 10 fresh putts
  (rule 2%, >= 8); live = putt-check on the same recording within 0.13%. Keeps up at 60 fps (search 5-9 ms; a few
  skipped frames while recording). Uses the finer vpeak ball centre and the small following window (both rules of
  lab/putt_parity.py pass). Needs: calibration from a card clip at the current camera position (lab/matcal.py),
  mat light >= 25 along the whole mat (a lamp on the 9' end), "Leftmost foot line" set to match the lines found
  (9' at the mat's edge is sometimes missed). Check tools: live-sim, putt-check, lab/live_val/compare.py.
  Limits: one mount, one session, painted foot lines (no-paint timing is the agreed next milestone).
- Milestone 7 no-paint timing: closed, Validated (2026-12-24); tag v0.10-gates. Groove Lab Timing "Distance from
  start (1'->3')" (lab/gates.py, GrooveCore GateTracker): virtual gates 1 ft and 3 ft from the ball's rest point,
  1'->3' time and speed at 1', measured; not timed if it stops within 10 cm past 3 ft; false picks (> 100 mm/frame)
  dropped. "Ball rolls (in the preview)" sets the direction as seen on screen; "Mirror preview" is display only.
  Validation vs iPhone 240 fps side view (lab/gates_val/compare.py): 15 putts over three sessions within 2% (worst
  1.05%): 6 timed live (part 3, live = putt-check within 0.0005 s), 9 by the live code on recordings (parts 1-2).
  Every putt reads short (mean ~-0.6%): cause not established (calibration height 1129 mm vs taped 37 in).
  Also: 240 fps thinning check PASS (60 fps within 0.08% of 240 fps, iPhone Slo-Mo). Limits: one mount (OBSBOT 1080p60,
  9' on the picture's left), medium-firm putts, painted-line timer still lacks the false-pick fix and found 7' twice
  at this mount. iPhone as a Mac webcam: 720p60 max, ball ~36 px (finder minimum 36): not usable yet.

- Milestone 8 iPhone Sound Check (apps/iPhone/SoundCheck.swiftpm, Swift app package; GrooveCore shared): closed,
  Tested (2026-12-24); tag v0.11-iphone. iPhone 17 Pro Max main lens 1080p: 240 fps (binned format) 239.90 fps, 120 at 119.95, 60 at 59.98,
  0 drops, 0 encoder skips, perfectly even stamps, 30 s each. Formats: data/iphone_formats_2026-12-24.txt.
  Check clip 070235Z (162 s at 240, lock on): 0 drops; picture size creeps to ~+0.07% (no jumps; rule 0.05%);
  ball 53 px and sharp in the binned 240 format; finder finds it. Heat over longer sessions not measured.
  Free signing (Personal Team, 7-day installs). Next: Milestone 9, putt readout on the phone (approved 2026-12-24:
  calibrate on the phone from a card clip, record 240 fps, time on every 4th frame, 1'->3' readout).
- Milestone 9 putt readout on the iPhone: closed, Validated (2026-12-26), one session; tag v0.12-phone. In the Grooves
  app (apps/iPhone/SoundCheck.swiftpm): calibrate on the phone from a card clip (GrooveCore ClipCalibration; focal
  length from the format's field of view), 240 fps, gate timing on every 4th frame (LivePuttTimer.frameStride),
  1'->3' time and speed at 1', measured. Validation 023709Z (card 015208Z): 10 live putts within 0.148% of the 240 fps
  reference (rule 1%); live = live-sim --stride 4 (any --skip phase) within 0.173% (rule 0.2%); phone calibration
  identical to matcal-swift. 0 drops, search ~5 ms, heat "fair". Needs the Release build (Debug is ~80x slower and
  drops frames). Direction: yellow arrow on the preview + "Flip direction" (the preview can be upside down vs the
  recording when the phone points down). Limits: one session, one mount, firm putts only (1'->3' 0.39-0.61 s);
  speed at 1' off on putts > 1.6 m/s (one +4.6%, one missing); camera height 4.3% below tape (cause unknown).
- Milestone 10 Dance Floor (putting screen on the phone): closed, Validated (2026-12-26), one session; tag
  v0.13-dancefloor. App opens on Dance Floor: estimated roll in feet on a chosen Stimp (lab/rollcheck.py, GrooveCore
  RollEstimate: steady slowing after 1 ft; Stimp release speed 1.83 m/s, published, not measured), measured ball
  speed at 1 ft in mph, 1'->3' time, Tracklist (measured putts only). Mat check: dev fit 0.4418 m/s^2 (= Stimp 12.4)
  from 022244Z; validation 025626Z 12/12 stops predicted within 3.1% (rule 5%). Limits: stops 0.48-0.88 m only,
  one session, one mat/mount; real-green distances are estimates. Tracklist filter built after the session, not run.
  Found after closing (2026-12-26): firm putts still slide at 1 ft, so the 1 ft estimate read up to 43% long past
  3 ft. Fixed, Validated narrowly (2026-12-26, 040158Z): speed fit +/-0.084 s, roll estimate from the 3 ft speed;
  live 1 ft within 1.52%, 3 ft within 1.21% of 240 fps (Jonathan accepted 4 firm putts of 5). Open: firm-putt roll
  past 3 ft unverified (mat slows fast balls 0.55-0.74 m/s^2); a foot crossing the mat was timed as a putt.
- Milestone 11 Dance Floor target game: In development (2026-12-26). Target distance, tiers Perfect Pitch / In the
  Pocket / On Beat / Off Beat (0.5 / 1 / 2 ft; 3/2/1/0 points), groove streak, synthesized sounds (GrooveCore
  GrooveScore, app GrooveSounds). Check lab/score_check.py on a phone log. First sessions: score_check 18/18; false runs
  now filtered (isFreeRoll, built). Putting green view (GreenView, golfer's view, ball rolls to the estimate; distance
  only) built, Simulator only. Flip direction now works during the readout (direction bug report; cause unconfirmed).
  Later the same day: live green (follows the real ball), ceramic cup sound, panel hide, camera view Rotate/Mirror/Turn.
- Milestone 12 Undulation: In development (2026-12-26). Dance Floor modes Flat / Undulation: generated sloped greens
  (GrooveCore GreenSurface, PuttSim; tests PuttSimTests), tap to aim, slope colours + draped grid + rolling dots,
  random hole 3-20 ft, scored by simulated distance from the hole. Game simulation from the measured speed; the start
  line is the tapped aim (not measured). Simulator only so far. Accuracy putting samples come after (Jonathan).
  2026-12-27: dots ride the grid lines; ball follows its curving route live; 2D scenery and per-pixel grass
  (the 2D drawing's limit; superseded by milestone 13 once that works).
  2026-12-27: realistic greens (GrooveCore GreenSurface realistic model, RealisticGreenTests: hole area <= 1.5/2/2.5 %,
  every hole holeable); classic greens kept for old logs; log column green_model. Simulator only.
- Milestone 13 3D Dance Floor (RealityKit): In development (2026-12-27). Panel "3D green (test)" in Undulation;
  Green3DView.swift, GrassTextures.swift, GrooveCore GreenMesh (+ tests). App minimum iOS 18 (phone: iOS 27.3).
  Rules (set before testing, approved): 0 camera drops and live = live-sim within 0.2%; render fps median >= 60
  during putts, no 0.5 s under 30; memory not growing (report numbers); heat fair or better. 10-minute phone
  session with the live readout at 240 fps. Simulator only so far.
- Milestone 14 putt lifecycle + physics from the first frame: closed, Tested (2026-12-27), one session; tag v0.14-lifecycle.
  Phone (211109Z, 212737Z): 14/14 timed putts launched at 3 ft and scored on the played roll, 8 camera events
  ignored, launch delay 0.67-0.97 s (median 0.82), no snaps seen (Jonathan). Built 2026-12-27: GrooveCore PuttLifecycle,
  PuttSim.sample, PuttScenarioTests; app waits for the readout's 3 ft speed then rolls PuttSim from the start line;
  camera events ignored during a putt; Physics debug toggle. Phone rules: 0 resets of an active putt, ball never moves
  after stopping on timed putts; launch delay reported (log launch_delay_s). Next: 15 cup model, 16 engine split/replay.
- Milestone 15 cup model: In development (2026-12-27). GrooveCore CupPhysics (Hogan & Antali 2025 rim model after
  Holmes 1991; literature values, not measured): drop / fly-over / lip-out; PuttSim cup .rim default (.speedLimit kept
  for old logs); CupPhysicsTests reproduce the paper's numbers. Log cup_events. Next: phone check, then 16.
  2026-12-27 also: ready ping (GrooveCore RestWatcher; ping when the ball rests and the app takes a putt) and putt
  replay with distance travelled (Undulation; display only), Implemented, Simulator + recorded clips only.
  Then: camera defaults to its highest rate (240); made-putt replay zooms to the cup + "Groove Drop" animation;
  ball spotlight on the camera view. Phone 033529Z: ping 13/13 putts; only 1 putt reached the cup (cup model still
  unchecked on the phone); one ~3 s stall with 152 drops before the first putt (cause unknown).
## Repo layout
tools/soundcheck (Swift CLI probe), data/manifest.csv (clip manifest; clips in data/clips are git-ignored), lab/ (Python, later),
packages/GrooveCore (Swift core), apps/GrooveLab (Mac lab app; iOS later), docs/.
Brand terms (Groove Vision, Dance Floor Putting Lab, Groove Lab, Sound Check, Jam Session, Tracklist, SLAP!) apply to user-facing text.
