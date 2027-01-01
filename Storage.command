#!/bin/bash
# A report by default. Only --tidy offers interactive moves to the user's Trash.
set -eu
shopt -s nullglob
items=()
inspect() {
    local entry="$1"
    if [[ -e "$entry" && ! -L "$entry" ]]; then
        items+=("$entry")
        du -sh "$entry" || true
    fi
}
echo "Old Voxa downloads, backups and recognized test caches"
for item in "$HOME"/Downloads/{Voxa-,VOXA-Mac-}*; do
    [[ "${item##*/}" =~ ^(Voxa-|VOXA-Mac-)[0-9]+\.[0-9]+(\.[0-9]+)?(\ \([0-9]+\))?(\.zip)?$ ]] || continue
    if [[ -d "$item" && -f "$item/Voxa.swift" && -f "$item/Build.command" && -f "$item/Info.plist" ]]; then
        if [[ -n "$(find "$item" -name '*.app' -print -quit)" ]]; then continue; fi
        grep -q 'local.voxa.screenguide' "$item/Info.plist" && inspect "$item"
    elif [[ -f "$item" && "$item" == *.zip ]]; then
        if unzip -p "$item" '*/Info.plist' 2>/dev/null | grep -q local.voxa.screenguide; then inspect "$item"; fi
    fi
done
latest=""
backups=()
for item in "$HOME"/Applications/.Voxa-backup.*; do
    [[ -d "$item" && ! -L "$item" && -f "$item/Voxa.previous/Contents/Info.plist" ]] || continue
    grep -q 'local.voxa.screenguide' "$item/Voxa.previous/Contents/Info.plist" || continue
    backups+=("$item")
    if [[ -z "$latest" || "$item" -nt "$latest" ]]; then latest="$item"; fi
done
if [[ -n "$latest" ]]; then
    for item in "${backups[@]}"; do
        if [[ "$item" != "$latest" ]]; then inspect "$item"; fi
    done
    echo "Keeping newest backup: $latest"
fi
# Pre-0.6.3 checks used anonymous mktemp folders. Require the compiled
# test's unique string and list only its two outputs, never the parent.
for item in "${TMPDIR:-/tmp}"/tmp.*/check; do
    [[ -f "$item" && ! -L "$item" && -O "$item" && -d "${item%/*}/modules" ]] || continue
    if LC_ALL=C grep -aq 'Speech aliases, exact matches, final-only turns' "$item"; then
        inspect "${item%/*}/modules"
        inspect "$item"
    fi
done
if [[ ${#items[@]} == 0 ]]; then echo "No recognized old files found."; exit 0; fi
if [[ "${1:-}" != "--tidy" ]]; then
    echo "Report only. Nothing moved. Use --tidy to choose items individually."
    exit 0
fi
[[ -t 0 && -d "$HOME/.Trash" ]] || { echo "Run from Terminal on your Mac."; exit 1; }
echo "Keep any folder with edits or personal files. Moving to Trash only frees space after you empty it."
for item in "${items[@]}"; do
    printf 'Move %s to Trash? Type y or press Return to keep it: ' "$item"
    read -r choice || exit 0
    [[ "$choice" == y ]] || continue
    [[ ! -L "$item" && -e "$item" ]] || continue
    target="$HOME/.Trash/${item##*/}"
    if [[ -e "$target" || -L "$target" ]]; then target="$target.$(uuidgen)"; fi
    mv -n "$item" "$target" || echo "Could not move this item. Review in Finder."
done
