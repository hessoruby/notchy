pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.common

/**
 * Pomodoro focus timer. Durations (seconds) come from the `timer` section of the config.
 * Focus -> short break, and every `cyclesBeforeLongBreak` focus laps a long break.
 */
Singleton {
    id: root

    readonly property int focusTime: Config.options.timer.focus
    readonly property int breakTime: Config.options.timer.breakTime
    readonly property int longBreakTime: Config.options.timer.longBreak
    readonly property int cyclesBeforeLongBreak: Math.max(1, Config.options.timer.cyclesBeforeLongBreak)

    property bool pomodoroRunning: false
    property bool pomodoroBreak: false
    property int pomodoroCycle: 0
    property real lapStart: 0 // seconds since epoch, shifted while paused

    readonly property bool pomodoroLongBreak: pomodoroBreak && (pomodoroCycle + 1 === cyclesBeforeLongBreak)
    readonly property int pomodoroLapDuration: pomodoroLongBreak ? longBreakTime : pomodoroBreak ? breakTime : focusTime
    property int pomodoroSecondsLeft: focusTime

    onFocusTimeChanged: if (!pomodoroRunning && !pomodoroBreak) pomodoroSecondsLeft = focusTime

    function now(): real { return Date.now() / 1000; }

    function tick(): void {
        if (now() >= lapStart + pomodoroLapDuration) {
            const finishedBreak = pomodoroBreak;
            pomodoroBreak = !pomodoroBreak;
            lapStart = now();
            if (finishedBreak) pomodoroCycle = (pomodoroCycle + 1) % cyclesBeforeLongBreak;
            Quickshell.execDetached(["notify-send", "-a", "Notchy",
                finishedBreak ? "Break over" : "Focus lap done",
                finishedBreak ? "Back to focus." : (pomodoroLongBreak ? "Time for a long break." : "Time for a short break.")]);
        }
        pomodoroSecondsLeft = Math.max(0, Math.round(pomodoroLapDuration - (now() - lapStart)));
    }

    function togglePomodoro(): void {
        pomodoroRunning = !pomodoroRunning;
        // Resume where it was paused.
        if (pomodoroRunning) lapStart = now() + pomodoroSecondsLeft - pomodoroLapDuration;
    }

    function resetPomodoro(): void {
        pomodoroRunning = false;
        pomodoroBreak = false;
        pomodoroCycle = 0;
        lapStart = now();
        pomodoroSecondsLeft = focusTime;
    }

    Timer {
        interval: 250
        repeat: true
        running: root.pomodoroRunning
        onTriggered: root.tick()
    }
}
