#!/bin/zsh
# Makes real audio files with ffmpeg, tags them with the engine, and checks that the decoded audio is identical and
# that ffprobe sees the new tags. Needs ffmpeg. Usage: Scripts/verify-audio.sh
set -e
root="${0:a:h}/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/tunetag-audio.XXXXXX")
trap 'rm -rf "$work"' EXIT
src=(-v error -f lavfi -i "sine=frequency=440:duration=3" -ac 2)
ffmpeg $src "$work/a.mp3"; ffmpeg $src "$work/a.m4a"; ffmpeg $src -c:a alac "$work/alac.m4a"; ffmpeg $src "$work/a.flac"
ffmpeg $src -c:a libopus "$work/a.opus"; ffmpeg $src "$work/a.wav"; ffmpeg $src "$work/a.aiff"; ffmpeg $src -c:a wavpack "$work/a.wv"
ffmpeg $src -c:a tta "$work/a.tta"; ffmpeg $src -c:a wmav2 "$work/a.wma"; ffmpeg $src -c:a flac "$work/a.mka"
ffmpeg $src -c:a libvorbis "$work/a.ogg" 2>/dev/null || ffmpeg $src -c:a vorbis -strict -2 "$work/a.ogg"
# In fragments, as streams are saved: each one keeps the position of its own audio.
ffmpeg $src -movflags +frag_keyframe+empty_moov -frag_duration 500000 "$work/fragments.m4a"
sum() { ffmpeg -v error -i "$1" -map 0:a -f md5 - ; }
typeset -A before
for f in "$work"/*; do before[$f]=$(sum "$f"); done
cd "$root/Engine"
TUNETAG_SAMPLES="$work" swift test ${TUNETAG_SCRATCH:+--scratch-path} ${TUNETAG_SCRATCH:+"$TUNETAG_SCRATCH"} --filter tagRealFiles 2>&1 | grep -E "issue|Test run with"
bad=0
for f in "$work"/*; do
  title=$(ffprobe -v error -show_entries format_tags:stream_tags "$f" | grep -i "title=Ünïcode title" | head -1)
  if [[ "$before[$f]" == "$(sum "$f")" && -n "$title" ]]; then echo "ok   ${f:t}"; else echo "FAIL ${f:t} (${title:-no title})"; bad=1; fi
done
exit $bad
