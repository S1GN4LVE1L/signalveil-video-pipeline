#!/usr/bin/env bash
# One real-length Short under the real config (35-50 s): a 36 s Voiceover rendered by Remotion is 1080x1920, H.264/AAC,
# -14 ±1 LUFS and 37.5 s (the 1.5 s bumper + the Voiceover), and waits at Gate 2. The logic is tested in assemble_test.sh.
source "$(dirname "$0")/assemble_fixture.sh"
video real 36 "$narration $narration $narration"
run
[ "$(state real)" = gate2_pending ] || fail "real-length Short not at Gate 2: $(state real) $(hold real)"
[ "$(sql "SELECT renderer FROM assemblies WHERE slug = 'real'")" = remotion ] || fail "not rendered by Remotion: $(cat "$t/err")"
expect_final real 37.5
echo "assemble_full_test: ok"
