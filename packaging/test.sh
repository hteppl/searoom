#!/bin/bash
# Runs the tests. Without Xcode the testing framework sits where `swift test` does not look for it.
set -euo pipefail
cd "$(dirname "$0")/.."

tools=$(xcode-select -p)
flags=()
if [[ "$tools" == */CommandLineTools ]]; then
  frameworks="$tools/Library/Developer/Frameworks"
  flags=(-Xswiftc -F -Xswiftc "$frameworks" -Xswiftc -plugin-path -Xswiftc "$tools/usr/lib/swift/host/plugins/testing"
    -Xlinker -F -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$tools/Library/Developer/usr/lib")
fi
exec swift test ${flags[@]+"${flags[@]}"} "$@"
