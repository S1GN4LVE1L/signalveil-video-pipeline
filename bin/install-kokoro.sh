#!/usr/bin/env bash
# Installs the Kokoro CLI that bin/voice.py runs (its default SV_KOKORO) into a uv venv; safe to re-run.
# Needs uv and espeak-ng (pacman -S espeak-ng). en_core_web_sm is installed here because Kokoro's phonemizer
# otherwise tries to download it with uv at runtime, which fails outside an activated venv.
set -euo pipefail
d=${1:-$HOME/.local/share/signalveil/kokoro}
command -v espeak-ng >/dev/null || { echo "install-kokoro: espeak-ng missing (sudo pacman -S espeak-ng)" >&2; exit 1; }
[ -x "$d/bin/python" ] || uv venv -q -p 3.12 "$d"
VIRTUAL_ENV=$d uv pip install -q kokoro==0.9.4 soundfile \
  "en_core_web_sm @ https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl"
"$d/bin/kokoro" -m af_heart -t "Kokoro is ready." -o "$d/check.wav" 2>/dev/null && rm "$d/check.wav"
echo "install-kokoro: $d/bin/kokoro works"
