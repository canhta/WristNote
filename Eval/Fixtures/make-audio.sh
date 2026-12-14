#!/bin/zsh
# Regenerates each synthetic fixture's audio.m4a from its script.txt with macOS
# `say`, in the Watch Chunk format (AAC, mono, 16 kHz, ~32 kbps).
# Usage: Eval/Fixtures/make-audio.sh
set -euo pipefail
cd "${0:A:h}"

typeset -A voices=(
  memo-deck-for-lan "Eddy (English (US))"
  memo-errands "Flo (English (US))"
  memo-mixed-vi-en "Linh"
)

for name voice in ${(kv)voices}; do
  aiff="$(mktemp -t "$name").aiff"
  say -v "$voice" -f "$name/script.txt" -o "$aiff"
  afconvert -f m4af -d aac@16000 -c 1 -b 32000 "$aiff" "$name/audio.m4a"
  rm -f "$aiff"
  echo "$name: $(afinfo "$name/audio.m4a" | grep 'estimated duration')"
done
