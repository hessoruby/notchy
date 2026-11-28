pragma Singleton

import QtQuick
import Quickshell

/** Minute-precision clock. */
Singleton {
    readonly property alias clock: clock
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }
}
