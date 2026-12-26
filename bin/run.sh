#!/usr/bin/env bash
# bin/run.py with the Python that has LangGraph (bin/install-langgraph.sh). Env: SV_LANGGRAPH (that Python).
set -euo pipefail
py=${SV_LANGGRAPH:-$HOME/.local/share/signalveil/langgraph/bin/python}
[ -x "$py" ] || { echo "run: no LangGraph at $py; run bin/install-langgraph.sh once" >&2; exit 1; }
exec "$py" "$(dirname "$0")/run.py" "$@"
