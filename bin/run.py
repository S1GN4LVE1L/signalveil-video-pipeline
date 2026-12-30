#!/usr/bin/env python3
"""run.py <slug>: takes one Video as far as it can go, stops where the Founder decides, and goes on from there when run again.
run.py alone lists the Videos and what each waits for. Run it through bin/run.sh, which has LangGraph (bin/install-langgraph.sh).

LangGraph decides only what runs next and remembers where it stopped ($SV_STATE_DIR/graph.db, one thread per slug).
opportunities.db still owns every state (ADR 0002): each decision reads it anew, so a Video moved by bin/advance.sh or by hand
is picked up where it is. Each step is the pipeline's own, run through bin/stage.sh, which retries it once and logs it; a step
takes every Video in its state, not only this one. After each step reconcile.py files the Video and reads the Founder's moves.
It holds advance.sh's lock while it runs, and so does the step it started if it is killed, so no step runs twice at once.
A step that ran without moving the Video stops the run instead of repeating. Env: see lib/svdb.py; SV_BIN (steps, tests only).
"""
import fcntl, os, pathlib, subprocess, sys
from typing import TypedDict

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "lib"))
from langgraph.checkpoint.sqlite import SqliteSaver
from langgraph.graph import END, START, StateGraph
from langgraph.types import Command, interrupt
from svdb import STATE, connect

BIN = pathlib.Path(os.environ.get("SV_BIN") or REPO / "bin")
STEPS = ("scripts", "voice", "shots", "check", "assemble", "gate2", "distribute")
NEXT = {"approved": "scripts", "scripted": "scripts", "stills_approved": "shots", "producing": "check", "checked": "assemble",
        "gate2_approved": "distribute"}
WAITS = {"proposed": "your pick", "judged": "Gate 1", "stills_pending": "Stills approval", "flagged": "you: it is Held",
         "assembled": "a fix: no step takes an assembled Video"}  # the schema allows it; assemble.py goes straight to gate2_pending
OVER = ("scheduled", "rejected", "failed")


class Unfiled(Exception):
    """reconcile.py failed twice (stage.sh's one retry)."""


class Run(TypedDict, total=False):
    slug: str
    before: str  # where the Video was when the last step started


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


def route(run):
    v = video(run["slug"])
    if v["state"] in OVER:
        return END
    return due(v) if due(v) and place(v) != run.get("before") else "wait"  # the same place: the step ran and nothing moved


def build(lock):
    def stage(step):
        return subprocess.run([str(BIN / "stage.sh"), f"{step}.py"], check=False, pass_fds=(lock,)).returncode

    def step(name):
        def node(run):
            v = video(run["slug"])
            if due(v) != name:  # killed after this step had moved the Video: it is not run again
                return {"before": ""}
            before = place(v)
            stage(name)  # a failure is in Attention and leaves the Video where it was, which stops the run
            return {"before": before}
        return node

    def files(run):
        if stage("reconcile"):  # the DB may lack the Founder's moves, so no step may run on it; run again, it starts here
            raise Unfiled
        return {}

    def wait(run):  # nothing before interrupt(): this node starts over when the run goes on
        v = video(run["slug"])
        interrupt({"for": waiting(v) or "a fix: its last step did not move it, see Attention", "why": v["hold"]})
        return {"before": ""}

    g = StateGraph(Run)
    g.add_node("files", files)
    g.add_node("wait", wait)
    for name in STEPS:
        g.add_node(name, step(name))
        g.add_edge(name, "files")
    g.add_edge(START, "files")
    g.add_edge("wait", "files")
    g.add_conditional_edges("files", route, [*STEPS, "wait", END])
    return g


def main():
    if len(sys.argv) < 2:
        for (slug,) in connect().execute(f"SELECT slug FROM videos WHERE state NOT IN {OVER} ORDER BY updated_at DESC").fetchall():
            v = video(slug)
            print(f"{slug}: {v['state']}{f', waiting for {w}' if (w := waiting(v)) else ''}")
        return
    slug = sys.argv[1]
    if not video(slug):
        sys.exit(f"run: no Video {slug}; bin/run.sh alone lists them")
    with open(STATE / "advance.lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            sys.exit("run: another run is still going; try again when it ends")
        with SqliteSaver.from_conn_string(str(STATE / "graph.db")) as saved:
            app = build(lock.fileno()).compile(checkpointer=saved)
            thread = {"configurable": {"thread_id": slug}, "recursion_limit": 60}
            at = app.get_state(thread)
            # new; stopped at a wait; or killed inside a step, which starts over
            go = {"slug": slug} if not at.next else Command(resume=True) if at.interrupts else None
            try:
                out = app.invoke(go, thread, durability="sync")
            except Unfiled:
                sys.exit("run: reconcile.py failed, so nothing more was run; see Attention, then run this again")
        for stop in out.get("__interrupt__", ()):
            print(f"{slug}: waiting for {stop.value['for']}{f' ({why})' if (why := stop.value['why']) else ''}")
        if not out.get("__interrupt__"):
            print(f"{slug}: {video(slug)['state']}")


if __name__ == "__main__":
    main()
