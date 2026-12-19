# InTheGrooves

Any setup. Same groove.

A music-inspired golf simulator for iPhone. Groove Vision (camera-based tracking) comes first,
starting with the Dance Floor Putting Lab.

## Status

| Item | Status |
| --- | --- |
| Foundation plan | Implemented (written; see the technical foundation doc) |
| Milestone 1A: Sound Check probe | In development (written, not yet compiled or run) |
| Milestone 1B: live preview and recording app | Planned |
| Milestone 2: stationary ball finder | Planned |
| Milestone 3: calibration card | Planned |

## Layout

- `tools/soundcheck/` Swift command-line probe for camera formats and timing
- `data/` clip manifest (clips themselves are not tracked by Git)
- `lab/` Python workbench for recorded clips (added in Milestone 2)
