import QtQuick

Rectangle {
    id: pill

    default property alias buttons: row.data
    property rect frame
    property real beside: 0
    property real below: 0

    x: Math.round(frame.x + frame.width - width - beside - 6.5)
    y: Math.round(Math.min(Math.max(frame.y, 0) + 6.5, frame.y + frame.height - height - 6.5)) + below
    implicitWidth: row.width + 8
    implicitHeight: 32
    radius: 16
    color: theme.codeBlock
    border.color: theme.codeBorder

    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor }
    Row {
        id: row
        x: 4
        y: 4
        spacing: 2
    }
}
