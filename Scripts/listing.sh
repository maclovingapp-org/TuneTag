#!/bin/bash
# Renders the macloving.app screenshots into a folder, offscreen.  Scripts/listing.sh <output folder>
# Needs ffmpeg, to make songs of normal length for the demo library.
cd "$(dirname "$0")/.." || exit 1
[ -n "$1" ] || { echo "usage: Scripts/listing.sh <output folder>"; exit 2; }
SAMPLES=$(mktemp -d)
trap 'rm -rf "$SAMPLES"' EXIT
song() { ffmpeg -v error -f lavfi -i "sine=frequency=$2:sample_rate=44100:duration=$3,tremolo=f=0.5,aformat=channel_layouts=stereo" "${@:4}" "$SAMPLES/$1" & }
I=1; for s in 221 198 254 187 236 302; do song "silence-44-s-$I.flac" $((200 + I * 30)) $s -sample_fmt s16; I=$((I + 1)); done
I=1; for s in 243 215 276 331; do song "xing-$I.mp3" $((200 + I * 30)) $s -b:a 320k; I=$((I + 1)); done
I=1; for s in 204 262 193 288 341; do song "has-tags-$I.m4a" $((200 + I * 30)) $s -b:a 256k; I=$((I + 1)); done
wait
cp "$SAMPLES/xing-1.mp3" "$SAMPLES/xing.mp3"; cp "$SAMPLES/has-tags-1.m4a" "$SAMPLES/has-tags.m4a"; cp "$SAMPLES/silence-44-s-1.flac" "$SAMPLES/silence-44-s.flac"
Scripts/build.sh Screens || exit 1
DD="${TUNETAG_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/TuneTag-local}"
"$DD/Build/Products/Debug/Screens" "$SAMPLES" App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512.png "$1" listing
