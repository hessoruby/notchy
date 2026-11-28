pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Runs a Nook shortcut from `links`: { name, icon, url } or { name, icon, command }.
 * A url opens with xdg-open; a command runs with `sh -c`, detached, so it outlives Notchy.
 * Both come from your own config file, so they run with your rights.
 */
Singleton {
    id: root

    function launch(link: var): void {
        if (!link) return;
        const url = (link.url ?? "").trim();
        const command = (link.command ?? "").trim();
        if (url.length > 0) Quickshell.execDetached(["xdg-open", url]);
        else if (command.length > 0) Quickshell.execDetached(["sh", "-c", command]);
    }
}
