import QtQuick
import QtQuick.Controls

Rectangle {
    id: box

    property alias text: input.text
    property alias input: input
    property string hint
    signal accepted()

    implicitHeight: 30
    radius: Math.min(6, theme.radius)
    color: Qt.alpha(theme.foreground, input.activeFocus ? 0.1 : 0.06)

    TextInput {
        id: input
        anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
        clip: true
        activeFocusOnTab: true
        color: theme.foreground
        selectionColor: Qt.alpha(theme.accent, 0.3)
        selectedTextColor: theme.foreground
        selectByMouse: true
        verticalAlignment: TextInput.AlignVCenter
        font.family: fonts.controls
        font.pixelSize: 13
        Accessible.name: box.hint
        onAccepted: box.accepted()

        Label {
            anchors.fill: parent
            visible: input.text === "" && input.preeditText === ""
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignLeft
            text: box.hint
            font: input.font
            opacity: 0.5
        }
    }
}
