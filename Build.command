#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Apple's Command Line Tools with xcode-select --install and rerun."
  exit 1
fi
sources=(Core.swift Agent.swift Access.swift Commands.swift Links.swift FollowUp.swift Browser.swift ChromeTab.swift MacLaunch.swift Harness.swift LocalSpeech.swift Whisper.swift Voice.swift Home.swift Policy.swift Control.swift Desktop.swift NativeAgent.swift Pointer.swift Appearance.swift Screen.swift Mac.swift Voxa.swift)
if [ "${1:-}" = "--smoke" ]; then
  smoke_dir="$(mktemp -d)"
  trap 'rm -rf -- "$smoke_dir"' EXIT
  xcrun swiftc -D VOXA_SMOKE -swift-version 5 -parse-as-library "${sources[@]}" Tests/Smoke.swift -o "$smoke_dir/VoxaSmoke"
  if [[ -f .speech/ggml-tiny.en.bin && -x "$HOME/Applications/Voxa.app/Contents/MacOS/whisper-cli" ]]; then
    ditto "$HOME/Applications/Voxa.app" "$smoke_dir/Voxa.app"
    cp "$smoke_dir/VoxaSmoke" "$smoke_dir/Voxa.app/Contents/MacOS/Voxa"
    codesign --force --sign - "$smoke_dir/Voxa.app"
    say -o "$smoke_dir/command.aiff" "Open Calculator"
    afconvert -f WAVE -d LEI16@16000 -c 1 "$smoke_dir/command.aiff" "$smoke_dir/command.wav"
    VOXA_AUDIO_TEST="$smoke_dir/command.wav" "$smoke_dir/Voxa.app/Contents/MacOS/Voxa"
  else
    "$smoke_dir/VoxaSmoke"
  fi
  exit 0
fi
if [ "${1:-}" = "--check" ]; then
  plutil -lint Info.plist
  xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" -typecheck "${sources[@]}"
  bash Test.command
  echo "Native type check and logic tests passed. No install performed."
  exit 0
fi
INSTALL="$HOME/Applications"
mkdir -p "$INSTALL"
APP="$INSTALL/Voxa.app"
if pgrep -x Voxa >/dev/null; then
  echo "Quit Voxa with Command-Q before building. Then run this script again."
  exit 1
fi
if [ -e "$APP" ] && [ "${1:-}" != "--upgrade" ]; then
  echo "An app already exists at $APP. Rename that copy in Finder before building again."
  open -R "$APP"
  exit 1
fi
STAGE="$(mktemp -d "$PWD/.build.XXXXXX")"
trap 'if [[ -d "$STAGE" ]]; then rm -rf -- "$STAGE"; fi' EXIT
B="$STAGE/Voxa.app"
mkdir -p "$B/Contents/MacOS"
mkdir -p "$B/Contents/Resources"
cp Assets/Voxa.icns "$B/Contents/Resources/"
if [[ -x .speech/whisper-cli && -f .speech/ggml-tiny.en.bin ]]; then
  cp .speech/whisper-cli "$B/Contents/MacOS/"
  cp .speech/ggml-tiny.en.bin .speech/*-LICENSE "$B/Contents/Resources/"
  codesign --force --sign "${VOXA_SIGN_IDENTITY:--}" "$B/Contents/MacOS/whisper-cli"
fi
cp Info.plist "$B/Contents/Info.plist"
LOG="$PWD/Voxa-build.log"
echo "Building Voxa 0.8.0 using $(xcrun swiftc --version | head -1)"
if ! xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" -O -framework Speech -framework AVFoundation "${sources[@]}" -o "$B/Contents/MacOS/Voxa" 2>&1 | tee "$LOG"; then
  echo "Build failed. The first compiler diagnostics are in $LOG"
  grep -m 5 'error:' "$LOG" || true
  exit 1
fi
codesign --sign "${VOXA_SIGN_IDENTITY:--}" "$B"
codesign --verify --strict "$B"
backup=""
if [ -e "$APP" ]; then
  if [ "${1:-}" != "--upgrade" ] || [ -L "$APP" ] || [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")" != "local.voxa.screenguide" ]; then
    echo "Existing app could not be identified. Leaving it in place."
    exit 1
  fi
  if pgrep -x Voxa >/dev/null; then echo "Quit Voxa before upgrading."; exit 1; fi
  backup="$(mktemp -d "$INSTALL/.Voxa-backup.XXXXXX")/Voxa.previous"
  mv "$APP" "$backup"
  echo "Previous version saved at $backup"
fi
if ! mv "$B" "$APP"; then
  if [ -n "$backup" ] && [ ! -e "$APP" ]; then mv "$backup" "$APP"; fi
  exit 1
fi
rmdir "$STAGE"
echo "Installed VOXA 0.8.0 at $APP. Grant permissions to this copy."
if [[ "${VOXA_BUILD_ONLY:-0}" != 1 ]]; then open "$APP"; fi
