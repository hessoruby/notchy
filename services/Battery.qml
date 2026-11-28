pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.common

/** Laptop battery from UPower. Thresholds come from `battery.low` / `battery.critical`. */
Singleton {
    id: root

    readonly property bool available: UPower.displayDevice?.isLaptopBattery ?? false
    readonly property var chargeState: UPower.displayDevice?.state
    readonly property bool isCharging: chargeState == UPowerDeviceState.Charging
    readonly property bool isPluggedIn: isCharging || chargeState == UPowerDeviceState.PendingCharge
    readonly property real percentage: UPower.displayDevice?.percentage ?? 1

    readonly property bool isLow: available && percentage <= Config.options.battery.low / 100
    readonly property bool isCritical: available && percentage <= Config.options.battery.critical / 100
    readonly property bool isLowAndNotCharging: isLow && !isCharging
    readonly property bool isCriticalAndNotCharging: isCritical && !isCharging
}
