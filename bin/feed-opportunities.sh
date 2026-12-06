#!/usr/bin/env bash
# Daily Opportunities from the Digest (plan Phase 1); runs after the Digest. Env: see bin/opportunities.py.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
. "$repo/lib/secrets.sh"
sv_secrets_check
exec "$repo/bin/opportunities.py"
