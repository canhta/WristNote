#!/bin/zsh
# Regenerates each synthetic dev fixture's audio.m4a from the reference transcript in
# its gold.json (`transcript`, read with jq) with macOS `say`, then applies the
# fixture's augmentation with ffmpeg (brew install ffmpeg jq), and encodes it in the
# Watch Chunk format (AAC, mono, 16 kHz, ~32 kbps).
#
# A fixture folder holds, next to gold.json:
#   cast.txt     one `Speaker=Voice` per line, with optional `|pitch=<semitones>`,
#                `|rate=<words per minute>` and `|accent=vi` (`Me` is the Wearer).
#                `accent=vi` has an English voice read the text respelled the way a
#                Vietnamese speaker tends to say it (voiced th as d, final consonants
#                dropped): an approximation of a Vietnamese accent that stays
#                intelligible. The voice Linh reading English was tried and is not:
#                it transcribes as Vietnamese noise. A Voice `piper:<model>` is read by
#                Piper (pip install piper-tts) from $PIPER_VOICES/<model>.onnx
#                (huggingface.co/rhasspy/piper-voices): macOS has one Vietnamese voice,
#                and a conversation needs voices that differ as people's do, the
#                Wearer's above all, or the app cannot tell who speaks. A cast of one speaker
#                is read in a single pass; several speakers are a conversation, each
#                transcript line spoken by its speaker's voice and placed on a timeline.
#   augment.txt  optional, one directive per line, applied in order:
#                  gap <s>                  pause between lines (default 0.7)
#                  overlap <s>              a new speaker starts this long before the
#                                           previous one finishes
#                  lead <s> | pad <s>       silence before | after the speech
#                  mix <noise> <snr-db>     mix in Fixtures/noise/<noise>.m4a (cafe,
#                                           street, traffic, bar, music) at this
#                                           loudness ratio to the speech
#                  far-mic                  a microphone a wrist's distance away:
#                                           band-limited, reverberant and quiet
#                  ambience <noise> <s> <lufs>
#                                           no speech: the noise alone, for <s> seconds
#                                           at <lufs> (needs an empty transcript)
# Fixtures built from a corpus (see ATTRIBUTION.md) have no cast.txt and are skipped.
# Usage: Eval/Fixtures/make-audio.sh   (ONLY=<fixture> for one)
set -euo pipefail
here="${0:A:h}"
cd "$here/dev"
rate=16000

seconds() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1"; }

# vietnamese_accent <text>: the text respelled as an English voice should say it.
vietnamese_accent() {
  print -r -- "$1" | perl -pe '
    s/\b([a-z]{2,}[bcdfghjklmnpqrstvwxz])[td]\b/$1/gi;
    s/\b(th)(e|is|at|ese|ose|ey|em|en|ere|an|ough|us)\b/d$2/gi;
    s/\bth/t/gi; s/th\b/t/gi;
    s/\bsh/s/gi; s/z/s/g;
  '
}

# speak <voice> <words-per-minute|""> <pitch-semitones|""> <accent|""> <text> <out.wav>
speak() {
  local voice=$1 wpm=$2 pitch=$3 accent=$4 text=$5 out=$6 raw
  [[ "$accent" == vi ]] && text="$(vietnamese_accent "$text")"
  raw="$(mktemp -t say).aiff"
  if [[ "$voice" == piper:* ]]; then
    raw="${raw%.aiff}.wav"
    print -r -- "$text" | piper -m "${PIPER_VOICES:?the folder of Piper voices}/${voice#piper:}.onnx" -f "$raw" 2>/dev/null
  elif [[ -n "$wpm" ]]; then
    say -v "$voice" -r "$wpm" -o "$raw" "$text"
  else
    say -v "$voice" -o "$raw" "$text"
  fi
  if [[ -n "$pitch" ]]; then
    local factor shifted
    factor=$(awk "BEGIN{printf \"%.5f\", 2^($pitch/12)}")
    shifted=$(awk "BEGIN{printf \"%d\", $rate*$factor}")
    ffmpeg -loglevel error -y -i "$raw" -ac 1 -ar $rate -af "asetrate=$shifted,aresample=$rate,atempo=$(awk "BEGIN{printf \"%.5f\", 1/$factor}")" "$out"
  else
    ffmpeg -loglevel error -y -i "$raw" -ac 1 -ar $rate "$out"
  fi
  rm -f "$raw"
}

# mix <in.wav> <noise> <snr-db> <out.wav>: the noise `snr` dB below the speech, by loudness.
mix() {
  local in=$1 noise=$2 snr=$3 out=$4
  ffmpeg -loglevel error -y -i "$in" -stream_loop -1 -t "$(seconds "$in")" -i "$here/noise/$noise.m4a" \
    -filter_complex "[0:a]loudnorm=I=-23:TP=-2:LRA=7[s];[1:a]loudnorm=I=-23:TP=-2:LRA=7,volume=-${snr}dB[n];[s][n]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.95[o]" \
    -map "[o]" -ac 1 -ar $rate "$out"
}

for dir in */; do
  name="${dir:t}"
  [[ -f "$name/cast.txt" ]] || continue
  [[ -n "${ONLY:-}" && "$name" != "$ONLY" ]] && continue

  typeset -A voice=() pitch=() wpm=() accent=()
  while IFS='=' read -r person spec; do
    [[ -z "$person" ]] && continue
    parts=("${(@s:|:)spec}")
    voice[$person]="${parts[1]}"
    for option in "${(@)parts[2,-1]}"; do
      case "${option%%=*}" in
        pitch) pitch[$person]="${option#*=}" ;;
        rate) wpm[$person]="${option#*=}" ;;
        accent) accent[$person]="${option#*=}" ;;
      esac
    done
  done < "$name/cast.txt"

  gap=0.7 overlap=0 lead=0 pad=0
  steps=()
  if [[ -f "$name/augment.txt" ]]; then
    while read -r directive a b c; do
      case "$directive" in
        gap) gap=$a ;;
        overlap) overlap=$a ;;
        lead) lead=$a ;;
        pad) pad=$a ;;
        ""|"#"*) ;;
        *) steps+=("$directive $a $b $c") ;;
      esac
    done < "$name/augment.txt"
  fi

  work="$(mktemp -d -t "$name")"
  speech="$work/speech.wav"
  lines=$(jq '.transcript | length' "$name/gold.json")

  if (( lines == 0 )); then
    ambience=("${(@s: :)${(M)steps:#ambience*}}")
    [[ ${#ambience} -ge 4 ]] || { echo "$name: an empty transcript needs an ambience directive" >&2; exit 1; }
    ffmpeg -loglevel error -y -stream_loop -1 -t "${ambience[3]}" -i "$here/noise/${ambience[2]}.m4a" \
      -af "loudnorm=I=${ambience[4]}:TP=-2:LRA=7" -ac 1 -ar $rate "$speech"
    steps=("${(@)steps:#ambience*}")
  elif (( ${#voice} == 1 )); then
    person="${(k)voice}"
    jq -r '[.transcript[].text] | join(" ")' "$name/gold.json" > "$work/text.txt"
    speak "${voice[$person]}" "${wpm[$person]:-}" "${pitch[$person]:-}" "${accent[$person]:-}" "$(<"$work/text.txt")" "$speech"
  else
    index=0 cursor=0 previous="" inputs=() delays=()
    while IFS=$'\t' read -r person words; do
      index=$((index + 1))
      line="$work/$index.wav"
      speak "${voice[$person]}" "${wpm[$person]:-}" "${pitch[$person]:-}" "${accent[$person]:-}" "$words" "$line"
      start=$(awk "BEGIN{s=$cursor; if (\"$previous\" != \"\" && \"$previous\" != \"$person\") s-=$overlap; if (s<0) s=0; print s}")
      cursor=$(awk "BEGIN{print $start + $(seconds "$line") + $gap}")
      previous="$person"
      inputs+=(-i "$line")
      delays+=("[$((index - 1)):a]adelay=$(awk "BEGIN{printf \"%d\", $start*1000}"):all=1[l$index]")
    done < <(jq -r '.transcript[] | "\(.speaker)\t\(.text)"' "$name/gold.json")
    labels=""
    for i in {1..$index}; do labels+="[l$i]"; done
    ffmpeg -loglevel error -y "${inputs[@]}" \
      -filter_complex "${(j:;:)delays};${labels}amix=inputs=$index:normalize=0:duration=longest,alimiter=limit=0.95[o]" \
      -map "[o]" -ac 1 -ar $rate "$speech"
  fi

  if (( lead > 0 || pad > 0 )); then
    ffmpeg -loglevel error -y -i "$speech" -af "adelay=$(awk "BEGIN{printf \"%d\", $lead*1000}"):all=1,apad=pad_dur=$pad" "$work/padded.wav"
    mv "$work/padded.wav" "$speech"
  fi

  for step in "${steps[@]}"; do
    parts=("${(@s: :)step}")
    out="$work/step.wav"
    case "${parts[1]}" in
      mix) mix "$speech" "${parts[2]}" "${parts[3]}" "$out" ;;
      far-mic)
        ffmpeg -loglevel error -y -i "$speech" \
          -af "highpass=f=180,lowpass=f=3600,aecho=0.8:0.55:45|90:0.4|0.25,volume=-20dB" -ac 1 -ar $rate "$out" ;;
      *) echo "$name: unknown directive '${parts[1]}'" >&2; exit 1 ;;
    esac
    mv "$out" "$speech"
  done

  afconvert -f m4af -d aac@16000 -c 1 -b 32000 "$speech" "$name/audio.m4a"
  echo "$name: $(afinfo "$name/audio.m4a" | grep 'estimated duration')"
  rm -rf "$work"
  unset voice pitch wpm accent
done
