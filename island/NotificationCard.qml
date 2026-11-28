pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.common
import qs.common.widgets

/**
 * A notification on the closed notch. Compact while it passes by; hovering grows it to
 * show the whole text and its buttons. Clicking the card runs the app's default action.
 */
Item {
    id: root

    property var notif: null // a Notifications.Notif
    property bool hovered: false
    readonly property bool replying: replyRow.visible
    readonly property bool open: hovered || replying
    // The card is done: the island hands the notch back.
    signal closeRequested()

    implicitHeight: content.implicitHeight + 22

    readonly property int notifId: notif?.notificationId ?? -1
    readonly property var allActions: notif?.actions ?? []
    readonly property var actions: allActions.filter(a => a.identifier !== "default" && (a.text ?? "").length > 0).slice(0, 2)
    readonly property bool hasDefault: allActions.some(a => a.identifier === "default")
    readonly property bool canReply: notif?.notification?.hasInlineReply ?? false
    // Bodies may carry markup; show plain text.
    readonly property string bodyText: (notif?.body ?? "")
        .replace(/<br\s*\/?>/gi, " ")
        .replace(/<[^>]*>/g, "")
        .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&")
    // Local images only. A notification may name an http(s) image; loading it would tell the
    // sender you saw the notification (a tracking pixel), so remote addresses are ignored.
    function localImage(src: string): string {
        if (src.startsWith("/")) return "file://" + src;
        return /^(file|image|data|qrc):/i.test(src) ? src : "";
    }
    readonly property string iconSource: {
        const img = localImage(notif?.image ?? "");
        if (img.length > 0) return img;
        const icon = notif?.appIcon ?? "";
        if (icon.includes("://") || icon.startsWith("/")) return localImage(icon);
        // Empty when the theme has no such icon; the bell symbol shows instead.
        const name = icon.length > 0 ? icon : (notif?.appName ?? "").toLowerCase();
        return name.length > 0 ? Quickshell.iconPath(name, true) : "";
    }

    function reset(): void {
        replyRow.visible = false;
        replyInput.text = "";
    }
    onNotifChanged: reset()

    function invoke(identifier: string): void {
        Notifications.attemptInvokeAction(root.notifId, identifier);
        root.closeRequested();
    }
    function sendReply(): void {
        const text = replyInput.text.trim();
        if (text.length === 0 || !root.canReply) return;
        root.notif.notification.sendInlineReply(text);
        Notifications.discardNotification(root.notifId);
        root.closeRequested();
    }

    // Click anywhere on the card: the app's default action (usually "open the chat").
    MouseArea {
        anchors.fill: parent
        cursorShape: root.hasDefault ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.hasDefault) root.invoke("default")
    }

    ColumnLayout {
        id: content
        anchors { left: parent.left; right: parent.right; top: parent.top }
        anchors.leftMargin: 12
        anchors.rightMargin: 14
        anchors.topMargin: 11
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 11

            ClippingRectangle {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                radius: 9
                color: IslandStyle.surfaceHigh
                Image {
                    id: icon
                    anchors.fill: parent
                    source: root.iconSource
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(68, 68)
                    asynchronous: true
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: root.iconSource.length === 0 || icon.status !== Image.Ready
                    text: "notifications"
                    iconSize: 18
                    fill: 1
                    color: IslandStyle.textSecondary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: root.notif?.summary || root.notif?.appName || "Notification"
                        elide: Text.ElideRight
                        color: IslandStyle.text
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    StyledText {
                        visible: (root.notif?.appName ?? "").length > 0 && (root.notif?.summary ?? "").length > 0
                        text: root.notif?.appName ?? ""
                        color: IslandStyle.textTertiary
                        font.pixelSize: 11
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.bodyText
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: root.open ? 4 : 1
                    elide: Text.ElideRight
                    color: IslandStyle.textSecondary
                    font.pixelSize: 12
                }
            }
        }

        // Buttons, shown while the pointer is on the card.
        RowLayout {
            Layout.fillWidth: true
            visible: root.open && !root.replying
            spacing: 6
            Repeater {
                model: root.actions
                IslandButton {
                    required property var modelData
                    label: modelData.text
                    size: 26
                    background: IslandStyle.surfaceHigh
                    onClicked: root.invoke(modelData.identifier)
                }
            }
            IslandButton {
                visible: root.canReply
                label: "Reply"
                icon: "reply"
                iconSize: 15
                size: 26
                background: IslandStyle.surfaceHigh
                onClicked: {
                    replyRow.visible = true;
                    replyInput.forceActiveFocus();
                }
            }
            Item { Layout.fillWidth: true }
            IslandButton {
                label: "Dismiss"
                size: 26
                color: IslandStyle.textSecondary
                background: IslandStyle.surface
                onClicked: {
                    Notifications.discardNotification(root.notifId);
                    root.closeRequested();
                }
            }
        }

        // Inline reply
        RowLayout {
            id: replyRow
            Layout.fillWidth: true
            visible: false
            spacing: 6
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 15
                color: IslandStyle.surfaceHigh
                border.width: 1
                border.color: IslandStyle.hairline
                TextInput {
                    id: replyInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: IslandStyle.text
                    selectionColor: IslandStyle.blue
                    font.pixelSize: 12
                    clip: true
                    Keys.onReturnPressed: root.sendReply()
                    Keys.onEnterPressed: root.sendReply()
                    Keys.onEscapePressed: replyRow.visible = false
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: replyInput.text.length === 0
                        text: root.notif?.notification?.inlineReplyPlaceholder || "Reply…"
                        color: IslandStyle.textTertiary
                        font.pixelSize: 12
                    }
                }
            }
            IslandButton {
                icon: "send"
                iconSize: 15
                size: 30
                background: IslandStyle.blue
                tooltip: "Send reply"
                onClicked: root.sendReply()
            }
        }
    }
}
