#!/usr/bin/env bash
# Installs LangGraph, which only bin/run.py uses, into a uv venv; safe to re-run. Needs uv.
set -euo pipefail
d=${1:-$HOME/.local/share/signalveil/langgraph}
[ -x "$d/bin/python" ] || uv venv -q -p 3.12 "$d"
VIRTUAL_ENV=$d uv pip install -q langgraph==1.3.6 langgraph-checkpoint-sqlite==3.2.0
"$d/bin/python" -c "import langgraph.graph, langgraph.checkpoint.sqlite"
echo "install-langgraph: $d/bin/python works"
