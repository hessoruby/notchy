import QtQuick

/**
 * Base for an island tab. `shown` crossfades the page in place;
 * `active` is true only while the island is open on this tab (gate timers on it);
 * `holdOpen` keeps the island open after the pointer leaves (e.g. while typing).
 */
FocusScope {
    id: root
    property bool active: false
    property bool shown: false
    property bool holdOpen: false

    opacity: shown ? 1 : 0
    visible: opacity > 0
    enabled: shown
    Behavior on opacity {
        NumberAnimation { duration: root.shown ? 240 : 120; easing.type: Easing.OutCubic }
    }
}
