//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1

// Notchy: a floating dynamic island for Wayland, built on Quickshell.
// Run it with `qs -p /path/to/notchy`, or link this folder to ~/.config/quickshell/notchy
// and run `qs -c notchy`. Settings: ~/.config/notchy/config.json or the Settings tab.

import QtQuick
import Quickshell
import qs.island

ShellRoot {
    DynamicIsland {}
}
