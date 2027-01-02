#!/usr/bin/env python3
"""A news summary from a chat (Grok or any other) -> today's entries (lib/entries.py), for bin/feed-opportunities.sh to score.
Run prompts/chat-news.md in the chat, copy its whole reply, then: bin/chat-news.py reply.txt  (or paste it on stdin).
Only the links are used, never the chat's own words. Calls no model. Env: see lib/svdb.py."""
import json, pathlib, re, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from entries import add, one_line

MAX_STORIES = 12


def stories(text):
    if m := re.search(r"```(?:json)?\s*\n(.*?)\n\s*```", text, re.S):
        text = m.group(1)
    try:
        found = json.loads(text)
    except ValueError:
        sys.exit("chat-news: the reply is not a JSON array; run prompts/chat-news.md in the chat and copy its whole reply")
    if not isinstance(found, list):
        sys.exit("chat-news: the reply is not a JSON array")
    return [(one_line(str(s.get("title", "untitled")))[:90], s["urls"])
            for s in found if isinstance(s, dict) and isinstance(s.get("urls"), list)][:MAX_STORIES]


def main():
    text = pathlib.Path(sys.argv[1]).read_text() if len(sys.argv) > 1 else sys.stdin.read()
    add("Chat news", stories(text), lambda msg: print(f"chat-news: {msg}", file=sys.stderr))


if __name__ == "__main__":
    main()
