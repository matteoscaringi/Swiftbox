#!/bin/zsh
# Downloads the HT-Demucs Core ML model used for stems into Swiftbox/Resources.
# It's too large for git, so it lives on the "models-htdemucs-1" GitHub release.
# Alternatively, rebuild it yourself with Tools/convert_htdemucs.py.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Swiftbox/Resources
tmp=$(mktemp -d)
gh release download models-htdemucs-1 --pattern "HTDemucs.mlpackage.zip" --dir "$tmp"
rm -rf Swiftbox/Resources/HTDemucs.mlpackage
ditto -x -k "$tmp/HTDemucs.mlpackage.zip" Swiftbox/Resources
rm -rf "$tmp"
echo "Installed Swiftbox/Resources/HTDemucs.mlpackage"
