#!/bin/zsh
# Offline checks for the Color FX / Beat FX DSP: filter response, echo timing,
# ping-pong alternation, TRANS gate, ROLL, stability at full settings,
# bit-identical bypass, and CPU cost.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
# Everything in Audio/FX and its folders (DSP, Types), the lock they use, and the tests.
find Swiftbox/Audio/FX Tools/FXSelfTest -name '*.swift' -print0 |
    xargs -0 swiftc -O -o "$out/fxselftest" Swiftbox/Support/UnfairLock.swift
"$out/fxselftest"
rm -rf "$out"
