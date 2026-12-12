#!/usr/bin/env bash
# Waits for the CI run of one commit and exits with its result. Usage: wait-ci.sh <sha>
# Watches the run for that commit, never the latest run listed. A run takes a few seconds to appear after a push,
# so the list is retried: SV_WAIT_CI_TRIES times (default 30), SV_WAIT_CI_POLL seconds apart (default 10).
set -euo pipefail
sha=${1:?usage: wait-ci.sh <sha>}
for _ in $(seq "${SV_WAIT_CI_TRIES:-30}"); do
  id=$(gh run list --commit "$sha" --limit 1 --json databaseId -q '.[0].databaseId // empty' || true)  # a failed list (network) is retried too
  [ -z "$id" ] || exec gh run watch "$id" --exit-status
  sleep "${SV_WAIT_CI_POLL:-10}"
done
echo "wait-ci: no run for $sha" >&2
exit 1
