#!/bin/bash
# Every check. None of them shows a window or takes focus.
cd "$(dirname "$0")/.." || exit 1
FAILED=0
LOGS=$(mktemp -d)
# The engine has its own build folder, so its checks run beside the app's.
( Scripts/engine.sh test > "$LOGS/engine" 2>&1 && { ! command -v ffmpeg > /dev/null || Scripts/verify-audio.sh > "$LOGS/audio" 2>&1; } ) & ENGINE=$!
Scripts/build.sh TuneTag test || FAILED=1
Scripts/window-checks.sh > "$LOGS/window" 2>&1 || FAILED=1
wait $ENGINE || FAILED=1
grep -hE "✘|Test run with|FAIL|indow checks" "$LOGS"/engine "$LOGS"/window | sort -u
if command -v ffmpeg > /dev/null; then echo "Audio unchanged after saving:"; tail -14 "$LOGS/audio"; else echo "Audio check skipped: ffmpeg isn't installed"; fi
[ $FAILED -eq 0 ] && echo "All checks passed" || echo "Something failed, logs: $LOGS"
exit $FAILED
