#!/usr/bin/env python3
"""run.py <slug>: takes one Video as far as it can go, stops where the Founder decides, and goes on from there when run again.
run.py alone lists the Videos and what each waits for.

It keeps no state of its own: opportunities.db owns every state (ADR 0002) and each decision reads it anew, so a Video moved by
bin/advance.sh or by hand, or left by a killed run, is picked up where it is. Each step is the pipeline's own, run through
bin/stage.sh, which retries it once and logs it; a step takes every Video in its state, not only this one. Before each step
reconcile.py files the Video and reads the Founder's moves.
It holds advance.sh's lock while it runs, and so does the step it started if it is killed, so no step runs twice at once.
A step that ran without moving the Video stops the run instead of repeating, and so does a failed reconcile.py. Env: see lib/svdb.py; SV_BIN (steps, tests only).
"""
import fcntl, os, pathlib, subprocess, sys

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "lib"))
from svdb import STATE, connect

BIN = pathlib.Path(os.environ.get("SV_BIN") or REPO / "bin")
NEXT = {"approved": "scripts", "scripted": "scripts", "stills_approved": "shots", "producing": "check", "checked": "assemble",
        "gate2_approved": "distribute"}
WAITS = {"proposed": "your pick", "judged": "Gate 1", "stills_pending": "Stills approval", "flagged": "you: it is Held",
         "assembled": "a fix by hand: no step takes a Video in this state"}
OVER = ("scheduled", "rejected", "failed")


def video(slug):
    return connect().execute("""SELECT state, hold, slug IN (SELECT slug FROM voiceovers) AS voiced, slug IN (SELECT slug FROM packaging) AS packed
                                FROM videos WHERE slug = ?""", (slug,)).fetchone()


def place(v):
    return f"{v['state']}/{v['voiced']}/{v['packed']}"


def waiting(v):
    if v["state"] == "gate2_pending" and v["packed"]:
        return "Gate 2"
    return WAITS.get(v["state"])


def due(v):
    """The step this Video is due, or None."""
    if v["state"] in OVER or waiting(v):
        return None
    if v["state"] == "gate1_approved":
        return "shots" if v["voiced"] else "voice"
    return "gate2" if v["state"] == "gate2_pending" else NEXT[v["state"]]


def run(slug, lock):
    """Runs each step the Video is due, and says why it stopped."""
    def stage(step):
        return subprocess.run([str(BIN / "stage.sh"), f"{step}.py"], check=False, pass_fds=(lock,)).returncode

    before = None  # where the Video was when the last step started
    while True:
        filed = stage("reconcile") == 0
        v = video(slug)
        if v["state"] in OVER:
            return v["state"]
        step = due(v)
        if not filed:
            stop = "a fix: reconcile.py failed, see Attention"
        elif not step:
            stop = waiting(v)
        elif place(v) == before:  # the step ran and nothing moved
            stop = "a fix: its last step did not move it, see Attention"
        else:
            before = place(v)
            stage(step)  # a failure is in Attention and leaves the Video where it was, which stops the run
            continue
        return f"waiting for {stop}" + (f" ({v['hold']})" if v["hold"] else "")


def main():
    if len(sys.argv) < 2:
        for (slug,) in connect().execute(f"SELECT slug FROM videos WHERE state NOT IN {OVER} ORDER BY updated_at DESC").fetchall():
            v = video(slug)
            print(f"{slug}: {v['state']}{f', waiting for {w}' if (w := waiting(v)) else ''}")
        return
    slug = sys.argv[1]
    if not video(slug):
        sys.exit(f"run: no Video {slug}; bin/run.py alone lists them")
    with open(STATE / "advance.lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit("run: another run is still going; try again when it ends")
        print(f"{slug}: {run(slug, lock.fileno())}")


if __name__ == "__main__":
    main()
