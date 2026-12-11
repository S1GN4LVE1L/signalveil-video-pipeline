#!/usr/bin/env bash
# Installs faster-whisper into a uv venv: the python bin/check.py runs lib/fw_words.py with (its default SV_FASTER_WHISPER); safe to re-run.
# Needs uv. The model (about 1.5 GB) downloads on first use, not here.
set -euo pipefail
d=${1:-$HOME/.local/share/signalveil/faster-whisper}
[ -x "$d/bin/python" ] || uv venv -q -p 3.12 "$d"
# av<16: faster-whisper 1.2.1 calls av.open(..., metadata_errors=...), which PyAV 16 removed.
VIRTUAL_ENV=$d uv pip install -q faster-whisper==1.2.1 "av<16"
"$d/bin/python" -c "import faster_whisper, av; assert int(av.__version__.split('.')[0]) < 16"
echo "install-faster-whisper: $d/bin/python has faster-whisper 1.2.1"
