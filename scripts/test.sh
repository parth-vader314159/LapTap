#!/bin/sh
# Builds and runs the test suite. Works with Xcode or with only the Command Line Tools installed.
set -eu
cd "$(dirname "$0")/.."
if [ -d /Applications/Xcode.app ]; then exec swift test "$@"; fi
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
swift build --build-tests
mkdir -p .build/testrunner
if [ ! -x .build/testrunner/run ] || [ scripts/testrunner/main.swift -nt .build/testrunner/run ]; then
  swiftc -parse-as-library -O -F "$FW" -Xlinker -rpath -Xlinker "$FW" \
    -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib \
    scripts/testrunner/main.swift -o .build/testrunner/run 2>/dev/null || \
  swiftc -F "$FW" -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib \
    scripts/testrunner/main.swift -o .build/testrunner/run
fi
exec .build/testrunner/run "$PWD/.build/debug/LidSensePackageTests.xctest/Contents/MacOS/LidSensePackageTests" "$@"
