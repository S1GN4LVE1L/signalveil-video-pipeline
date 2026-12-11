#!/usr/bin/env bash
# Builds whisper.cpp's whisper-cli and fetches the model bin/check.py uses by default (SV_WHISPER, SV_WHISPER_MODEL);
# safe to re-run. Needs git, cmake and a C++ compiler. The model is about 550 MB.
set -euo pipefail
d=${1:-$HOME/.local/share/signalveil/whisper}
tag=v1.9.6 model=ggml-large-v3-turbo-q5_0.bin
mkdir -p "$d"
[ -d "$d/src" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" https://github.com/ggml-org/whisper.cpp "$d/src"
cmake -S "$d/src" -B "$d/build" -DCMAKE_BUILD_TYPE=Release -DWHISPER_BUILD_TESTS=OFF >/dev/null
cmake --build "$d/build" -j"$(nproc)" --target whisper-cli >/dev/null
[ -s "$d/$model" ] || curl -sSfL -o "$d/$model.part" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$model" \
  && mv "$d/$model.part" "$d/$model" 2>/dev/null || true
[ -s "$d/$model" ] || { echo "install-whisper: model download failed" >&2; exit 1; }
"$d/build/bin/whisper-cli" --help 2>&1 | grep -q -- --output-json-full || { echo "install-whisper: whisper-cli lacks -ojf" >&2; exit 1; }
echo "install-whisper: $d/build/bin/whisper-cli and $d/$model ready"
