import QtQuick

// One-line text box. Saves on Enter or when it loses focus; Esc puts the old text back.
Rectangle {
    id: field
    property string text
    property string placeholder: ""
    readonly property bool focused: input.activeFocus
    signal committed(string value)
    implicitHeight: 28
    implicitWidth: 200
    radius: 8
    color: Style.surface
    border.width: input.activeFocus ? 1 : 0
    border.color: Style.accent
    onTextChanged: if (!input.activeFocus) input.text = text

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 9
        anchors.rightMargin: 9
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        text: field.text
        color: Style.text
        selectionColor: Style.accent
        selectedTextColor: "white"
        selectByMouse: true
        font.family: Style.font
        font.pixelSize: 12
        Accessible.role: Accessible.EditableText
        Accessible.name: field.placeholder
        TapHandler { onTapped: { islandWindow.activateForTyping(); input.forceActiveFocus(); } }
        onActiveFocusChanged: if (!activeFocus && text !== field.text) field.committed(text)
        Keys.onReturnPressed: { field.committed(text); focus = false; }
        Keys.onEnterPressed: { field.committed(text); focus = false; }
        Keys.onEscapePressed: { text = field.text; focus = false; }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text.length === 0 && !input.activeFocus
            text: field.placeholder
            font.pixelSize: 12
            color: Style.textTertiary
        }
    }
}
