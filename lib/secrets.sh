# Sourced by workers. One credential per file in $SV_CONFIG_DIR, mode 600; each worker reads only its own.
SV_CONFIG_DIR=${SV_CONFIG_DIR:-$HOME/.config/signalveil}

# Fails and names every file in the config dir that group or other can read or write.
sv_secrets_check() {
  local bad
  bad=$(find "$SV_CONFIG_DIR" -maxdepth 1 -type f -perm /077 2>/dev/null) || true
  [ -z "$bad" ] && return 0
  echo "refusing to start: group/other can access these credential files (chmod 600 them):" >&2
  printf '%s\n' "$bad" | sed 's/^/  /' >&2
  return 1
}

# Prints one credential: sv_secret <name>.
sv_secret() {
  sv_secrets_check || return 1
  local f=$SV_CONFIG_DIR/$1
  [ -r "$f" ] || { echo "credential $f missing" >&2; return 1; }
  cat "$f"
}
