# InTheGrooves

Any setup. Same groove.

A music-inspired golf simulator for iPhone. Groove Vision (camera-based tracking) comes first,
starting with the Dance Floor Putting Lab.

## Status

| Item | Status |
| --- | --- |
| Foundation plan | Implemented (written; see the technical foundation doc) |
| Milestone 1A: Sound Check probe | Tested (1080p60 on the OBSBOT, three lighting runs) |
| Milestone 1B: live preview and recording app | Tested (Groove Lab records 1080p60 HEVC, 0 missed frames) |
| Milestone 2: stationary ball finder | Validated on two room-light clips; Swift port Tested; live in Groove Lab |
| Milestone 3: mat calibration (card slid along the mat) | Tested, closed with limits (middle feet within 1 mm; 9' end ~3 mm long) |
| Milestone 4: ball positions in mm | Tested, closed with limits (8' to 5' within 2.5 mm, 14/15 rests) |
| Milestone 5: rolling ball speed (Python lab) | Closed; overhead timing Validated narrowly (7 putts within 0.46% of iPhone slow motion) |
| Milestone 6: live putt readout in Groove Lab | Closed; Validated on one session (10 putts, live 8'→6' within 0.67% of iPhone slow motion) |
| Milestone 7: no-paint timing (distance from where the ball started, 1'→3') | Closed; Validated (15 putts over three sessions within 1.05% of iPhone slow motion; reads ~0.6% short) |
| Milestone 8: iPhone Sound Check app | Closed; Tested (iPhone 17 Pro Max 1080p at 240/120/60 fps, 0 drops; 162 s at 240 clean) |

## Layout

- `tools/soundcheck/` Swift command-line probe for camera formats and timing
- `packages/GrooveCore/` shared Swift core: camera, recording, clip manifest
- `apps/GrooveLab/` Groove Lab Mac app (`swift run GrooveLab`)
- `data/` clip manifest (clips themselves are not tracked by Git)
- `lab/` Python workbench for recorded clips (added in Milestone 2)
