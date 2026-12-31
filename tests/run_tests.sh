#!/bin/sh
# Compiles and runs SpiraZip pure-logic unit tests with a Linux Swift toolchain.
#
# Usage: tests/run_tests.sh [swiftc]
#   swiftc defaults to $SWIFTC, then `swiftc` on PATH.
#
# On this workspace a Linux Swift 6.0.3 toolchain with no glibc-dev headers lives at
# /workspace/.tools; pass its wrapper script as the first argument.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SWIFTC="${1:-${SWIFTC:-swiftc}}"
OUT_DIR="${TMPDIR:-/tmp}/spirazip-tests-$$"
mkdir -p "$OUT_DIR"

# Generate a small ZIP fixture (stored + deflated + folder entry) with Python.
FIXTURE="$OUT_DIR/fixture.zip"
python3 - "$FIXTURE" <<'PY'
import sys, zipfile
path = sys.argv[1]
with zipfile.ZipFile(path, "w") as z:
    z.writestr("hello.txt", b"hello world", compress_type=zipfile.ZIP_STORED)
    z.writestr("folder/", b"", compress_type=zipfile.ZIP_STORED)
    z.writestr("folder/data.bin", bytes((i * 7) % 251 for i in range(4096)), compress_type=zipfile.ZIP_DEFLATED)
    print("fixture:", path)
PY

# Compile Core (pure Swift, no UIKit/SwiftUI) together with the test main.
# shellcheck disable=SC2086
"$SWIFTC" \
  "$ROOT"/Core/*.swift \
  "$ROOT"/tests/main.swift \
  -o "$OUT_DIR/SpiraZipCoreTests"

"$OUT_DIR/SpiraZipCoreTests" "$FIXTURE"
