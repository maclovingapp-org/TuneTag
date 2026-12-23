#!/bin/bash
# Renders every screen in light and dark without showing a window.  Scripts/screens.sh <output folder> [name prefixes, comma separated]
cd "$(dirname "$0")/.." || exit 1
DD="${TUNETAG_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/TuneTag-local}"
Scripts/build.sh Screens || exit 1
render() {
  "$DD/Build/Products/Debug/Screens" Engine/Tests/TuneTagCoreTests/Fixtures App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512.png "$@"
}
if [ "$1" = "--check" ] || [ -n "$2" ]; then render "$@"; exit; fi
# Groups of screens don't depend on each other, so they render side by side.
for group in 0 1 2 3,4; do render "$1" "$group" & done
wait
