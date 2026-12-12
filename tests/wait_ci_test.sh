#!/usr/bin/env bash
# bin/wait-ci.sh: waits for the CI run of one commit (never the latest run listed) and exits with its result.
# gh is a fake on PATH; its answers come from files in $t.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export PATH=$t/bin:$PATH SV_WAIT_CI_POLL=0 SV_WAIT_CI_TRIES=3
mkdir -p "$t/bin"
cat > "$t/bin/gh" <<EOF
#!/bin/sh
echo "\$*" >> "$t/calls"
case "\$1 \$2" in
  "run list") n=\$(grep -c '^run list' "$t/calls"); [ "\$n" -ge "\$(cat "$t/appears_after")" ] && cat "$t/runs" ;;
  "run watch") exit \$(cat "$t/watch_exit") ;;
esac
EOF
chmod +x "$t/bin/gh"
sha=0123456789abcdef0123456789abcdef01234567

# --- The run for that commit is watched, and its result is the exit code
echo 2 > "$t/appears_after"; echo 4242 > "$t/runs"; echo 0 > "$t/watch_exit"
"$repo/bin/wait-ci.sh" $sha > /dev/null || fail "a green run did not exit 0"
grep -q -- "run list --commit $sha" "$t/calls" || fail "runs not listed by --commit"
grep -qx -- "run watch 4242 --exit-status" "$t/calls" || fail "the commit's run not watched with --exit-status"
[ "$(grep -c '^run list' "$t/calls")" = 2 ] || fail "did not retry until the run appeared"

# --- A red run fails
: > "$t/calls"; echo 1 > "$t/appears_after"; echo 1 > "$t/watch_exit"
if "$repo/bin/wait-ci.sh" $sha > /dev/null 2>&1; then fail "a red run exited 0"; fi

# --- No run for the commit: gives up after SV_WAIT_CI_TRIES, without watching anything
: > "$t/calls"; echo 99 > "$t/appears_after"
if "$repo/bin/wait-ci.sh" $sha > /dev/null 2>&1; then fail "no run exited 0"; fi
[ "$(grep -c '^run list' "$t/calls")" = 3 ] || fail "did not stop after SV_WAIT_CI_TRIES"
grep -q '^run watch' "$t/calls" && fail "watched a run that does not exist"

# --- Usage
"$repo/bin/wait-ci.sh" > /dev/null 2>&1 && fail "no sha accepted"
echo "wait_ci_test: ok"
