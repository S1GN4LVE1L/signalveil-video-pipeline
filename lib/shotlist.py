"""Shot list rules shared by bin/scripts.py (writer replies), bin/shots.py (production) and lib/approved.py (the
Production worker's gate). Templates: config/shots.json (SV_SHOTS overrides); prices: config/scoring.json `higgsfield`."""
import json, os, pathlib

from svdb import REPO, schema_errors

TEMPLATES = json.loads(pathlib.Path(os.environ.get("SV_SHOTS") or REPO / "config/shots.json").read_text())["templates"]
HF = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())["higgsfield"]
LOCAL = {"diagram", "code", "terminal", "stat_card", "source_tag", "title_card"}  # exact content: never AI-drawn
HIGGSFIELD = {"hook", "broll", "thumbnail_plate"}
ANIMATED = {"hook", "broll"}  # a thumbnail plate stays a still and is not in the runtime


def renderer(shot_type):
    return "higgsfield" if shot_type in HIGGSFIELD else "local"


def shot_errors(shots, n_claims):
    """What makes a writer's Shot list unusable: a template for another type (code, diagrams or UI sent to Higgsfield)
    or slot values its template doesn't allow."""
    errs = []
    for i, s in enumerate(shots, 1):
        t = TEMPLATES.get(s["template_id"])
        if t is None or t["type"] != s["type"]:
            errs.append(f"Shot {i}: template {s['template_id']!r} is not a {s['type']} template")
            continue
        slot_errs = schema_errors(t["slots"], s["slots"], f"Shot {i} slots")
        errs += slot_errs
        if s["type"] in ANIMATED and s["duration_s"] < HF["video_min_s"]:  # Higgsfield would clamp it up and charge more
            errs.append(f"Shot {i}: a {s['type']} lasts at least {HF['video_min_s']} s")
        if not slot_errs and s["slots"].get("claim", 0) > n_claims:
            errs.append(f"Shot {i}: Claim {s['slots']['claim']} is not one of the Script's")
    return errs


def higgsfield_share(shots):
    runtime = sum(s["duration_s"] for s in shots if s["type"] != "thumbnail_plate")
    return sum(s["duration_s"] for s in shots if s["type"] in ANIMATED) / runtime if runtime else 0


def num(x):
    return f"{x:g}"


def worker_input(step, shot, still_job=None):
    """The Production worker's whole input for one Still or animation: built here, rebuilt by its gate."""
    prompt = TEMPLATES[shot["template_id"]]["prompt"].format(**shot["slots"])
    if step == "still":
        return f"image {HF['image_model']} 9:16 {num(HF['image_credits'])}\n{prompt}\n"
    d = shot["duration_s"]
    return f"video {HF['video_model']} 9:16 {d} {still_job} {num(d * HF['video_credits_per_s'])}\n{prompt}\n"


def price(step, shot):
    return HF["image_credits"] if step == "still" else shot["duration_s"] * HF["video_credits_per_s"]
