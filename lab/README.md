# Groove Lab bench (Python, offline only)

Algorithms are tried here on recorded clips before any Swift port. Never used on the live camera.

Setup (once):

    python3 -m venv lab/.venv
    lab/.venv/bin/pip install -r lab/requirements.txt

Stationary ball finder (Milestone 2):

    lab/.venv/bin/python -I lab/run_ballfinder.py data/clips/<clip>.mov

Output goes to lab/out/<clip>/ (git-ignored): detections.csv, segments.json, overlay_N.jpg.

Rules: tune only on clips marked `dev` in data/manifest.csv. Run `validation` clips only to score a frozen version.
