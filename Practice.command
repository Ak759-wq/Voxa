#!/bin/bash
set -eu
cd "$(dirname "$0")"
APP="$PWD/Voxa Practice.app"
if [ -e "$APP" ]; then
  echo "Move the existing practice app before rebuilding."
  exit 1
fi
STAGE="$(mktemp -d "$PWD/.build.XXXXXX")"
B="$STAGE/Voxa Practice.app"
mkdir -p "$B/Contents/MacOS"
sed '/NSMicrophoneUsageDescription/d;/NSSpeechRecognitionUsageDescription/d;/CFBundleIconFile/d;s/local.voxa.screenguide/local.voxa.fixture/g;s/>Voxa</>Practice</g' Info.plist > "$B/Contents/Info.plist"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" Fixture.swift -o "$B/Contents/MacOS/Practice"
codesign --sign - "$B"
codesign --verify --strict "$B"
mv "$B" "$APP"
rmdir "$STAGE"
open "$APP"
