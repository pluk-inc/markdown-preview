import QtQuick

Rectangle {
    id: box

    property alias text: input.text
    property alias input: input
    property alias hint: input.hint
    signal accepted()

    implicitHeight: 30
    radius: Math.min(6, theme.radius)
    color: Qt.alpha(theme.foreground, input.activeFocus ? 0.1 : 0.06)

    LineInput {
        id: input
        anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
        activeFocusOnTab: true
        onAccepted: box.accepted()
    }
}
