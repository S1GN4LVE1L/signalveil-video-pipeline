#!/usr/bin/env bash
# Daily Opportunities from the Digest (plan Phase 1); runs after the Digest. Env: see bin/opportunities.py.
# Credential file modes are checked by bin/sv-claude before the model call, which comes first.
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd)/opportunities.py"
