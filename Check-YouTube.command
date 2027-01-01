#!/bin/bash
# Standalone connectivity test. No Apple Events, navigation or playback.
set -eu
umask 077
root="$HOME/Library/Application Support/Voxa"
manifest="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.voxa.links.json"
if [[ ! -x "$root/LinkReader" || ! -f "$manifest" || ! -d "$root/Links" ]]; then
    echo "Mac helper missing. Run bash Install.command --chrome."
    exit 1
fi
readkey() { /usr/bin/plutil -extract "$1" raw -o - "$2" 2>/dev/null || true; }
if [[ "$(readkey path "$manifest")" != "$root/LinkReader" ]]; then
    echo "Chrome helper path mismatch. Run bash Install.command --chrome."
    exit 1
fi
echo "Reader files on disk: $(readkey version "$root/YouTube/manifest.json")"
echo "Switch to a regular Chrome window with www.youtube.com search results in front within 6 seconds."
sleep 6
cd "$root/Links"
nonce="$(uuidgen)"
if [[ -e request || -L request ]]; then
    echo "Another request is present. Stop Voxa and try again."
    exit 1
fi
set -C
printf %s "$nonce" > request
cleanup() {
    if [[ "$(cat request 2>/dev/null || true)" == "$nonce" ]]; then
        rm -f request
        if [[ "$(readkey nonce response)" == "$nonce" ]]; then rm -f response; fi
    fi
}
trap cleanup EXIT
connected=no
for ((i=0;i<40;i++)); do
    sleep 0.1
    [[ -f response && "$(readkey nonce response)" == "$nonce" ]] || continue
    connected=yes
    [[ "$(readkey state response)" == loading ]] && continue
    if [[ "$(readkey video response)" =~ ^[a-zA-Z0-9_-]{11}$ ]]; then
        echo "PASS: Mac helper, Chrome extension and visible YouTube video confirmed. Nothing opened."
        exit 0
    fi
    echo "Tab replied. No eligible video. Scroll to a regular video or clear the consent screen."
    exit 2
done
if [[ "$connected" == yes ]]; then
    echo "Mac helper replied. Tab did not. Refresh the YouTube results page and keep Chrome in front."
else
    echo "No Mac helper reply. Check chrome://extensions for Voxa 1.4.0, reload it, then refresh YouTube. Hover over the pinned badge for the Chrome error."
fi
exit 1
