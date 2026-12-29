import QtQuick

Rectangle {
    id: handle

    required property string name
    property bool vertical: false
    property bool open: false
    signal clicked

    width: vertical ? 14 : 26
    height: vertical ? 26 : 14
    radius: 7
    color: open ? theme.accent : theme.background
    border.color: open ? theme.accent : theme.codeBorder
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: name
    Accessible.onPressAction: clicked()

    Repeater {
        model: 3
        Rectangle {
            required property int index
            readonly property real step: (index - 1) * 5.5
            x: (handle.width - width) / 2 + (handle.vertical ? 0 : step)
            y: (handle.height - height) / 2 + (handle.vertical ? step : 0)
            width: 3
            height: 3
            radius: 1.5
            color: handle.open ? theme.accentForeground : Qt.alpha(theme.foreground, 0.6)
        }
    }
    MouseArea {
        anchors { fill: parent; margins: -4 }
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        onClicked: handle.clicked()
    }
}
