import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic as C

// The notch on one monitor. Closed it is a black pill showing one live activity (media,
// focus timer) and pop-ups (volume, charger, low battery); hovering springs it open into a
// panel of tabs. Python masks the window to the pill (see inputRects), so the rest of the
// screen stays clickable.
Item {
    id: island

    readonly property var o: config.options
    property bool expanded: false
    property string currentTab: tabs.shownIds[0]
    readonly property bool hovered: hover.hovered
    readonly property bool typing: (currentPage.typing ?? false) || false
    readonly property bool pinned: typing

    // Called from the tray icon.
    function openTab(tab) {
        if (tab && tabs.shownIds.includes(tab)) currentTab = tab;
        closeTimer.stop();
        expanded = true;
        if (!hovered) idleClose.restart();
    }
    function close() { openTimer.stop(); expanded = false; }

    Connections {
        target: tabs
        function onChanged() { if (!tabs.shownIds.includes(island.currentTab)) island.currentTab = tabs.shownIds[0]; }
    }

    // ── What the closed notch shows ──
    readonly property bool hasMedia: o.activities.media && media.title.length > 0
    readonly property list<string> ongoing: {
        const list = [];
        if (focusTimer.running) list.push("timer");
        if (hasMedia) list.push("media");
        return list;
    }
    property string flashKind: ""
    property var flashData: ({})
    readonly property string activity: flashKind.length > 0 ? flashKind : ongoing.length > 0 ? ongoing[0] : "idle"
    function flash(kind, data, ms) {
        flashData = data ?? {};
        flashKind = kind;
        flashTimer.interval = ms;
        flashTimer.restart();
    }
    Timer { id: flashTimer; onTriggered: island.flashKind = "" }

    // Ignore the burst of changes while sources start.
    property bool armed: false
    Timer { running: true; interval: 2500; onTriggered: island.armed = true }
    Connections {
        target: volume
        function onChanged() { if (island.armed && island.o.activities.volume && volume.available) island.flash("volume", {}, 1500); }
    }
    property bool wasCharging: system.charging
    property bool wasLow: false
    Connections {
        target: system
        function onChanged() {
            if (!system.batteryAvailable) return;
            if (system.charging && !island.wasCharging && island.armed && island.o.activities.charging)
                island.flash("charging", {}, 3200);
            island.wasCharging = system.charging;
            const pct = system.batteryPercent * 100;
            const low = !system.charging && pct <= island.o.battery.low;
            if (low && !island.wasLow && island.o.activities.battery)
                island.flash("battery", { critical: pct <= island.o.battery.critical }, 8000);
            island.wasLow = low;
        }
    }
    Connections {
        target: focusTimer
        function onLapFinished(kind) { island.flash("lap", { kind: kind }, 4000); }
    }

    // ── Open / close ──
    readonly property real collapsedWidth: ({ idle: Style.idleWidth, media: 262, timer: 262, volume: 318,
                                              charging: 300, battery: 300, lap: 300 })[activity] ?? 262
    readonly property Item currentPage: ({ nook: nookPage, notes: notesPage, settings: settingsPage })[currentTab] ?? nookPage
    readonly property real padX: 22
    readonly property real padTop: 14
    readonly property real padBottom: 18
    readonly property real expandedWidth: Math.min(width - 24, currentPage.implicitWidth + 2 * padX)
    readonly property real expandedHeight: currentPage.implicitHeight + padTop + padBottom

    HoverHandler { id: hover }
    onHoveredChanged: {
        if (hovered) {
            closeTimer.stop();
            idleClose.stop();
            if (!expanded && o.behavior.openOnHover) openTimer.restart();
        } else {
            openTimer.stop();
            if (expanded && !pinned) closeTimer.restart();
        }
    }
    onPinnedChanged: if (!pinned && !hovered && expanded) idleClose.restart()
    Timer { id: openTimer; interval: island.o.behavior.hoverOpenDelay; onTriggered: island.expanded = true }
    Timer { id: closeTimer; interval: island.o.behavior.closeDelay; onTriggered: if (!island.hovered && !island.pinned) island.expanded = false }
    Timer { id: idleClose; interval: 8000; onTriggered: if (!island.hovered && !island.pinned) island.expanded = false }
    Keys.onEscapePressed: close()
    // Ctrl+Tab / Ctrl+Shift+Tab (or Ctrl+PgDn / PgUp) step through the tabs.
    function stepTab(delta) {
        const ids = tabs.shownIds;
        const i = Math.max(0, ids.indexOf(currentTab));
        currentTab = ids[(i + delta + ids.length) % ids.length];
    }
    Keys.onPressed: event => {
        if (!expanded || !(event.modifiers & Qt.ControlModifier)) return;
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_PageDown) { stepTab(1); event.accepted = true; }
        else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_PageUp) { stepTab(-1); event.accepted = true; }
    }
    focus: true

    // ── Drag to move, drag up to tuck ──
    property real dragX: 0
    property real dragY: 0
    readonly property bool tuckedNow: o.position.tucked && !expanded && !hovered && flashKind.length === 0 && !dragger.active
    readonly property bool draggingSideways: dragger.active && Math.abs(dragX) > 0
    readonly property string dragTarget: {
        const cx = islandWindow.x - Screen.virtualX + body.x + body.width / 2;
        return cx < Screen.width / 3 ? "left" : cx > 2 * Screen.width / 3 ? "right" : "center";
    }
    function finishDrag() {
        const dx = dragX, dy = dragY, target = dragTarget;
        dragX = 0;
        dragY = 0;
        if (dy <= -24) config.set("position.tucked", true);
        else if (dy >= 24) config.set("position.tucked", false);
        else if (Math.abs(dx) > 24 && target !== o.position.anchor) {
            config.set("position.anchor", target);
            landPop.restart();
        }
    }
    SequentialAnimation {
        id: landPop
        NumberAnimation { target: body; property: "scale"; to: 0.92; duration: 70 }
        NumberAnimation { target: body; property: "scale"; to: 1; duration: Style.popDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Style.pop }
    }

    // ── Where the pill sits ──
    function bodyX(w) {
        const m = o.position.marginX;
        if (o.position.anchor === "left") return Math.round(m);
        if (o.position.anchor === "right") return Math.round(width - w - m);
        return Math.round((width - w) / 2);
    }

    // Tell Python which parts take the mouse, every time they move.
    function inputRects() {
        // Only the part on screen, at least 8 px tall so a tucked sliver stays easy to hover.
        const top = Math.max(0, body.y);
        const r = [[body.x, top, body.width, Math.max(8, body.y + body.height - top)]];
        if (tabStrip.opacity > 0.01) r.push([tabStrip.x, tabStrip.y, tabStrip.width, tabStrip.height]);
        return r;
    }
    function pushInput() { islandWindow.setInputRegion(inputRects()); }
    Timer { id: inputSync; interval: 16; onTriggered: island.pushInput() }
    function scheduleInput() { if (!inputSync.running) inputSync.start(); }

    // ── Glass backdrop: a blurred copy of the wallpaper behind the open panel ──
    Item {
        x: body.x; y: body.y; width: body.width; height: body.height
        opacity: body.glass
        visible: opacity > 0 && Style.wallpaper.length > 0
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maskShape
        }
        Image {
            // Pretend the wallpaper fills the screen and show the part under the panel.
            x: -body.x - islandWindow.x + Screen.virtualX
            y: -body.y
            width: Screen.width
            height: Screen.height
            source: Style.wallpaper.length > 0 ? "file:///" + Style.wallpaper.replace(/^\//, "").replace(/\\/g, "/") : ""
            sourceSize: Qt.size(480, 270)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 48; blur: 1; saturation: 0.6 }
        }
    }
    Rectangle {
        id: maskShape
        x: body.x; y: body.y; width: body.width; height: body.height
        radius: body.radius
        visible: false
        layer.enabled: true
    }

    // ── The pill / panel ──
    Rectangle {
        id: body
        property real glass: island.expanded && Style.glass ? Style.glassStrength : 0
        Behavior on glass { NumberAnimation { duration: island.expanded ? 420 : 160; easing.type: Easing.BezierSpline; easing.bezierCurve: Style.fade } }
        readonly property real band: Math.min(0.4, 46 / Math.max(1, height))
        x: island.bodyX(width) + island.dragX
        // Tucked: slid up behind the screen edge so only a sliver shows.
        y: Style.topGap + island.dragY - (island.tuckedNow ? height - 6 - Style.topGap : 0)
        Behavior on y {
            enabled: !dragger.active
            NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: island.tuckedNow ? Style.settleClose : Style.pop }
        }
        width: island.expanded ? island.expandedWidth : island.tuckedNow ? 84 : island.collapsedWidth
        height: island.expanded ? island.expandedHeight : Style.pillHeight
        radius: island.expanded ? Style.expandedRadius : Style.collapsedRadius
        antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Style.base }
            GradientStop { position: body.band; color: Style.base }
            GradientStop { position: body.band + (1 - body.band) * 0.45; color: Qt.rgba(Style.base.r, Style.base.g, Style.base.b, 1 - 0.48 * body.glass) }
            GradientStop { position: 1; color: Qt.rgba(Style.base.r, Style.base.g, Style.base.b, 1 - 0.76 * body.glass) }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.width: 1
            border.color: Style.glassRim
            opacity: body.glass
            visible: opacity > 0
        }
        Behavior on width { animation: morph.createObject(this) }
        Behavior on height { animation: morph.createObject(this) }
        Behavior on radius { animation: morph.createObject(this) }
        onXChanged: island.scheduleInput()
        onYChanged: island.scheduleInput()
        onWidthChanged: island.scheduleInput()
        onHeightChanged: island.scheduleInput()
        Component.onCompleted: island.pushInput()

        Component {
            id: morph
            NumberAnimation {
                duration: island.expanded ? Style.springOpenDuration : Style.settleCloseDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: island.expanded ? Style.springOpen : Style.settleClose
            }
        }

        TapHandler {
            enabled: !island.expanded
            onTapped: island.openTab("")
        }
        // Drag the closed notch: sideways to move it (snaps to the left, centre or right third
        // of the screen), up to tuck it away, down to bring it back. Saved to the config.
        DragHandler {
            id: dragger
            target: null
            enabled: !island.expanded && island.o.behavior.gestures
            dragThreshold: 10
            onActiveTranslationChanged: {
                if (!active) return;
                const t = activeTranslation;
                const horizontal = Math.abs(t.x) > Math.abs(t.y);
                const base = island.bodyX(body.width);
                island.dragX = horizontal ? Math.max(-base, Math.min(island.width - body.width - base, t.x)) : 0;
                island.dragY = horizontal ? 0 : Math.max(-40, Math.min(40, t.y));
            }
            onActiveChanged: if (!active) island.finishDrag()
        }
        WheelHandler {
            id: swipe
            enabled: island.o.behavior.gestures
            property real accX: 0
            property real accY: 0
            onWheel: event => {
                accX += event.angleDelta.x / 4;
                accY += event.angleDelta.y / 4;
                swipeReset.restart();
                if (!island.expanded && Math.abs(accX) > 60 && Math.abs(accX) > Math.abs(accY)) {
                    if (accX < 0) media.next(); else media.previous();
                    accX = 0; accY = 0;
                } else if (accY < -30 && !island.expanded) {
                    island.openTab(""); accX = 0; accY = 0;
                } else if (accY > 60 && island.expanded && island.currentTab === "nook") {
                    island.close(); accX = 0; accY = 0;
                }
            }
        }
        Timer { id: swipeReset; interval: 260; onTriggered: { swipe.accX = 0; swipe.accY = 0; } }
    }

    RectangularShadow {
        anchors.fill: body
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        anchors.topMargin: 20
        z: -1
        radius: body.radius
        blur: 28
        offset: Qt.vector2d(0, 8)
        color: Qt.rgba(0, 0, 0, 0.3)
        opacity: island.expanded ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }

    // ── Closed: live activity ──
    Item {
        id: live
        x: body.x + 12
        y: body.y
        width: body.width - 24
        height: Style.pillHeight
        opacity: island.expanded || island.tuckedNow || island.draggingSideways ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: island.expanded ? 90 : 260 } }
        readonly property string kind: island.activity

        // Media
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22; radius: 6
            color: Style.surfaceHigh
            clip: true
            visible: live.kind === "media"
            Image { anchors.fill: parent; source: media.art; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(64, 64); asynchronous: true }
        }
        Equalizer {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            visible: live.kind === "media"
            playing: media.playing
        }
        // Focus timer
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            visible: live.kind === "timer"
            text: focusTimer.onBreak ? "coffee" : "timer"
            size: 18; fill: 1
            color: focusTimer.onBreak ? Style.green : Style.orange
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            visible: live.kind === "timer"
            text: `${Math.floor(focusTimer.secondsLeft / 60)}:${String(focusTimer.secondsLeft % 60).padStart(2, "0")}`
            color: focusTimer.onBreak ? Style.green : Style.orange
            font.pixelSize: 14
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        // Volume
        Item {
            anchors.fill: parent
            visible: live.kind === "volume"
            readonly property real level: volume.muted ? 0 : Math.min(1, volume.level)
            Icon {
                id: volIcon
                anchors.verticalCenter: parent.verticalCenter
                text: volume.muted ? "volume_off" : parent.level < 0.01 ? "volume_mute" : parent.level < 0.5 ? "volume_down" : "volume_up"
                size: 18; fill: 1
            }
            Row {
                id: segs
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: volIcon.right; anchors.leftMargin: 12
                anchors.right: volText.left; anchors.rightMargin: 12
                spacing: 3
                Repeater {
                    model: 16
                    Rectangle {
                        required property int index
                        width: Math.max(1, (segs.width - 15 * segs.spacing) / 16)
                        height: 6; radius: 2
                        color: index < Math.round(segs.parent.level * 16) ? Style.text : Qt.rgba(1, 1, 1, 0.16)
                    }
                }
            }
            Label {
                id: volText
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                width: 34
                horizontalAlignment: Text.AlignRight
                text: `${Math.round(parent.level * 100)}`
                color: Style.textSecondary
                font.weight: Font.DemiBold
            }
        }
        // Charging / low battery / timer lap done
        Icon {
            id: eventIcon
            anchors.verticalCenter: parent.verticalCenter
            visible: ["charging", "battery", "lap"].includes(live.kind)
            text: live.kind === "charging" ? "bolt" : live.kind === "battery" ? "battery_alert" : "alarm"
            size: 18; fill: 1
            color: live.kind === "charging" ? Style.green : live.kind === "battery" && island.flashData.critical ? Style.red : Style.orange
        }
        Label {
            anchors.left: eventIcon.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: eventIcon.visible
            text: live.kind === "charging" ? "Charging"
                : live.kind === "battery" ? (island.flashData.critical ? "Battery critically low" : "Low battery")
                : island.flashData.kind === "focus" ? "Focus lap done" : "Break over"
            font.weight: Font.DemiBold
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            visible: live.kind === "charging" || live.kind === "battery"
            text: `${Math.round(system.batteryPercent * 100)}%`
            color: eventIcon.color
            font.weight: Font.DemiBold
        }
    }

    // While dragging sideways: where the notch will land.
    Row {
        anchors.centerIn: body
        spacing: 6
        opacity: island.draggingSideways ? 1 : 0
        visible: opacity > 0
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: island.dragTarget === "left" ? "align_horizontal_left" : island.dragTarget === "right" ? "align_horizontal_right" : "align_horizontal_center"
            size: 17; fill: 1; color: Style.accent
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: ({ left: "Left", center: "Centre", right: "Right" })[island.dragTarget]
            font.weight: Font.DemiBold
        }
    }

    // Activity line: a thin accent strip along the bottom of the closed notch, filled to the
    // progress of what it shows (song, focus timer, volume).
    Rectangle {
        readonly property real progress: island.activity === "media" ? (media.length > 0 ? media.position / media.length : -1)
            : island.activity === "timer" ? 1 - focusTimer.secondsLeft / Math.max(1, focusTimer.lapLength)
            : island.activity === "volume" ? (volume.muted ? 0 : Math.min(1, volume.level))
            : -1
        readonly property bool shown: island.o.appearance.activityLine && !island.expanded && !island.tuckedNow && progress >= 0
        x: body.x + body.radius
        y: body.y + body.height - 3
        width: Math.max(0, (body.width - 2 * body.radius) * Math.min(1, progress))
        height: 2
        radius: 1
        color: island.activity === "timer" ? (focusTimer.onBreak ? Style.green : Style.orange) : Style.accent
        opacity: shown ? 0.9 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    }

    // ── Open: pages ──
    Item {
        x: body.x
        y: body.y
        width: body.width
        height: body.height
        clip: true
        Item {
            id: pages
            anchors.horizontalCenter: parent.horizontalCenter
            y: island.padTop
            width: island.currentPage.implicitWidth
            height: island.currentPage.implicitHeight
            opacity: island.expanded ? 1 : 0
            scale: island.expanded ? 1 : 0.94
            visible: opacity > 0
            transformOrigin: Item.Top
            Behavior on opacity { NumberAnimation { duration: island.expanded ? 300 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: Style.fade } }
            Behavior on scale { animation: morph.createObject(this) }

            NookPage {
                id: nookPage
                visible: island.currentTab === "nook"
                onOpenTab: tab => island.currentTab = tab
            }
            NotesPage { id: notesPage; visible: island.currentTab === "notes" }
            SettingsPage { id: settingsPage; visible: island.currentTab === "settings" }
        }
    }

    // ── Tab strip: a glass dock under the open panel ──
    Rectangle {
        id: tabStrip
        anchors.horizontalCenter: body.horizontalCenter
        y: body.y + body.height + 8
        implicitWidth: tabRow.implicitWidth + 8
        implicitHeight: 36
        radius: height / 2
        color: Style.dock
        border.width: 1
        border.color: Style.glassRim
        // Hidden with a single tab: one button would do nothing.
        opacity: island.expanded && tabs.shown.length > 1 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: island.expanded ? 280 : 100 } }
        onOpacityChanged: island.scheduleInput()
        onXChanged: island.scheduleInput()
        onYChanged: island.scheduleInput()

        Row {
            id: tabRow
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: tabs.shown
                delegate: MouseArea {
                    id: tabButton
                    required property var modelData
                    readonly property bool current: island.currentTab === modelData.id
                    implicitHeight: 28
                    implicitWidth: current ? tabContent.implicitWidth + 22 : 34
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: island.currentTab = modelData.id
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.label
                    Behavior on implicitWidth { animation: morph.createObject(this) }
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: tabButton.current ? Style.surfaceHigher : tabButton.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                    }
                    Row {
                        id: tabContent
                        anchors.centerIn: parent
                        spacing: 6
                        clip: true
                        Icon { anchors.verticalCenter: parent.verticalCenter; text: tabButton.modelData.icon; size: 17; fill: 1; color: tabButton.current ? Style.text : Style.textSecondary }
                        Label { anchors.verticalCenter: parent.verticalCenter; visible: tabButton.current; text: tabButton.modelData.label; font.pixelSize: 12; font.weight: Font.DemiBold }
                    }
                    C.ToolTip {
                        visible: tabButton.containsMouse && !tabButton.current
                        delay: 500
                        text: tabButton.modelData.label
                        contentItem: Label { text: tabButton.modelData.label; font.pixelSize: 12 }
                        background: Rectangle { color: Style.surfaceSolid; radius: 7; border.width: 1; border.color: Style.hairline }
                    }
                }
            }
        }
    }
}
