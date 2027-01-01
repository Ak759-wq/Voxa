#!/bin/bash
set -eu
cd "$(dirname "$0")"
temp="$(mktemp -d "${TMPDIR:-/tmp}/Voxa-test.XXXXXXXX")"
trap 'rm -rf -- "$temp"' EXIT
flags=(-swift-version 5)
if [[ "$(uname)" == Linux ]]; then flags+=(-use-ld=bfd); fi
swiftc -module-cache-path "$temp/modules" "${flags[@]}" Core.swift Agent.swift Access.swift Commands.swift Links.swift FollowUp.swift Browser.swift ChromeTab.swift Harness.swift Policy.swift Control.swift Tests/HarnessCases.swift Tests/VoiceCases.swift Tests/FollowUpCases.swift Tests/CurrentPageCases.swift Tests/Check.swift Tests/Rules.swift Tests/Actions.swift -o "$temp/check"
"$temp/check" "$@"
