#!/bin/zsh
# Checks the code against CLAUDE.md's rules: Apple's swift-format linter, then
# Tools/RuleCheck (names, doc comments, lengths, one type per file, magic
# numbers, ignored errors, debug-only code). Prints every problem as
# `path:line: error: …`, the form Xcode shows as an issue, and exits with 1 if
# there are any.
#
# It runs on every Xcode build (the target's "Check the code rules" phase) and
# before every commit (.githooks/pre-commit), and can be run by hand.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd)

# The checker is compiled once and kept, and compiled again only when its
# sources change, so a build only pays for the check itself.
cache="${TMPDIR:-/tmp}/swiftbox-rulecheck"
checker="$cache/rulecheck"
mkdir -p "$cache"
if [[ ! -x "$checker" || -n "$(find "$root/Tools/RuleCheck" -name '*.swift' -newer "$checker")" ]]; then
    xcrun swiftc -O -o "$checker" "$root"/Tools/RuleCheck/*.swift
fi

result=0
xcrun swift-format lint --strict -r "$root/Swiftbox" "$root/SwiftboxTests" "$root/Tools/FXSelfTest" "$root/Tools/RuleCheck" || result=1
"$checker" "$root/Swiftbox" --app || result=1
"$checker" "$root/SwiftboxTests" || result=1
"$checker" "$root/Tools" || result=1
exit $result
