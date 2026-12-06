#!/usr/bin/env bash
# Mutation check: break one guard, confirm the test fails, restore from git. Usage: mutate.sh <file> <old> <new> <test> [label]
# Restores with `git checkout`, never a backup copy ($TMPDIR differs in and out of the sandbox), so <file> must be tracked and clean.
set -uo pipefail
file=$1 old=$2 new=$3 test=$4 label=${5:-$2}
git rev-parse --git-dir >/dev/null 2>&1 || { echo "mutate: no git repo visible here (sandbox hiding .git?); run outside it"; exit 2; }
git diff --quiet -- "$file" || { echo "mutate: $file has uncommitted changes; commit first"; exit 2; }
trap 'git checkout -q -- "$file"' EXIT
python3 -c 'import sys,pathlib
p=pathlib.Path(sys.argv[1]); s=p.read_text()
if s.count(sys.argv[2])!=1: sys.exit("mutate: <old> must occur exactly once in "+sys.argv[1])
p.write_text(s.replace(sys.argv[2],sys.argv[3]))' "$file" "$old" "$new" || exit 2
if bash "$test" >/dev/null 2>&1; then echo "SURVIVED: $label"; exit 1; fi
echo "caught: $label"
