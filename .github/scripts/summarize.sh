#!/usr/bin/env bash
# Appends the outcome of a build or test log to the job summary.
# Usage: summarize.sh <title> <log file>
set -u
title="$1"
log="$2"
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
[ -f "$log" ] || exit 0
plain="$(sed -E $'s/\x1b\\[[0-9;]*m//g' "$log")"

{
  echo "### $title"
  echo
  results="$(grep -E 'Test run with [0-9]+ tests?|Executed [0-9]+ tests?|^\*\* BUILD |Build complete!' <<<"$plain" | awk '!seen[$0]++' | tail -n 12)"
  if [ -n "$results" ]; then
    echo '```'
    echo "$results"
    echo '```'
  else
    echo "No result lines in the log."
  fi
  failures="$(grep -E '^✘ |: error: ' <<<"$plain" | awk '!seen[$0]++' | head -n 40)"
  if [ -n "$failures" ]; then
    echo
    echo "**Failures**"
    echo '```'
    echo "$failures"
    echo '```'
  fi
  echo
} >>"$summary"
