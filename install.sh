#!/usr/bin/env bash
# Install Notchy for Quickshell: links this folder as the "notchy" config and puts
# notch-run on your PATH. Run it again after moving the folder. Undo with --uninstall.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
qs_dir="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
bin_dir="$HOME/.local/bin"

if [[ ${1:-} == "--uninstall" ]]; then
    [[ -L "$qs_dir/notchy" ]] && rm "$qs_dir/notchy"
    [[ -L "$bin_dir/notch-run" ]] && rm "$bin_dir/notch-run"
    echo "Removed the links. Your settings stay in ${XDG_CONFIG_HOME:-$HOME/.config}/notchy."
    exit 0
fi

command -v qs >/dev/null || echo "warning: Quickshell (qs) not found - install it first: https://quickshell.org" >&2
fc-list 2>/dev/null | grep -qi "Material Symbols Rounded" \
    || echo "warning: the 'Material Symbols Rounded' font is missing; icons will show as words" >&2

mkdir -p "$qs_dir" "$bin_dir"
if [[ -e "$qs_dir/notchy" && ! -L "$qs_dir/notchy" ]]; then
    echo "error: $qs_dir/notchy exists and is not a link; move it away first" >&2
    exit 1
fi
ln -sfn "$here" "$qs_dir/notchy"
ln -sfn "$here/scripts/notch-run" "$bin_dir/notch-run"
chmod +x "$here/scripts/notch-run" "$here/scripts/clip-to-tray.sh"

echo "Installed. Start it with:  qs -c notchy"
echo "Autostart on Hyprland:     exec-once = qs -c notchy"
