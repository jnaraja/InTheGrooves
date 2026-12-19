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
| Milestone 3: calibration card | In development (card v1 generated; AprilTag 36h11) |

## Layout

- `tools/soundcheck/` Swift command-line probe for camera formats and timing
- `packages/GrooveCore/` shared Swift core: camera, recording, clip manifest
- `apps/GrooveLab/` Groove Lab Mac app (`swift run GrooveLab`)
- `data/` clip manifest (clips themselves are not tracked by Git)
- `lab/` Python workbench for recorded clips (added in Milestone 2)
