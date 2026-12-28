import QtQuick
import QtQuick.Controls

AbstractButton {
    id: button

    required property string name
    property string glyph
    property bool list: false

    implicitWidth: glyph !== "" ? 24 : Math.min(180, words.implicitWidth + (list ? 28 : 16))
    implicitHeight: 24
    focusPolicy: Qt.NoFocus
    hoverEnabled: true
    Accessible.name: name
    Hint { text: button.name; visible: button.hovered && !button.pressed && !button.checked }
    background: Rectangle {
        radius: 12
        color: Qt.alpha(theme.foreground, button.pressed ? 0.16 : button.hovered || button.checked ? 0.1 : 0)
    }
    contentItem: Item {
        LineIcon {
            visible: button.glyph !== ""
            anchors.centerIn: parent
            name: button.glyph || "copy"
            thin: true
        }
        Label {
            id: words
            visible: button.glyph === ""
            x: 8
            width: parent.width - (button.list ? 28 : 16)
            anchors.verticalCenter: parent.verticalCenter
            text: button.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: 12
            color: theme.foreground
            opacity: button.enabled ? 1 : 0.6
        }
        LineIcon {
            visible: button.list
            anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
            name: "down"
            scale: 0.75
            opacity: 0.6
        }
    }
}
