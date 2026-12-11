#!/usr/bin/env python3
"""Approval-state rules for tool-holding workers whose input is prose (bin/sv-claude runs this for mcp/agents/<worker>.gate).
A charset rule can't stop plain-word injection in prose, so the input must be text the Founder has approved.
Usage: approved.py <rule> < input. Exit 0: the rule holds; 1: it doesn't; 2: unknown rule. Fails closed on any error.

gate1_narration: exactly two lines, "voice <the configured vidIQ voice>" and the narration of a Video in state gate1_approved, word for word.
approved_shot: the Production worker's input for a Higgsfield Shot of a Gate 1-approved Script, rebuilt here from the DB
(lib/shotlist.py worker_input): its Still while the Video is gate1_approved, its animation from the stored Still job id
once the Stills are approved (stills_approved). Model, price and prompt come from config, never from the caller."""
import json, os, pathlib, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))


def gate1_narration(text):
    from svdb import REPO, connect
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    cfg = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())
    if len(lines) != 2 or lines[0] != f"voice {cfg['voice']['vidiq_voice']}":
        return False
    rows = connect().execute("""SELECT s.script FROM scripts s JOIN videos v USING (slug)
                                WHERE v.state = 'gate1_approved' AND s.script IS NOT NULL""").fetchall()
    return any(json.loads(r["script"]).get("narration") == lines[1] for r in rows)


def approved_shot(text):
    from shotlist import ANIMATED, HIGGSFIELD, worker_input
    from svdb import connect
    db = connect()
    rows = db.execute("""SELECT v.slug, v.state, s.script FROM scripts s JOIN videos v USING (slug)
                         WHERE v.state IN ('gate1_approved', 'stills_approved') AND s.script IS NOT NULL""").fetchall()
    for r in rows:
        for n, shot in enumerate(json.loads(r["script"]).get("shots", []), 1):
            if r["state"] == "gate1_approved" and shot["type"] in HIGGSFIELD and text == worker_input("still", shot):
                return True
            job = db.execute("SELECT still_job FROM shots WHERE slug = ? AND n = ?", (r["slug"], n)).fetchone()
            if (r["state"] == "stills_approved" and shot["type"] in ANIMATED and job and job["still_job"]
                    and text == worker_input("animation", shot, job["still_job"])):
                return True
    return False


RULES = {"gate1_narration": gate1_narration, "approved_shot": approved_shot}

if __name__ == "__main__":
    rule = RULES.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if rule is None:
        sys.exit(2)
    try:
        sys.exit(0 if rule(sys.stdin.read()) else 1)
    except Exception as e:
        print(f"approved: {e!r}", file=sys.stderr)
        sys.exit(1)
