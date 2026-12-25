#!/bin/bash
# A Swift program that is built again and run again in one launch must not take the app down.
# run.sh FOUNDRY: a checkout with the overlay applied, on an Apple silicon Mac.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); foundry=$(cd "$1" && pwd)
cp "$here/test_rebuild.c" "$foundry/tests/test_tl_throw.c" # built by Foundry's own rule
make -C "$foundry" build/test_tl_throw > /dev/null
out=$(cd "$(mktemp -d)" && pwd -P)
for n in 1 2 3 4 5 6; do
  { # every build has other types in other places
    echo "import Foundation"
    for i in $(seq $((n * 7 % 5 * 6 + 1))); do echo "protocol P$i { var v$i: Int { get } }; struct A${n}x$i: P$i, Codable, Hashable { var v$i = $i; var s = [\"$n\"] }; enum E${n}x$i: String, Codable, CaseIterable { case a, b$i }"; done
    echo "struct Result$n: Codable, Equatable { var name: String; var list: [Int: A${n}x1]; var kind: E${n}x1; var more: [String: [Double]]? }"
    echo "let r = Result$n(name: \"x\", list: [1: A${n}x1()], kind: .a, more: [\"k\": [1.5]])"
    echo "let back = try! JSONDecoder().decode(Result$n.self, from: JSONEncoder().encode(r))"
    # write, not print: in the app print goes through a part of Foundry this test does without
    echo "let said = (back == r && (r as Any) is any Codable && !(r as Any is any P1) ? \"build $n ok\" : \"build $n WRONG\") + \"\\n\""
    echo "write(1, said, said.utf8.count)"
  } > "$out/main.swift"
  swiftc -O -target arm64-apple-macos13 "$out/main.swift" -o "$out/build$n"
done
"$foundry/build/test_tl_throw" "$foundry/build/tl-exit3" "$out/Program" "$out"/build[1-6]
