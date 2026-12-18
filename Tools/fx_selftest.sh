#!/bin/zsh
# Offline checks for the Color FX / Beat FX DSP: filter response, echo timing,
# ping-pong alternation, TRANS gate, ROLL, stability at full settings,
# bit-identical bypass, and CPU cost.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
swiftc -O -o "$out/fxselftest" Tools/FXSelfTest/main.swift Swiftbox/Audio/FX/*.swift
"$out/fxselftest"
rm -rf "$out"
