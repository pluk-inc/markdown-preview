import QtQuick
import QtQuick.Controls

AbstractButton {
    id: button

    property bool strong: false

    implicitHeight: 30
    implicitWidth: Math.max(72, caption.implicitWidth + 26)
    focusPolicy: Qt.TabFocus
    Keys.onReturnPressed: click()
    Keys.onEnterPressed: click()
    background: Rectangle {
        radius: Math.min(6, theme.radius)
        color: button.strong ? Qt.alpha(theme.accent, button.pressed ? 0.8 : button.hovered ? 0.9 : 1)
                             : Qt.alpha(theme.foreground, button.pressed ? 0.18 : button.hovered ? 0.13 : 0.08)
        opacity: button.enabled ? 1 : 0.4

        Rectangle {
            anchors { fill: parent; margins: -3 }
            visible: button.visualFocus
            radius: parent.radius > 0 ? parent.radius + 3 : 0
            color: "transparent"
            border { width: 1.5; color: theme.accent }
        }
    }
    contentItem: Label {
        id: caption
        text: button.text
        font.pixelSize: 13
        font.weight: Font.Medium
        color: button.strong ? theme.accentForeground : theme.foreground
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
