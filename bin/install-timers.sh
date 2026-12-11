#!/usr/bin/env bash
# Installs the systemd user timers (issue #12; plans/issue-12-schedule.md): the units in systemd/, with this repo's path,
# go to ${XDG_CONFIG_HOME:-~/.config}/systemd/user; then the three timers are enabled and listed.
# --list: prints the units it would install and the timers' schedules; installs nothing.
# The services read VAULT, SV_* and PATH from ~/.config/signalveil-pipeline.env when it exists (KEY=value lines, no ~ or $HOME):
# not in ~/.config/signalveil/, where every file must be a mode-600 credential (lib/secrets.sh).
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
dest=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
if [ "${1:-}" = --list ]; then
  for u in "$repo"/systemd/sv-*; do
    echo "$dest/${u##*/}"
    sed -n 's/^OnCalendar=/  &/p' "$u"
  done
  exit
fi
mkdir -p "$dest"
for u in "$repo"/systemd/sv-*; do sed "s|@REPO@|$repo|g" "$u" > "$dest/${u##*/}"; done
systemctl --user daemon-reload
systemctl --user enable --now sv-opportunities.timer sv-advance.timer sv-nightly.timer
systemctl --user list-timers 'sv-*'
