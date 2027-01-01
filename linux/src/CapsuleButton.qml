import QtQuick
import QtQuick.Controls

AbstractButton {
    id: button

    property string glyph
    property bool drawn: true
    property color tint: theme.foreground
    readonly property real strength: glyph !== "" ? 0.07 : 0.17

    implicitWidth: glyph !== "" ? 24 : words.implicitWidth + 20
    implicitHeight: 24
    padding: 0
    focusPolicy: Qt.TabFocus
    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Space
    Keys.onReturnPressed: click()
    Keys.onEnterPressed: click()
    hoverEnabled: true
    Accessible.name: text
    background: Rectangle {
        radius: 12
        color: Qt.alpha(button.tint, button.strength + (button.pressed ? 0.12 : button.hovered ? 0.06 : 0))
        border { width: button.visualFocus ? 2 : 0; color: button.tint }
    }
    contentItem: Item {
        LineIcon {
            visible: button.glyph !== "" && button.drawn
            anchors.centerIn: parent
            name: button.glyph || "close"
            scale: 0.8
            opacity: 0.65
        }
        Label {
            id: words
            visible: button.glyph === ""
            anchors.centerIn: parent
            text: button.text
            font { pixelSize: 13; weight: Font.Medium }
            color: button.tint
        }
    }
}
