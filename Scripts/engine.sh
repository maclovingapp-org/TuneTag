#!/bin/zsh
# Builds or tests the engine package without opening anything: Scripts/engine.sh build|test [args]
set -o pipefail
cd "${0:a:h}/../Engine"
swift "$@" 2>&1 | sed $'s/\x1b\\[[0-9;]*m//g' | awk '/error:|warning: (var|unused|imm|cap)|TagBridge.mm.*warning|✘|issue|Test run|Build (complete|failed)|failed|Fatal|crash/ {print substr($0,1,400)}' | sort -u | tail -60
