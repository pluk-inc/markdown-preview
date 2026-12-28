import QtQuick

Rectangle {
    id: pill

    default property alias buttons: row.data
    property rect frame

    x: Math.round(frame.x + frame.width - width - 6.5)
    y: Math.round(Math.min(Math.max(frame.y, 0) + 6.5, frame.y + frame.height - height - 6.5))
    width: row.width + 8
    height: 32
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
