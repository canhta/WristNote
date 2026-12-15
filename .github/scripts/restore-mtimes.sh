#!/usr/bin/env bash
# Sets every tracked file's modification time to the commit that last changed it,
# so build tools reusing a cached build see unchanged files as unchanged.
# Needs the full history (actions/checkout with fetch-depth: 0).
set -eu
git -c core.quotepath=off log --format='%ct' --name-only --no-renames HEAD | awk '
  /^[0-9]+$/ { ts = $0; next }
  NF && !seen[$0]++ { print ts "\t" $0 }
' | while IFS=$'\t' read -r ts path; do
  [ -e "$path" ] && touch -t "$(date -r "$ts" +%Y%m%d%H%M.%S)" "$path"
done
exit 0
