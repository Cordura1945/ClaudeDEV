#!/bin/sh
# Logic tests, on macOS or Linux with Swift. With a clean Foundry checkout as argument the overlay is checked too.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
src="$here/Overlay/ClaudeDEV"
swiftc "$src/CCProtocol.swift" "$src/CCMarkdownParser.swift" "$src/DiffEngine.swift" "$src/CCCrash.swift" "$here/tests/main.swift" -o "$out/tests"
"$out/tests"
if [ -n "$1" ]; then python3 "$here/tests/test_overlay.py" "$1"; fi
