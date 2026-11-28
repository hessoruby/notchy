#!/usr/bin/env bash
# Save the current clipboard item for the Notchy Files Tray.
# Prints one absolute path per line:
#   copied files  -> their own paths (nothing is copied or moved)
#   image         -> saved as clipboard-<time>.<ext> in the tray folder
#   text          -> saved as clipboard-<time>.txt in the tray folder
set -euo pipefail

dir="${XDG_STATE_HOME:-$HOME/.local/state}/notchy/clipboard"
types="$(wl-paste --list-types 2>/dev/null || true)"
[[ -z "$types" ]] && exit 0
stamp="$(date +%Y%m%d-%H%M%S)"

# Files copied in a file manager
if grep -qx 'text/uri-list' <<<"$types"; then
    wl-paste --no-newline --type text/uri-list | tr -d '\r' | grep '^file://' | while IFS= read -r uri; do
        python3 -I -c 'import sys, urllib.parse; print(urllib.parse.unquote(urllib.parse.urlparse(sys.argv[1]).path))' "$uri"
    done
    exit 0
fi

mkdir -p "$dir"

# Image (screenshot, copied picture)
img="$(grep -m1 '^image/' <<<"$types" || true)"
if [[ -n "$img" ]]; then
    ext="${img#image/}"; ext="${ext%%;*}"
    [[ "$ext" == "jpeg" ]] && ext="jpg"
    [[ "$ext" =~ ^[a-z0-9.+-]+$ ]] || ext="png"
    out="$dir/clipboard-$stamp.$ext"
    wl-paste --type "$img" > "$out"
    echo "$out"
    exit 0
fi

# Text
if grep -qE '^(text/plain|UTF8_STRING|STRING|TEXT)' <<<"$types"; then
    out="$dir/clipboard-$stamp.txt"
    wl-paste --no-newline --type text/plain > "$out" 2>/dev/null || wl-paste --no-newline > "$out"
    if [[ -s "$out" ]]; then echo "$out"; else rm -f "$out"; fi
fi
