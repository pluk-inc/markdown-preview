import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Find in the page: a small panel over its top corner, so the page stays where
// it is when this opens.
Rectangle {
    id: bar

    required property var page
    readonly property bool typing: field.activeFocus

    visible: false
    // One width, so the buttons stay below the pointer as the count changes.
    implicitWidth: 380
    implicitHeight: 44
    radius: theme.radius
    color: theme.background
    border.color: field.activeFocus ? theme.accent : theme.colors.selection

    function open() {
        const selected = page.selectedLine()
        if (selected !== "")
            field.text = selected
        const again = visible
        visible = true
        field.forceActiveFocus()
        field.selectAll()
        if (!again && field.text !== "")
            page.find(field.text)
    }
    function close() {
        visible = false
        page.endFind()
        page.forceActiveFocus()
    }
    function go(backwards) {
        if (!visible)
            open()
        else
            page.find(field.text, backwards)
    }

    // A click between the parts is not one on the page below.
    MouseArea { anchors.fill: parent; onClicked: field.forceActiveFocus() }

    component IconButton: AbstractButton {
        id: button
        required property string name
        implicitWidth: 28
        implicitHeight: 28
        focusPolicy: Qt.NoFocus
        Accessible.name: name
        ToolTip.text: name
        ToolTip.visible: hovered
        ToolTip.delay: 600
        background: Rectangle {
            radius: Math.min(4, theme.radius)
            color: Qt.alpha(theme.foreground, button.pressed ? 0.16 : button.hovered ? 0.08 : 0)
        }
        contentItem: Text {
            text: button.text
            color: theme.foreground
            opacity: button.enabled ? 1 : 0.35
            font.pixelSize: 15
            // Without colored edges on the thin lines of the arrows.
            renderType: Text.CurveRendering
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 14; rightMargin: 6 }
        spacing: 2

        TextInput {
            id: field
            objectName: "findField"
            Layout.fillWidth: true
            Layout.minimumWidth: 60
            clip: true
            color: theme.foreground
            selectionColor: Qt.alpha(theme.accent, 0.3)
            selectedTextColor: theme.foreground
            selectByMouse: true
            font.pixelSize: 14
            Accessible.name: qsTr("Find")
            onTextChanged: if (bar.visible) bar.page.find(text)
            Keys.onReturnPressed: event => bar.go(event.modifiers & Qt.ShiftModifier)
            Keys.onEnterPressed: event => bar.go(event.modifiers & Qt.ShiftModifier)

            Label {
                anchors.fill: parent
                visible: field.text === "" && field.preeditText === ""
                text: qsTr("Find")
                font: field.font
                opacity: 0.5
            }
        }

        Label {
            objectName: "findCount"
            Layout.leftMargin: 8
            Layout.rightMargin: 6
            visible: field.text !== ""
            opacity: 0.6
            font.pixelSize: 13
            text: bar.page.findTotal > 0
                  ? qsTr("%1 of %2").arg(bar.page.findIndex.toLocaleString(Qt.locale(), 'f', 0)).arg(bar.page.findTotal.toLocaleString(Qt.locale(), 'f', 0))
                  : qsTr("No results")
        }
        IconButton { objectName: "findPrevious"; text: "↑"; name: qsTr("Previous match"); enabled: bar.page.findTotal > 0; onClicked: bar.go(true) }
        IconButton { objectName: "findNext"; text: "↓"; name: qsTr("Next match"); enabled: bar.page.findTotal > 0; onClicked: bar.go(false) }
        IconButton { text: "✕"; name: qsTr("Close"); onClicked: bar.close() }
    }
}
