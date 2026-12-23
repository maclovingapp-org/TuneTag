#!/bin/bash
# Builds a scheme and prints only errors and the app's own warnings.  Scripts/build.sh [scheme] [action]
cd "$(dirname "$0")/.." || exit 1
[ -d TuneTag.xcodeproj ] || xcodegen generate --quiet
DD="${TUNETAG_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/TuneTag-local}"
LOG=$(mktemp)
xcodebuild -project TuneTag.xcodeproj -scheme "${1:-TuneTag}" -configuration "${TUNETAG_CONFIGURATION:-Debug}" -derivedDataPath "$DD" \
  -destination 'platform=macOS,arch=arm64' "${2:-build}" > "$LOG" 2>&1
STATUS=$?
grep -E "^/.*(error:)|/.*TuneTag/(App|Tools|Tests|Engine/Sources/TuneTagCore)/.*warning:|^error:|Test Case.*failed|✘|Test run with|Executed .* tests|recorded an issue" "$LOG" | grep -vE "Executed 0 tests|\[Connection\]" | sort -u | head -60
[ $STATUS -eq 0 ] && echo "ok" || echo "failed, full log: $LOG"
exit $STATUS
