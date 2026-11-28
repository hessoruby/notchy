pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.services
import qs.common
import qs.common.widgets

IslandPage {
    id: root
    readonly property date today: DateTime.clock.date
    property date selectedDate: new Date()
    property int monthOffset: 0
    property bool editing: false
    property bool detailsVisible: false
    property string message: ""
    property string pendingDelete: ""
    readonly property date shownMonth: new Date(today.getFullYear(), today.getMonth() + monthOffset, 1)
    readonly property var dayEvents: IslandCalendar.eventsForDate(selectedDate)
    holdOpen: editing
    implicitWidth: detailsVisible ? 560 : 240
    implicitHeight: detailsVisible ? 300 : 226

    function selectDate(date) {
        detailsVisible = true;
        selectedDate = date;
        monthOffset = (date.getFullYear() - today.getFullYear()) * 12 + date.getMonth() - today.getMonth();
        editing = false;
        message = "";
        pendingDelete = "";
    }
    function saveEvent() {
        if (IslandCalendar.addEvent(selectedDate, titleInput.text, timeInput.text, reminder.model[reminder.currentIndex].minutes)) {
            editing = false;
            message = "";
            titleInput.text = "";
        } else message = IslandCalendar.error;
    }


    RowLayout {
        anchors.fill: parent
        spacing: 20
        ColumnLayout {
            Layout.preferredWidth: 240
            Layout.alignment: Qt.AlignTop
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    text: Qt.locale().toString(root.shownMonth, root.monthOffset === 0 ? "MMMM" : "MMMM yyyy")
                    color: IslandStyle.red
                    font.pixelSize: 13
                    font.weight: Font.Bold
                }
                IslandButton { icon: "chevron_left"; size: 24; iconSize: 18; tooltip: "Previous month"; onClicked: root.monthOffset-- }
                IslandButton { icon: "chevron_right"; size: 24; iconSize: 18; tooltip: "Next month"; onClicked: root.monthOffset++ }
            }
            Grid {
                id: grid
                columns: 7
                columnSpacing: 2
                rowSpacing: 1
                readonly property int firstDay: Qt.locale().firstDayOfWeek % 7
                readonly property int lead: (root.shownMonth.getDay() - firstDay + 7) % 7
                Repeater {
                    model: 7
                    delegate: StyledText {
                        required property int index
                        width: 32
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.locale().dayName((grid.firstDay + index) % 7, Locale.NarrowFormat)
                        color: IslandStyle.textSecondary
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }
                Repeater {
                    model: 42
                    delegate: Controls.AbstractButton {
                        id: cell
                        required property int index
                        readonly property date d: new Date(root.shownMonth.getFullYear(), root.shownMonth.getMonth(), index - grid.lead + 1)
                        readonly property bool inMonth: d.getMonth() === root.shownMonth.getMonth()
                        readonly property bool isToday: d.toDateString() === root.today.toDateString()
                        readonly property bool selected: d.toDateString() === root.selectedDate.toDateString()
                        width: 32
                        height: 24
                        hoverEnabled: true
                        Accessible.name: Qt.locale().toString(d, "dddd d MMMM yyyy")
                        onClicked: root.selectDate(d)
                        background: Rectangle {
                            anchors.centerIn: parent
                            width: 24; height: 24; radius: 12
                            color: cell.isToday ? IslandStyle.red : cell.selected && root.detailsVisible ? IslandStyle.surfaceHigh : cell.hovered ? IslandStyle.surface : "transparent"
                            border.width: cell.activeFocus || (cell.selected && root.detailsVisible && !cell.isToday) ? 1 : 0
                            border.color: cell.activeFocus ? IslandStyle.blue : IslandStyle.red
                        }
                        contentItem: StyledText {
                            text: cell.d.getDate()
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: cell.isToday ? IslandStyle.text : !cell.inMonth ? Qt.rgba(1, 1, 1, 0.18) : cell.d.getDay() === 0 || cell.d.getDay() === 6 ? IslandStyle.textSecondary : IslandStyle.text
                            font.pixelSize: 12
                            font.weight: cell.isToday ? Font.Bold : Font.Medium
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            width: 3; height: 3; radius: 1.5
                            color: cell.selected ? IslandStyle.text : IslandStyle.blue
                            visible: IslandCalendar.eventsForDate(cell.d).length > 0
                        }
                    }
                }
            }

        }
        Rectangle { visible: root.detailsVisible; Layout.fillHeight: true; implicitWidth: 1; color: IslandStyle.hairline }
        ColumnLayout {
            visible: root.detailsVisible
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    text: Qt.locale().toString(root.selectedDate, "ddd, d MMM")
                    color: IslandStyle.text
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
                IslandButton {
                    icon: root.editing ? "close" : "add"
                    tooltip: root.editing ? "Cancel event" : "Add event"
                    size: 28
                    enabled: IslandCalendar.ready
                    onClicked: {
                        root.editing = !root.editing;
                        root.message = "";
                        if (root.editing) {
                            titleInput.text = "";
                            const nextHour = new Date(Date.now() + 3600000);
                            timeInput.text = Qt.formatTime(nextHour, "HH:mm");
                            reminder.currentIndex = 2;
                        }
                    }
                }
                IslandButton {
                    icon: "chevron_right"; tooltip: "Close date details"; size: 28
                    onClicked: { root.detailsVisible = false; root.editing = false; root.message = ""; }
                }
            }
            ColumnLayout {
                visible: root.editing
                Layout.fillWidth: true
                spacing: 6
                StyledText { text: "Event"; color: IslandStyle.textSecondary; font.pixelSize: 11 }
                CalendarEventInput { id: titleInput; Layout.fillWidth: true; placeholderText: "Event title"; maximumLength: 200; Accessible.name: "Event title" }
                RowLayout {
                    StyledText { text: "Time"; color: IslandStyle.textSecondary; font.pixelSize: 12 }
                    CalendarEventInput { id: timeInput; Layout.fillWidth: true; placeholderText: "HH:mm"; maximumLength: 5; Accessible.name: "Time in 24-hour format"; onAccepted: root.saveEvent() }
                }
                RowLayout {
                    StyledText { text: "Remind"; color: IslandStyle.textSecondary; font.pixelSize: 12 }
                    Controls.ComboBox {
                        id: reminder
                        Layout.fillWidth: true
                        implicitHeight: 32
                        textRole: "label"
                        model: [ {label: "No reminder", minutes: -1}, {label: "At event time", minutes: 0}, {label: "5 min before", minutes: 5}, {label: "15 min before", minutes: 15}, {label: "30 min before", minutes: 30}, {label: "1 hour before", minutes: 60} ]
                        Accessible.name: "Reminder time"
                        palette.button: IslandStyle.surface
                        palette.buttonText: IslandStyle.text
                        palette.text: IslandStyle.text
                        palette.base: IslandStyle.surfaceSolid
                        palette.window: IslandStyle.surfaceSolid
                        palette.highlight: IslandStyle.blue
                        font.pixelSize: 12
                    }
                }
                IslandButton { label: "Save event"; icon: "check"; background: IslandStyle.surfaceHigh; enabled: titleInput.text.trim().length > 0 && IslandCalendar.ready; onClicked: root.saveEvent() }
            }
            ListView {
                id: eventList
                visible: !root.editing
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: root.dayEvents
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                delegate: RowLayout {
                    id: eventRow
                    required property var modelData
                    width: eventList.width
                    spacing: 6
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        StyledText { Layout.fillWidth: true; text: eventRow.modelData.title; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: IslandStyle.text; font.pixelSize: 13 }
                        StyledText {
                            Layout.fillWidth: true
                            text: Qt.formatTime(new Date(eventRow.modelData.start), "HH:mm") + (eventRow.modelData.reminderMinutes < 0 ? " · No reminder" : eventRow.modelData.reminderMinutes === 0 ? " · Remind at start" : " · " + eventRow.modelData.reminderMinutes + " min reminder")
                            color: IslandStyle.textSecondary; font.pixelSize: 11; wrapMode: Text.Wrap
                        }
                    }
                    IslandButton {
                        icon: root.pendingDelete === eventRow.modelData.id ? "check" : "delete"
                        tooltip: root.pendingDelete === eventRow.modelData.id ? "Confirm delete" : "Delete event"
                        color: root.pendingDelete === eventRow.modelData.id ? IslandStyle.red : IslandStyle.textSecondary
                        size: 28
                        onClicked: {
                            if (root.pendingDelete === eventRow.modelData.id) { IslandCalendar.removeEvent(eventRow.modelData.id); root.pendingDelete = ""; }
                            else root.pendingDelete = eventRow.modelData.id;
                        }
                    }
                }
                StyledText {
                    anchors.centerIn: parent
                    width: parent.width
                    visible: root.dayEvents.length === 0
                    text: "No events for this date.\nUse + to add one."
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: IslandStyle.textSecondary
                    font.pixelSize: 12
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.message || IslandCalendar.error
                color: IslandStyle.red
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
            Item { visible: root.editing; Layout.fillHeight: true }
        }
    }
}
