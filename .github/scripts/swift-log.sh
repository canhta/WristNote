#!/usr/bin/env bash
# Filters swift build and swift test output on stdin: strips colour, and turns each
# Swift Testing issue into an annotation. Swift Testing prints only a file's base
# name, so the annotation gets the repository path of the one Swift file with it.
set -eu
files="$(mktemp)"
trap 'rm -f "$files"' EXIT
git ls-files '*.swift' >"$files"

sed -E $'s/\x1b\\[[0-9;]*m//g' | awk -v list="$files" '
  BEGIN {
    while ((getline p < list) > 0) {
      n = split(p, a, "/")
      count[a[n]]++
      path[a[n]] = p
    }
  }
  { print; fflush() }
  index($0, "✘ Test ") == 1 && (i = index($0, " recorded an issue at ")) {
    rest = substr($0, i + length(" recorded an issue at "))
    split(rest, f, ":")
    msg = substr(rest, length(f[1] ":" f[2] ":" f[3] ": ") + 1)
    gsub(/%/, "%25", msg)
    where = (count[f[1]] == 1) ? "file=" path[f[1]] "," : ""
    print "::error " where "line=" f[2] ",col=" f[3] "::" msg
    fflush()
  }
'
