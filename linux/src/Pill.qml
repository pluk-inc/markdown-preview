import QtQuick

Rectangle {
    id: pill

    default property alias buttons: row.data

    width: row.width + 8
    height: 32
    radius: 16
    color: Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.09))
    border.color: Qt.alpha(theme.foreground, 0.12)

    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor }
    Row {
        id: row
        x: 4
        y: 4
        spacing: 2
    }
}
