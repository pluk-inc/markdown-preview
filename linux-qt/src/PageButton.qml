import QtQuick
import QtQuick.Controls

AbstractButton {
    id: button

    required property string name
    required property string glyph
    property string key
    property bool flipped: false
    property bool full: false
    property bool small: false

    implicitWidth: small ? 20 : 26
    implicitHeight: 22
    padding: small ? 2 : 3
    focusPolicy: Qt.NoFocus
    Accessible.name: name
    Hint {
        text: button.name
        key: button.key
        visible: button.hovered && !button.pressed
    }
    hoverEnabled: true
    background: Rectangle {
        radius: Math.min(5, theme.radius)
        color: Qt.alpha(theme.foreground, button.pressed ? 0.18 : button.checked ? (button.hovered ? 0.13 : 0.08) : button.hovered ? 0.08 : 0)
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    contentItem: LineIcon {
        name: button.glyph
        flipped: button.flipped
        full: button.full
        color: button.checked ? theme.accent : theme.foreground
        opacity: !button.enabled ? 0.3 : button.hovered || button.checked ? 1 : 0.7
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }
}
