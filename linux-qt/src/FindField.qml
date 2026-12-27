import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Rectangle {
    id: find

    required property var page
    property bool roomy: true
    property bool active: false
    property bool wordStart: false
    readonly property bool typing: field.activeFocus
    readonly property bool searching: field.text !== ""

    implicitHeight: 32
    radius: Math.min(8, theme.radius)
    color: Qt.alpha(theme.foreground, roomy || active ? (typing || pointer.hovered ? 0.1 : 0.07) : pointer.hovered ? 0.08 : 0)

    Behavior on color { ColorAnimation { duration: 120 } }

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

    HoverHandler { id: pointer; cursorShape: find.roomy || find.active ? Qt.IBeamCursor : Qt.ArrowCursor }
    MouseArea {
        anchors.fill: parent
        onClicked: find.open()
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Search in Document")
        Accessible.onPressAction: find.open()
    }
    ToolTip.text: qsTr("Search in Document") + "  Ctrl F"
    ToolTip.visible: pointer.hovered && !active
    ToolTip.delay: 600

    RowLayout {
        anchors { fill: parent; leftMargin: 8; rightMargin: 3 }
        spacing: 0

        LineIcon {
            Layout.rightMargin: 7
            name: "search"
            opacity: find.roomy || find.active ? 0.6 : 0.8
        }
        TextInput {
            id: field
            objectName: "findField"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: find.roomy || find.active
            clip: true
            color: theme.foreground
            selectionColor: Qt.alpha(theme.accent, 0.3)
            selectedTextColor: theme.foreground
            selectByMouse: true
            verticalAlignment: TextInput.AlignVCenter
            font.family: fonts.controls
            font.pixelSize: 13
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
        PageButton {
            objectName: "findClear"
            visible: find.searching
            small: true
            glyph: "close"
            name: qsTr("Clear")
            onClicked: { field.clear(); field.forceActiveFocus() }
        }
    }
}
