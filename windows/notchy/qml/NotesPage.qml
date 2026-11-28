import QtQuick
import QtQuick.Layouts

// Notes tab: a to-do list beside a scratch note. Both save as you type.
Item {
    id: root
    readonly property bool typing: taskInput.activeFocus || note.activeFocus
    implicitWidth: 720
    implicitHeight: 176
    readonly property int openCount: notes.todos.filter(t => !t.done).length

    RowLayout {
        anchors.fill: parent
        spacing: 18

        ColumnLayout {
            Layout.preferredWidth: 330
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Label { text: "To-dos"; font.pixelSize: 14; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                Btn {
                    visible: notes.todos.some(t => t.done)
                    label: "Clear done"; size: 24
                    color: Style.textSecondary
                    onClicked: notes.clearDone()
                }
                Label {
                    text: root.openCount === 0 ? "All done" : `${root.openCount} left`
                    color: Style.textTertiary
                    font.pixelSize: 12
                }
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: notes.todos
                delegate: MouseArea {
                    id: task
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    height: 28
                    hoverEnabled: true
                    Rectangle { anchors.fill: parent; radius: 8; color: task.containsMouse ? Style.surface : "transparent" }
                    Btn {
                        id: check
                        anchors.verticalCenter: parent.verticalCenter
                        x: 2
                        icon: task.modelData.done ? "check_circle" : "radio_button_unchecked"
                        iconSize: 17; size: 24
                        color: task.modelData.done ? Style.green : Style.textSecondary
                        tooltip: task.modelData.done ? "Mark as not done" : "Mark as done"
                        onClicked: notes.toggleDone(task.index)
                    }
                    Label {
                        anchors.left: check.right
                        anchors.leftMargin: 6
                        anchors.right: del.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: task.modelData.content
                        elide: Text.ElideRight
                        color: task.modelData.done ? Style.textTertiary : Style.text
                        font.strikeout: task.modelData.done
                    }
                    Btn {
                        id: del
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: task.containsMouse
                        icon: "close"; iconSize: 15; size: 24
                        color: Style.textSecondary
                        tooltip: "Delete"
                        onClicked: notes.remove(task.index)
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 32
                radius: 10
                color: Style.surface
                border.width: taskInput.activeFocus ? 1 : 0
                border.color: Style.orange
                Icon { id: plus; x: 8; anchors.verticalCenter: parent.verticalCenter; text: "add"; size: 17; color: Style.textSecondary }
                TextInput {
                    id: taskInput
                    anchors.left: plus.right
                    anchors.leftMargin: 6
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    color: Style.text
                    selectionColor: Style.orange
                    font.family: Style.font
                    font.pixelSize: 13
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "New task"
                    TapHandler { onTapped: { islandWindow.activateForTyping(); taskInput.forceActiveFocus(); } }
                    Keys.onReturnPressed: { notes.add(text); text = ""; }
                    Keys.onEnterPressed: { notes.add(text); text = ""; }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: taskInput.text.length === 0
                        text: "Add a task and press Enter"
                        color: Style.textTertiary
                    }
                }
            }
        }

        Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: Style.hairline }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            Label { text: "Note"; font.pixelSize: 14; font.weight: Font.DemiBold }
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 12
                color: Style.surface
                Flickable {
                    id: flick
                    anchors.fill: parent
                    anchors.margins: 10
                    clip: true
                    contentHeight: note.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    TextEdit {
                        id: note
                        width: flick.width
                        wrapMode: TextEdit.Wrap
                        color: Style.text
                        selectionColor: Style.accent
                        selectByMouse: true
                        font.family: Style.font
                        font.pixelSize: 13
                        text: notes.note
                        Accessible.role: Accessible.EditableText
                        Accessible.name: "Note"
                        onTextChanged: if (activeFocus) notes.note = text
                        TapHandler { onTapped: { islandWindow.activateForTyping(); note.forceActiveFocus(); } }
                        Label {
                            visible: note.text.length === 0
                            text: "Jot something down…"
                            color: Style.textTertiary
                        }
                    }
                }
            }
        }
    }
}
