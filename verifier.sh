#!/bin/bash
# Verifie que le code Swift de l'installeur compile, sans rien installer.
set -euo pipefail
cd "$(dirname "$0")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
bash -n installer-mydock.sh
sed "1,/<<'SWIFT'/d;/^SWIFT\$/,\$d" installer-mydock.sh > "$TMP/MyDock.swift"
xcrun swiftc -typecheck -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" "$TMP/MyDock.swift"
echo "OK : $(wc -l < "$TMP/MyDock.swift" | tr -d ' ') lignes, $(grep -m1 '^VERSION=' installer-mydock.sh)"
