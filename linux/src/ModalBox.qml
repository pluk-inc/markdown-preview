import QtQuick
import QtQuick.Controls

Popup {
    id: frame

    property real radius: theme.radius > 0 ? theme.radius + 6 : 0

    anchors.centerIn: Overlay.overlay
    modal: true
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, theme.light ? 0.25 : 0.5) }
    focus: true
    padding: 20
    background: Rectangle {
        color: theme.background
        border.color: Qt.alpha(theme.foreground, 0.18)
        radius: frame.radius
    }
}
