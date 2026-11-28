pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.common
import qs.common.widgets

/**
 * Notes tab: a quick to-do list (the shell's Todo list) beside a scratch note
 * (the same file as the shell's Notes overlay). Both save as you type.
 */
IslandPage {
    id: root

    holdOpen: (taskInput.activeFocus && taskInput.text.length > 0) || note.activeFocus
    implicitWidth: 760
    implicitHeight: 176

    readonly property int openCount: Todo.list.filter(t => !t.done).length

    RowLayout {
        anchors.fill: parent
        spacing: 18

        // ── To-dos ──
        ColumnLayout {
            Layout.preferredWidth: 340
            Layout.fillWidth: false // nested layouts fill by default
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    text: "To-dos"
                    color: IslandStyle.text
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                StyledText {
                    text: root.openCount === 0 ? "All done" : `${root.openCount} left`
                    color: IslandStyle.textTertiary
                    font.pixelSize: 12
                }
            }

            ListView {
                id: tasks
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                // Open tasks first, finished ones after; keep the original index for the service.
                model: Todo.list.map((t, i) => ({ content: t.content, done: t.done, index: i }))
                    .sort((a, b) => (a.done === b.done ? 0 : a.done ? 1 : -1))

                delegate: MouseArea {
                    id: task
                    required property var modelData
                    width: tasks.width
                    height: 26
                    hoverEnabled: true

                    MouseArea {
                        id: check
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: task.modelData.content
                        Accessible.checked: task.modelData.done
                        onClicked: task.modelData.done ? Todo.markUnfinished(task.modelData.index) : Todo.markDone(task.modelData.index)
                        Rectangle {
                            anchors.centerIn: parent
                            width: 16; height: 16; radius: 8
                            color: task.modelData.done ? IslandStyle.orange : "transparent"
                            border.width: task.modelData.done ? 0 : 1.5
                            border.color: check.containsMouse ? IslandStyle.text : IslandStyle.textTertiary
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: task.modelData.done
                                text: "check"
                                iconSize: 12
                                color: "black"
                            }
                        }
                    }
                    StyledText {
                        anchors.left: check.right
                        anchors.leftMargin: 8
                        anchors.right: remove.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: task.modelData.content
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: task.modelData.done ? IslandStyle.textTertiary : IslandStyle.text
                        font.pixelSize: 13
                        font.strikeout: task.modelData.done
                    }
                    IslandButton {
                        id: remove
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "close"
                        size: 22
                        iconSize: 14
                        color: IslandStyle.textSecondary
                        opacity: task.containsMouse || containsMouse ? 1 : 0
                        tooltip: "Delete task"
                        onClicked: Todo.deleteItem(task.modelData.index)
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: tasks.count === 0
                    text: "No tasks yet"
                    color: IslandStyle.textTertiary
                    font.pixelSize: 13
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                radius: 15
                color: IslandStyle.surface
                border.width: 1
                border.color: taskInput.activeFocus ? Qt.rgba(1, 0.62, 0.04, 0.55) : IslandStyle.hairline
                Behavior on border.color { ColorAnimation { duration: 140 } }

                MaterialSymbol {
                    id: plus
                    anchors.left: parent.left
                    anchors.leftMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: "add"
                    iconSize: 16
                    color: IslandStyle.textSecondary
                }
                TextInput {
                    id: taskInput
                    anchors.left: plus.right
                    anchors.leftMargin: 6
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    color: IslandStyle.text
                    selectionColor: IslandStyle.orange
                    selectedTextColor: "black"
                    font.family: (Config.options.appearance.fontFamily || Qt.application.font.family)
                    font.pixelSize: 13
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "New task"
                    Keys.onReturnPressed: {
                        const t = text.trim();
                        if (t.length === 0) return;
                        Todo.addTask(t);
                        text = "";
                    }
                    StyledText {
                        visible: taskInput.text.length === 0
                        text: "Add a task and press Enter"
                        color: IslandStyle.textTertiary
                        font.pixelSize: 13
                    }
                }
            }
        }

        Rectangle {
            Layout.fillHeight: true
            implicitWidth: 1
            color: Qt.rgba(1, 1, 1, 0.1)
        }

        // ── Quick note ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    text: "Note"
                    color: IslandStyle.text
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                StyledText {
                    text: saveTimer.running ? "Saving…" : "Saved"
                    color: IslandStyle.textTertiary
                    font.pixelSize: 12
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 14
                color: IslandStyle.surface
                border.width: 1
                border.color: note.activeFocus ? Qt.rgba(1, 1, 1, 0.24) : IslandStyle.hairline
                Behavior on border.color { ColorAnimation { duration: 140 } }

                Flickable {
                    id: noteFlick
                    anchors.fill: parent
                    anchors.margins: 12
                    contentHeight: note.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    TextEdit {
                        id: note
                        width: noteFlick.width
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        color: IslandStyle.text
                        selectionColor: IslandStyle.blue
                        selectedTextColor: IslandStyle.text
                        font.family: (Config.options.appearance.fontFamily || Qt.application.font.family)
                        font.pixelSize: 13
                        Accessible.role: Accessible.EditableText
                        Accessible.name: "Quick note"
                        onTextChanged: if (root.loaded && text !== root.savedText) saveTimer.restart()
                        onCursorRectangleChanged: {
                            if (cursorRectangle.y + cursorRectangle.height > noteFlick.contentY + noteFlick.height)
                                noteFlick.contentY = cursorRectangle.y + cursorRectangle.height - noteFlick.height;
                            else if (cursorRectangle.y < noteFlick.contentY)
                                noteFlick.contentY = cursorRectangle.y;
                        }
                        Keys.onEscapePressed: event => { note.focus = false; event.accepted = false; }

                        StyledText {
                            visible: note.text.length === 0
                            text: "Jot something down…"
                            color: IslandStyle.textTertiary
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }

    // Shared with the Notes overlay. Don't overwrite what you are typing when the file reloads.
    property bool loaded: false
    property string savedText: ""
    FileView {
        id: noteFile
        path: Qt.resolvedUrl(Paths.notesPath)
        watchChanges: true
        onFileChanged: if (!note.activeFocus) reload()
        onLoaded: {
            root.savedText = noteFile.text();
            if (!note.activeFocus || !root.loaded) note.text = root.savedText;
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }
    Timer {
        id: saveTimer
        interval: 600
        onTriggered: {
            root.savedText = note.text;
            noteFile.setText(note.text);
        }
    }
    // Flush on close so nothing typed is lost.
    onActiveChanged: if (!active && saveTimer.running) { saveTimer.stop(); saveTimer.triggered(); }
}
