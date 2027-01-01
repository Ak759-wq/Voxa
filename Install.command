#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo "Run on a Mac with Apple Command Line Tools."; exit 1; }
case "${1:-}" in
  --chrome|--check|"") ;;
  *) echo "Use bash Install.command [--chrome | --check]"; exit 1 ;;
esac
app="$HOME/Applications/Voxa.app"
if [[ "${1:-}" != "--check" ]] && pgrep -x Voxa >/dev/null; then
  echo "Activate Voxa and press Command-Q, then rerun this command."
  exit 1
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
installed="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)"
bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)"
if [[ "${1:-}" == "--check" ]]; then
  bash Build.command --check
  xcrun swiftc -swift-version 5 -typecheck Bridge/Host.swift
  exit 0
fi
if [[ -e "$app" && ( "$bundle" != local.voxa.screenguide || -L "$app" ) ]]; then
  echo "Cannot identify existing Voxa. No upgrade performed."; exit 1
fi
if [[ "$installed" == "$version" ]]; then
  codesign --verify --strict "$app"
  echo "Voxa $version already installed. Keeping current permissions and backup."
  open "$app"
else
  bash Install.command --check
  bash Build.command --upgrade
fi
if [[ "${1:-}" == "--chrome" ]]; then bash Bridge/Enable.command; fi
