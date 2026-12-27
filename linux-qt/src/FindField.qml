import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Rectangle {
    id: find

    required property var page
    property bool active: false
    property bool wordStart: false
    readonly property bool typing: field.activeFocus
    readonly property bool searching: field.text !== ""

    implicitHeight: 24
    radius: Math.min(5, theme.radius)
    color: Qt.alpha(theme.foreground, 0.07)

    function open() {
        const selected = page.selectedLine()
        active = true
        if (selected !== "")
            field.text = selected
        field.forceActiveFocus()
        field.selectAll()
    }
    function close() {
        field.clear()
        active = false
        page.forceActiveFocus()
    }
    function go(backwards) {
        if (searching)
            page.find(field.text, backwards, wordStart)
        else
            open()
    }
    onWordStartChanged: if (searching) page.find(field.text, false, wordStart)

    RowLayout {
        anchors { fill: parent; leftMargin: 8; rightMargin: 2 }
        spacing: 0

        LineIcon {
            Layout.rightMargin: 7
            name: "search"
            opacity: 0.6
        }
        TextInput {
            id: field
            objectName: "findField"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            color: theme.foreground
            selectionColor: Qt.alpha(theme.accent, 0.3)
            selectedTextColor: theme.foreground
            selectByMouse: true
            verticalAlignment: TextInput.AlignVCenter
            font.family: fonts.controls
            font.pixelSize: 13
            HoverHandler { cursorShape: Qt.IBeamCursor }
            Accessible.name: qsTr("Search in Document")
            onTextChanged: find.page.find(text, false, find.wordStart)
            onActiveFocusChanged: if (activeFocus || text === "") find.active = activeFocus
            Keys.onReturnPressed: event => find.go(event.modifiers & Qt.ShiftModifier)
            Keys.onEnterPressed: event => find.go(event.modifiers & Qt.ShiftModifier)

            Label {
                anchors.fill: parent
                visible: field.text === "" && field.preeditText === ""
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideRight
                text: qsTr("Search in Document")
                font: field.font
                opacity: 0.5
            }
        }
        AbstractButton {
            id: begins
            objectName: "findBegins"
            Layout.rightMargin: 2
            implicitWidth: 22
            implicitHeight: 18
            padding: 0
            focusPolicy: Qt.NoFocus
            checked: find.wordStart
            onClicked: { find.wordStart = !find.wordStart; field.forceActiveFocus() }
            Accessible.name: text
            text: qsTr("Begins With")
            Hint { text: begins.text + ": " + qsTr("Find only at the start of words"); visible: begins.hovered && !begins.pressed }
            background: Rectangle {
                radius: Math.min(4, theme.radius)
                color: begins.checked ? Qt.alpha(theme.accent, begins.hovered ? 0.24 : 0.16) : Qt.alpha(theme.foreground, begins.hovered ? 0.1 : 0)
            }
            contentItem: Item {
                opacity: begins.checked || begins.hovered ? 1 : 0.7

                Label {
                    id: mark
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 1.5 }
                    text: "wd"
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    color: begins.checked ? theme.accent : theme.foreground
                }
                Rectangle {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 3 }
                    width: mark.implicitWidth
                    height: 1
                    radius: 0.5
                    color: mark.color
                }
            }
        }
    }
}
