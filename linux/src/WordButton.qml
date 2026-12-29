import QtQuick
import QtQuick.Controls

AbstractButton {
    id: word

    property string name
    property string key

    focusPolicy: Qt.NoFocus
    hoverEnabled: true
    padding: 0
    implicitWidth: caption.implicitWidth + 12
    implicitHeight: 22
    Accessible.name: name
    Hint {
        text: word.name
        key: word.key
        visible: word.hovered && !word.pressed
    }
    background: Rectangle {
        radius: Math.min(5, theme.radius)
        color: Qt.alpha(theme.foreground, word.pressed ? 0.14 : word.hovered ? 0.08 : 0)
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    contentItem: Label {
        id: caption
        text: word.text
        font.pixelSize: 13
        color: word.checked ? theme.accent : theme.foreground
        opacity: word.checked || word.hovered ? 1 : 0.6
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
