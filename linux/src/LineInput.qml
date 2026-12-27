import QtQuick
import QtQuick.Controls

TextInput {
    id: input

    property string hint

    clip: true
    color: theme.foreground
    selectionColor: Qt.alpha(theme.accent, 0.3)
    selectedTextColor: theme.foreground
    selectByMouse: true
    verticalAlignment: TextInput.AlignVCenter
    font.family: fonts.controls
    font.pixelSize: 13
    Accessible.name: hint
    HoverHandler { cursorShape: Qt.IBeamCursor }

    Label {
        anchors.fill: parent
        visible: input.text === "" && input.preeditText === ""
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignLeft
        elide: Text.ElideRight
        text: input.hint
        font: input.font
        opacity: 0.5
    }
}
