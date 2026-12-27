import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: box

    required property var page
    property int from: -1
    property int to: -1

    function show(button) {
        const range = page.linkRange()
        if (range.from === undefined)
            return
        from = range.from
        to = range.to
        label.text = range.text
        address.text = ""
        parent = button
        x = Qt.application.layoutDirection === Qt.RightToLeft ? button.width - width : 0
        y = button.height + 6
        open()
    }
    function done() {
        if (address.text.trim() === "")
            return
        page.insertLink(label.text, address.text, from, to)
        close()
    }

    width: 300
    margins: 8
    padding: 12
    focus: true
    onOpened: (label.text === "" ? label : address).input.forceActiveFocus()
    onClosed: page.forceActiveFocus()
    background: Rectangle {
        color: theme.background
        border.color: Qt.alpha(theme.foreground, 0.18)
        radius: theme.radius > 0 ? Math.min(6, theme.radius) + box.padding / 2 : 0
    }
    contentItem: ColumnLayout {
        spacing: 8
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true
        TextBox { id: label; objectName: "linkText"; Layout.fillWidth: true; hint: qsTr("Text"); onAccepted: address.input.forceActiveFocus() }
        TextBox { id: address; objectName: "linkAddress"; Layout.fillWidth: true; hint: qsTr("Address"); onAccepted: box.done() }
        TextButton { Layout.alignment: Qt.AlignRight; strong: true; text: qsTr("Add link"); enabled: address.text.trim() !== ""; onClicked: box.done() }
    }
}
