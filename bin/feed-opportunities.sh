#!/usr/bin/env bash
# Daily Opportunities from the Digest (plan Phase 1); runs after the Digest. Env: see bin/opportunities.py.
# Credential files are checked first, before the competitor watch's API calls or any model call.
set -euo pipefail
bin=$(cd "$(dirname "$0")" && pwd)
. "$bin/../lib/secrets.sh"
sv_secrets_check
"$bin/competitors.py" || echo "feed-opportunities: competitor watch failed; scoring without it" >&2
exec "$bin/opportunities.py"
