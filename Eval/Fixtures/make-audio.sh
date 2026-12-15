#!/bin/zsh
# Regenerates each synthetic dev fixture's audio.m4a from the reference transcript in
# its gold.json (`transcript`, read with jq) with macOS `say`, in the Watch Chunk
# format (AAC, mono, 16 kHz, ~32 kbps).
# A fixture with a cast.txt (`Name=say voice` per line) is a conversation: each
# transcript line is spoken by its speaker's voice, with a short pause between
# lines, joined with ffmpeg (brew install ffmpeg).
# Usage: Eval/Fixtures/make-audio.sh   (ONLY=<fixture> for one)
set -euo pipefail
cd "${0:A:h}/dev"

typeset -A voices=(
  memo-deck-for-lan "Eddy (English (US))"
  memo-errands "Flo (English (US))"
  memo-mixed-vi-en "Linh"
)

encode() {
  afconvert -f m4af -d aac@16000 -c 1 -b 32000 "$1" "$2/audio.m4a"
  echo "$2: $(afinfo "$2/audio.m4a" | grep 'estimated duration')"
}

for name voice in ${(kv)voices}; do
  [[ -n "${ONLY:-}" && "$name" != "$ONLY" ]] && continue
  aiff="$(mktemp -t "$name").aiff"
  jq -r '[.transcript[].text] | join(" ")' "$name/gold.json" | say -v "$voice" -f - -o "$aiff"
  encode "$aiff" "$name"
  rm -f "$aiff"
done

for cast in */cast.txt; do
  [[ -n "${ONLY:-}" && "${cast:h}" != "$ONLY" ]] && continue
  name="${cast:h}"
  typeset -A speaker=()
  while IFS='=' read -r person voice; do
    [[ -n "$person" ]] && speaker[$person]="$voice"
  done < "$cast"
  work="$(mktemp -d -t "$name")"
  index=0
  while IFS=$'\t' read -r person words; do
    index=$((index + 1))
    say -v "${speaker[$person]}" -o "$work/$index.aiff" "$words [[slnc 700]]"
    echo "file '$work/$index.aiff'" >> "$work/list.txt"
  done < <(jq -r '.transcript[] | "\(.speaker)\t\(.text)"' "$name/gold.json")
  ffmpeg -loglevel error -f concat -safe 0 -i "$work/list.txt" -ac 1 -ar 16000 "$work/all.aiff"
  encode "$work/all.aiff" "$name"
  rm -rf "$work"
  unset speaker
done
