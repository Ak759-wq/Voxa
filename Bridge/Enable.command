#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
root="$HOME/Library/Application Support/Voxa"
native="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
mkdir -p "$root/Links" "$root/YouTube" "$native"
cache="$(mktemp -d "${TMPDIR:-/tmp}/Voxa-helper.XXXXXXXX")"
trap 'rm -rf -- "$cache"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$cache" Host.swift -o "$root/LinkReader.new"
mv "$root/LinkReader.new" "$root/LinkReader"
cp Extension/* "$root/YouTube/"
id=$(cat id)
[[ "$id" =~ ^[a-p]{32}$ ]] || exit 1
manifest="$native/local.voxa.links.json"
"$root/LinkReader" --manifest "$id" "$root/LinkReader" > "$manifest.tmp"
mv "$manifest.tmp" "$manifest"
echo "Chrome → Extensions → Developer mode. Reload Voxa YouTube links (1.4.0) or Load unpacked from $root/YouTube. Then refresh your YouTube tab."
open -R "$root/YouTube"
open -a "Google Chrome" chrome://extensions/ || true
