#!/bin/bash
# Builds and runs both checks side by side: live lyrics lookup, and beat tracking on known tempos.
cd "$(dirname "$0")"; mkdir -p build
(swiftc -swift-version 5 -target arm64-apple-macos15 Sources/Lyrics.swift Tests/main.swift -o build/test && build/test) & a=$!
(swiftc -O -swift-version 5 -target arm64-apple-macos15 Sources/Beat.swift Tests/Beat/main.swift -o build/beat && build/beat) & b=$!
(swiftc -O -swift-version 5 -target arm64-apple-macos15 Sources/Shaders.swift Sources/Director.swift Tests/Director/main.swift -o build/director && build/director) & c=$!
wait $c; z=$?; wait $a; x=$?; wait $b; y=$?; exit $((x | y | z))
