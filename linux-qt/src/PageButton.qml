import QtQuick
import QtQuick.Controls

AbstractButton {
    id: button

    required property string name
    required property string glyph
    property string key
    property bool flipped: false
    property bool small: false

    implicitWidth: small ? 26 : 32
    implicitHeight: implicitWidth
    padding: small ? 5 : 8
    focusPolicy: Qt.NoFocus
    Accessible.name: name
    ToolTip.text: key === "" ? name : name + "  " + key
    ToolTip.visible: hovered
    ToolTip.delay: 600
    background: Rectangle {
        radius: Math.min(button.small ? 5 : 8, theme.radius)
        color: Qt.alpha(theme.foreground, button.pressed ? 0.18 : button.checked ? (button.hovered ? 0.13 : 0.08) : button.hovered ? 0.08 : 0)
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    contentItem: LineIcon {
        name: button.glyph
        flipped: button.flipped
        opacity: !button.enabled ? 0.3 : button.hovered || button.checked ? 1 : 0.8
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }
}
