#!/bin/zsh
# Counts the dev fixtures by their place in the taxonomy (ADR-0009) and checks the cover the
# ticket asks for: every kind (memo, meeting, lecture) at every language mix (en, accent, vi,
# mixed), every condition at least once, and at least 40 fixtures. Exits 1 on a gap.
# Usage: Eval/Fixtures/coverage.sh   (needs jq)
set -euo pipefail
cd "${0:A:h}/dev"

report="$(jq -s -r '
  . as $all
  | ["memo", "meeting", "lecture"] as $kinds
  | ["en", "accent", "vi", "mixed"] as $languages
  | ["clean", "noise", "far-mic", "overlap", "fast", "long", "silence", "music", "injection", "diacritics"] as $conditions
  | "\($all | length) fixtures, \($all | map(select(.reviewed | not)) | length) unreviewed\n",
    "kind x language mix (all conditions)",
    ("            " + ($languages | map((. + "      ")[0:7]) | join(""))),
    ($kinds[] as $k
      | (($k + "          ")[0:12]) + ($languages | map(. as $l | ([$all[] | select(.mode == $k and .language == $l)] | length | tostring | (. + "      ")[0:7])) | join(""))),
    "\nkind x condition",
    ("            " + ($conditions | map((. + "           ")[0:11]) | join(""))),
    ($kinds[] as $k
      | (($k + "          ")[0:12]) + ($conditions | map(. as $c | ([$all[] | select(.mode == $k and .condition == $c)] | length | tostring | (. + "           ")[0:11])) | join(""))),
    "\nlanguage mix x condition",
    ("            " + ($conditions | map((. + "           ")[0:11]) | join(""))),
    ($languages[] as $l
      | (($l + "          ")[0:12]) + ($conditions | map(. as $c | ([$all[] | select(.language == $l and .condition == $c)] | length | tostring | (. + "           ")[0:11])) | join(""))),
    "",
    ([$kinds[] as $k | $languages[] as $l | select([$all[] | select(.mode == $k and .language == $l)] | length == 0) | "MISSING \($k) x \($l)"][]),
    ([$conditions[] as $c | select([$all[] | select(.condition == $c)] | length == 0) | "MISSING condition \($c)"][]),
    (if ($all | length) < 40 then "MISSING: fewer than 40 fixtures" else empty end)
' */gold.json)"
print -r -- "$report"
[[ "$report" != *MISSING* ]]
