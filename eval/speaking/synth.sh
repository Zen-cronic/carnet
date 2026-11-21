#!/bin/sh
# Synthesises eval/speaking/questions.json with macOS `say` into 16 kHz 16-bit mono WAV files
# (eval/prereg/speaking-2026-11-21.md). Usage: sh eval/speaking/synth.sh
set -eu
cd "$(dirname "$0")"
for pair in "Amélie:amelie" "Thomas:thomas"; do
  voice="${pair%%:*}"
  dir="audio/${pair##*:}"
  mkdir -p "$dir"
  node -e 'for (const q of require("./questions.json").questions) console.log(q.id + "\t" + q.text)' |
    while IFS="$(printf '\t')" read -r id text; do
      say -v "$voice" --file-format=WAVE --data-format=LEI16@16000 -o "$dir/$id.wav" "$text"
    done
done
ls audio/*
